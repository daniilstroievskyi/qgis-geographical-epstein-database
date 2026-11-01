-- Q5 publication layer (assignment section 9).
-- Run once from the solution folder:  psql -X -d dbs2_z2_v2 -f sql/q5-publication.sql
-- Creates only read-only VIEWS in a separate schema z2_pub; no source table is
-- changed and no data is copied. QGIS Server reads these views through the
-- libpq service in service-requests/config/. Re-running replaces the views.
--
-- Published attributes are limited to what the map/client needs: no document
-- text, document IDs, person names, or raw geocoder metadata.
-- All geometries stay geometry EPSG:4326 (X = longitude, Y = latitude, degrees).

\set ON_ERROR_STOP on
BEGIN;

CREATE SCHEMA IF NOT EXISTS z2_pub;
COMMENT ON SCHEMA z2_pub IS 'Z2 Q5: read-only views published by QGIS Server';

-- WMS: Q2 thematic region map. Same logic as sql/q2/q2-regions.sql
-- (ST_Covers in EPSG:4326, area in EPSG:8857 m2 -> km2, distinct typed objects).
-- Key column for QGIS: region_id.
CREATE OR REPLACE VIEW z2_pub.q2_regions AS
WITH variants(variant) AS (
    VALUES ('S0'::text), ('S1'::text)
),
eligible_locations AS (
    SELECT v.variant, l.location_id, l.geom
    FROM geo.locations l
    CROSS JOIN variants v
    WHERE l.geom IS NOT NULL
      AND (left(l.geocode_status, 9) = 'resolved_'
           OR l.geocode_status = 'manual_override')
      AND (v.variant = 'S0'
           OR (l.confidence IS NOT NULL AND l.confidence >= 0.8))
),
region_locations AS (
    SELECT r.region_id, e.variant, e.location_id
    FROM z2.regions r
    JOIN eligible_locations e ON ST_Covers(r.geom, e.geom)
),
object_counts AS (
    SELECT rl.region_id, rl.variant,
           COUNT(DISTINCT (
               CASE
                   WHEN el.event_id IS NOT NULL THEN 'event'
                   WHEN el.financial_transaction_id IS NOT NULL THEN 'financial_transaction'
                   WHEN el.investigative_record_id IS NOT NULL THEN 'investigative_record'
               END,
               COALESCE(el.event_id, el.financial_transaction_id,
                        el.investigative_record_id)
           )) AS object_count
    FROM region_locations rl
    JOIN geo.entity_locations el ON el.location_id = rl.location_id
    WHERE el.event_id IS NOT NULL
       OR el.financial_transaction_id IS NOT NULL
       OR el.investigative_record_id IS NOT NULL
    GROUP BY rl.region_id, rl.variant
),
region_variant AS (
    SELECT r.region_id, v.variant,
           ST_Area(ST_Transform(r.geom, 8857)) / 1000000.0 AS area_km2,
           COALESCE(o.object_count, 0) AS object_count
    FROM z2.regions r
    CROSS JOIN variants v
    LEFT JOIN object_counts o
      ON o.region_id = r.region_id AND o.variant = v.variant
),
pivot AS (
    SELECT region_id,
           MAX(area_km2) AS area_km2,
           MAX(object_count) FILTER (WHERE variant = 'S0') AS s0_objects,
           MAX(object_count) FILTER (WHERE variant = 'S1') AS s1_objects
    FROM region_variant
    GROUP BY region_id
)
SELECT r.region_id,
       r.region_name,
       r.region_code,
       ROUND(p.area_km2::numeric, 4) AS area_km2,
       p.s0_objects,
       ROUND((p.s0_objects / p.area_km2 * 10000.0)::numeric, 6) AS s0_objects_per_10000_km2,
       p.s1_objects,
       ROUND((p.s1_objects / p.area_km2 * 10000.0)::numeric, 6) AS s1_objects_per_10000_km2,
       r.geom
FROM z2.regions r
JOIN pivot p USING (region_id);

COMMENT ON VIEW z2_pub.q2_regions IS
    'Q2 S0/S1 distinct objects and density per region (WMS thematic map); Natural Earth cartographic boundaries';

-- WFS: Q3 nearest 20 distinct objects for S1 from location 109. Same logic as
-- sql/q3/q3-nearest.sql restricted to S1 (geography, WGS84 spheroid, metres).
-- One row per object; geom is the selected (nearest S1) location point.
-- Key column for QGIS: nearest_rank (1..20, unique).
CREATE OR REPLACE VIEW z2_pub.q3_nearest_s1 AS
WITH origin AS (
    SELECT geom::geography AS geog
    FROM geo.locations
    WHERE location_id = 109 AND geom IS NOT NULL
),
eligible_locations AS (
    SELECT l.location_id, l.location_name, l.geocode_status, l.confidence,
           l.metadata->'geocoding'->>'request_kind' AS point_kind, l.geom
    FROM geo.locations l
    WHERE l.geom IS NOT NULL
      AND (left(l.geocode_status, 9) = 'resolved_'
           OR l.geocode_status = 'manual_override')
      AND l.confidence IS NOT NULL AND l.confidence >= 0.8
),
object_locations AS (
    SELECT DISTINCT
        CASE
            WHEN el.event_id IS NOT NULL THEN 'event'
            WHEN el.financial_transaction_id IS NOT NULL THEN 'financial_transaction'
            WHEN el.investigative_record_id IS NOT NULL THEN 'investigative_record'
        END AS source_object_type,
        COALESCE(el.event_id, el.financial_transaction_id,
                 el.investigative_record_id)::bigint AS source_object_id,
        e.location_id, e.location_name, e.geocode_status, e.confidence,
        e.point_kind, e.geom
    FROM geo.entity_locations el
    JOIN eligible_locations e ON e.location_id = el.location_id
    WHERE el.event_id IS NOT NULL
       OR el.financial_transaction_id IS NOT NULL
       OR el.investigative_record_id IS NOT NULL
),
distances AS (
    SELECT ol.*, ST_Distance(ol.geom::geography, o.geog, true) AS distance_m
    FROM object_locations ol
    CROSS JOIN origin o
),
nearest_location AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY source_object_type, source_object_id
        ORDER BY distance_m, location_id
    ) AS location_rank
    FROM distances
),
ranked AS (
    SELECT *, ROW_NUMBER() OVER (
        ORDER BY distance_m, source_object_type, source_object_id, location_id
    ) AS nearest_rank
    FROM nearest_location
    WHERE location_rank = 1
)
SELECT nearest_rank::integer AS nearest_rank,
       source_object_type,
       source_object_id,
       ROUND(distance_m::numeric, 3) AS distance_m,
       location_id,
       location_name,
       geocode_status,
       confidence,
       point_kind,
       geom
FROM ranked
WHERE nearest_rank <= 20;

COMMENT ON VIEW z2_pub.q3_nearest_s1 IS
    'Q3 S1 nearest 20 distinct objects from location 109 (WFS); a linked point, not proof of presence';

-- WMS: Q4 derived profile along route 1, 250 m step, nearest and bilinear
-- heights as two columns. Same sampling as sql/q4/q4-profile-samples.sql
-- (distances in EPSG:32620, sampling in raster CRS EPSG:4326).
-- Key column for QGIS: sample_index.
CREATE OR REPLACE VIEW z2_pub.q4_profile_250m AS
WITH route AS (
    SELECT geom AS line_4326,
           ST_Transform(geom, 32620) AS line_utm,
           ST_Length(ST_Transform(geom, 32620)) AS line_length_m
    FROM z2.routes
    WHERE route_id = 1
),
sample_distances AS (
    SELECT s.n * 250.0 AS distance_m
    FROM route r
    CROSS JOIN LATERAL generate_series(0, floor(r.line_length_m / 250)::integer) AS s(n)
    WHERE s.n * 250.0 < r.line_length_m - 0.000001
    UNION ALL
    SELECT line_length_m FROM route
),
points AS (
    SELECT ROW_NUMBER() OVER (ORDER BY sd.distance_m) - 1 AS sample_index,
           sd.distance_m,
           ST_Transform(ST_LineInterpolatePoint(r.line_utm, sd.distance_m / r.line_length_m), 4326) AS geom
    FROM sample_distances sd
    CROSS JOIN route r
),
raster_mosaic AS MATERIALIZED (
    SELECT ST_Union(d.rast, 1, 'LAST') AS rast
    FROM z2.dem d
    JOIN route r ON ST_Intersects(d.rast, ST_Expand(ST_Envelope(r.line_4326), 0.0003))
)
SELECT p.sample_index::integer AS sample_index,
       ROUND(p.distance_m::numeric, 3) AS distance_m,
       ST_Value(m.rast, 1, p.geom, true, 'nearest') AS elevation_nearest_m,
       ST_Value(m.rast, 1, p.geom, true, 'bilinear') AS elevation_bilinear_m,
       p.geom
FROM points p
CROSS JOIN raster_mosaic m;

COMMENT ON VIEW z2_pub.q4_profile_250m IS
    'Q4 route 1 elevation samples every 250 m (DSM, metres above EGM2008); NULL = NODATA';


COMMIT;

-- Checks: the views must reproduce the Q2-Q4 CSV results.
SELECT 'q2_regions rows' AS check_name, COUNT(*)::text AS value FROM z2_pub.q2_regions
UNION ALL SELECT 'q2 S0/S1 objects in United States',
       (SELECT s0_objects || '/' || s1_objects FROM z2_pub.q2_regions WHERE region_name = 'United States of America')
UNION ALL SELECT 'q3_nearest_s1 rows', COUNT(*)::text FROM z2_pub.q3_nearest_s1
UNION ALL SELECT 'q3 distinct ranks', COUNT(DISTINCT nearest_rank)::text FROM z2_pub.q3_nearest_s1
UNION ALL SELECT 'q4_profile_250m rows / nodata',
       COUNT(*) || ' / ' || COUNT(*) FILTER (WHERE elevation_nearest_m IS NULL) FROM z2_pub.q4_profile_250m;

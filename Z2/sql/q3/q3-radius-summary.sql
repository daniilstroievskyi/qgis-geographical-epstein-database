-- Q3 radius counts, evaluated separately for S0 and S1.
-- Source: Point geometry in EPSG:4326 (longitude/latitude, degrees).
-- Cast both source and origin to geography; ST_Distance uses the WGS84 spheroid
-- and returns metres. No planar distance or KNN approximation is used here.
-- S0 accepts resolved_* / manual_override points; S1 also requires confidence >= 0.8.
-- Choose one nearest qualifying location per typed object before applying radii.
-- The <= test includes exact-boundary and zero-distance objects.
WITH
variants(variant) AS (VALUES ('S0'::text), ('S1'::text)),
radii(radius_km) AS (VALUES (25::integer), (100::integer)),
-- Keep every required object type in the output, even when its count is zero.
object_types(source_object_type) AS (
    VALUES ('event'::text), ('financial_transaction'::text),
           ('investigative_record'::text), ('all'::text)
),
-- The assignment's shared origin is location 109, New York City, NY.
origin AS (
    SELECT geom::geography AS geog
    FROM geo.locations
    WHERE location_id = 109 AND geom IS NOT NULL
),
-- Apply the exact S0/S1 location eligibility rules before linking objects.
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
-- Give each link a typed identity; deduplicate repeated links to one location.
object_locations AS (
    SELECT DISTINCT e.variant,
        CASE
            WHEN el.event_id IS NOT NULL THEN 'event'
            WHEN el.financial_transaction_id IS NOT NULL THEN 'financial_transaction'
            WHEN el.investigative_record_id IS NOT NULL THEN 'investigative_record'
        END AS source_object_type,
        COALESCE(el.event_id, el.financial_transaction_id,
                 el.investigative_record_id)::bigint AS source_object_id,
        e.location_id, e.geom
    FROM geo.entity_locations el
    JOIN eligible_locations e ON e.location_id = el.location_id
    WHERE el.event_id IS NOT NULL
       OR el.financial_transaction_id IS NOT NULL
       OR el.investigative_record_id IS NOT NULL
),
-- Compute exact distances for all qualifying locations of each object.
distances AS (
    SELECT ol.*, ST_Distance(ol.geom::geography, o.geog, true) AS distance_m
    FROM object_locations ol
    CROSS JOIN origin o
),
-- Resolve multiple locations to the nearest one; location_id breaks distance ties.
nearest_locations AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY variant, source_object_type, source_object_id
        ORDER BY distance_m, location_id
    ) AS location_rank
    FROM distances
),
nearest_objects AS (
    SELECT variant, source_object_type, source_object_id, distance_m
    FROM nearest_locations
    WHERE location_rank = 1
),
-- Count the nearest point for each radius, then add an all-types total.
counts AS (
    SELECT n.variant, r.radius_km, n.source_object_type,
           COUNT(*) AS distinct_object_count
    FROM nearest_objects n
    CROSS JOIN radii r
    WHERE n.distance_m <= r.radius_km * 1000.0
    GROUP BY n.variant, r.radius_km, n.source_object_type
    UNION ALL
    SELECT n.variant, r.radius_km, 'all' AS source_object_type,
           COUNT(*) AS distinct_object_count
    FROM nearest_objects n
    CROSS JOIN radii r
    WHERE n.distance_m <= r.radius_km * 1000.0
    GROUP BY n.variant, r.radius_km
)
-- Cross joins ensure zero-count type/variant/radius combinations are explicit.
SELECT v.variant, r.radius_km, t.source_object_type,
       COALESCE(c.distinct_object_count, 0) AS distinct_object_count
FROM variants v
CROSS JOIN radii r
CROSS JOIN object_types t
LEFT JOIN counts c
  ON c.variant = v.variant
 AND c.radius_km = r.radius_km
 AND c.source_object_type = t.source_object_type
ORDER BY r.radius_km, v.variant, t.source_object_type;

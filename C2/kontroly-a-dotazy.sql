SELECT 'manifest_row_counts' AS section,
       expected.table_name,
       expected.expected_rows,
       actual.actual_rows,
       CASE WHEN expected.expected_rows = actual.actual_rows THEN 'OK' ELSE 'MISMATCH' END AS result
FROM (
    VALUES
        ('meta.dataset_sources'::text, 6::bigint),
        ('meta.documents', 1019),
        ('graph.persons', 0),
        ('graph.kg_entities', 0),
        ('graph.derived_events', 2031),
        ('records.financial_transactions', 6791),
        ('records.investigative_records', 27),
        ('geo.locations', 551),
        ('geo.entity_locations', 8849)
) AS expected(table_name, expected_rows)
JOIN (
    SELECT 'meta.dataset_sources'::text AS table_name, count(*) AS actual_rows FROM meta.dataset_sources
    UNION ALL SELECT 'meta.documents', count(*) FROM meta.documents
    UNION ALL SELECT 'graph.persons', count(*) FROM graph.persons
    UNION ALL SELECT 'graph.kg_entities', count(*) FROM graph.kg_entities
    UNION ALL SELECT 'graph.derived_events', count(*) FROM graph.derived_events
    UNION ALL SELECT 'records.financial_transactions', count(*) FROM records.financial_transactions
    UNION ALL SELECT 'records.investigative_records', count(*) FROM records.investigative_records
    UNION ALL SELECT 'geo.locations', count(*) FROM geo.locations
    UNION ALL SELECT 'geo.entity_locations', count(*) FROM geo.entity_locations
) AS actual USING (table_name)
ORDER BY expected.table_name;

SELECT 'geocode_status_counts' AS section,
       geocode_status,
       count(*) AS actual_rows
FROM geo.locations
GROUP BY geocode_status
ORDER BY geocode_status;

SELECT 'location_quality_counts' AS section,
       count(*) AS total_locations,
       count(*) FILTER (WHERE geom IS NULL) AS geom_is_null,
       count(*) FILTER (WHERE confidence IS NULL) AS confidence_is_null,
       count(*) FILTER (WHERE geom IS NOT NULL) AS geom_is_not_null,
       count(*) FILTER (WHERE confidence IS NOT NULL) AS confidence_is_not_null
FROM geo.locations;

SELECT 'geometry_summary' AS section,
       count(*) FILTER (WHERE geom IS NOT NULL) AS nonnull_geometries,
       count(*) FILTER (WHERE geom IS NOT NULL AND ST_GeometryType(geom) = 'ST_Point') AS point_geometries,
       count(*) FILTER (WHERE geom IS NOT NULL AND ST_SRID(geom) = 4326) AS srid_4326,
       count(*) FILTER (WHERE geom IS NOT NULL AND NOT ST_IsEmpty(geom)) AS nonempty_geometries,
       count(*) FILTER (WHERE geom IS NOT NULL AND ST_IsValid(geom)) AS valid_geometries,
       count(*) FILTER (WHERE geom IS NOT NULL AND ST_X(geom) BETWEEN -180 AND 180
                                  AND ST_Y(geom) BETWEEN -90 AND 90) AS coordinates_in_range
FROM geo.locations;

SELECT 'invalid_geometry_rows' AS section,
       location_id,
       location_name,
       ST_GeometryType(geom) AS geometry_type,
       ST_SRID(geom) AS srid,
       ST_IsEmpty(geom) AS is_empty,
       ST_IsValid(geom) AS is_valid,
       CASE WHEN ST_IsEmpty(geom) THEN NULL ELSE ST_X(geom) END AS longitude,
       CASE WHEN ST_IsEmpty(geom) THEN NULL ELSE ST_Y(geom) END AS latitude,
       CASE
           WHEN ST_GeometryType(geom) IS DISTINCT FROM 'ST_Point' THEN 'wrong geometry type'
           WHEN ST_SRID(geom) IS DISTINCT FROM 4326 THEN 'wrong SRID'
           WHEN ST_IsEmpty(geom) THEN 'empty geometry'
           WHEN NOT ST_IsValid(geom) THEN 'invalid geometry'
           WHEN ST_X(geom) NOT BETWEEN -180 AND 180 THEN 'longitude out of range'
           WHEN ST_Y(geom) NOT BETWEEN -90 AND 90 THEN 'latitude out of range'
           ELSE 'unknown geometry problem'
       END AS problem
FROM geo.locations
WHERE geom IS NOT NULL
  AND (
      ST_GeometryType(geom) IS DISTINCT FROM 'ST_Point'
      OR ST_SRID(geom) IS DISTINCT FROM 4326
      OR ST_IsEmpty(geom)
      OR NOT ST_IsValid(geom)
      OR ST_X(geom) NOT BETWEEN -180 AND 180
      OR ST_Y(geom) NOT BETWEEN -90 AND 90
  )
ORDER BY location_id;

SELECT 'missing_location_parents' AS section,
       el.entity_location_id,
       el.location_id
FROM geo.entity_locations AS el
LEFT JOIN geo.locations AS l ON l.location_id = el.location_id
WHERE l.location_id IS NULL
ORDER BY el.entity_location_id;

SELECT 'missing_source_document_parents' AS section,
       el.entity_location_id,
       el.source_document_id
FROM geo.entity_locations AS el
LEFT JOIN meta.documents AS d ON d.document_id = el.source_document_id
WHERE el.source_document_id IS NOT NULL
  AND d.document_id IS NULL
ORDER BY el.entity_location_id;

SELECT 'foreign_key_summary' AS section,
       count(*) AS total_entity_locations,
       count(*) FILTER (WHERE l.location_id IS NULL) AS missing_location_parent,
       count(*) FILTER (WHERE el.source_document_id IS NOT NULL) AS nonnull_source_document_ids,
       count(*) FILTER (WHERE el.source_document_id IS NOT NULL AND d.document_id IS NULL) AS missing_source_document_parent,
       count(*) FILTER (WHERE el.source_document_id IS NULL) AS allowed_null_source_document_id
FROM geo.entity_locations AS el
LEFT JOIN geo.locations AS l ON l.location_id = el.location_id
LEFT JOIN meta.documents AS d ON d.document_id = el.source_document_id;

SELECT 'control_point' AS section,
       ST_AsText(ST_SetSRID(ST_Point(-74, 40), 4326)) AS point_wkt,
       ST_X(ST_SetSRID(ST_Point(-74, 40), 4326)) AS longitude,
       ST_Y(ST_SetSRID(ST_Point(-74, 40), 4326)) AS latitude,
       'X is longitude and Y is latitude for this EPSG:4326 point; range checks alone do not prove axis order because swapped values can still fall within valid ranges.' AS interpretation;

SELECT 'uncertainty_note' AS section,
       'confidence IS NULL means unknown, not zero or one; geocode_status, source_layer, provenance, and metadata must be considered when interpreting a location.' AS interpretation;

-- Exercise 3: P1/S0/S1 (also kept in p1-s0-s1.sql).

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
p1 AS (
    SELECT
        l.location_id,
        ST_X(l.geom) AS longitude,
        ST_Y(l.geom) AS latitude,
        l.geocode_status,
        l.confidence,
        l.source_layer
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND ST_Covers(a.geom, l.geom)
)
SELECT 'P1' AS variant,
       location_id,
       longitude,
       latitude,
       geocode_status,
       confidence,
       source_layer
FROM p1
ORDER BY location_id ASC;

-- Full S1 output, using the same spatial selection plus the assigned quality policy.
WITH study_area AS (
    SELECT ST_GeomFromText('POLYGON((-75 39, -72 39, -75 42, -75 39))', 4326) AS geom
)
SELECT 'S1' AS variant,
       l.location_id,
       ST_X(l.geom) AS longitude,
       ST_Y(l.geom) AS latitude,
       l.geocode_status,
       l.confidence,
       l.source_layer
FROM geo.locations AS l
CROSS JOIN study_area AS a
WHERE l.geom IS NOT NULL
  AND NOT ST_IsEmpty(l.geom)
  AND ST_IsValid(l.geom)
  AND ST_Covers(a.geom, l.geom)
  AND l.confidence >= 0.8
  AND l.geocode_status IN ('resolved_exact', 'resolved_alias', 'manual_override')
ORDER BY l.location_id ASC;

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
s0 AS (
    SELECT l.location_id, l.geocode_status, l.confidence
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND ST_Covers(a.geom, l.geom)
),
s1 AS (
    SELECT location_id
    FROM s0
    WHERE confidence >= 0.8
      AND geocode_status IN ('resolved_exact', 'resolved_alias', 'manual_override')
)
SELECT 'S0_S1_counts' AS section,
       (SELECT count(*) FROM s0) AS count_s0,
       (SELECT count(*) FROM s1) AS count_s1;

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
s0 AS (
    SELECT l.location_id, l.geocode_status, l.confidence
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND ST_Covers(a.geom, l.geom)
),
excluded AS (
    SELECT *
    FROM s0
    WHERE (
        confidence >= 0.8
        AND geocode_status IN ('resolved_exact', 'resolved_alias', 'manual_override')
    ) IS NOT TRUE
)
SELECT 'excluded_by_status' AS section,
       geocode_status,
       count(*) AS excluded_rows
FROM excluded
GROUP BY geocode_status
ORDER BY geocode_status;

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
s0 AS (
    SELECT l.location_id, l.geocode_status, l.confidence
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND ST_Covers(a.geom, l.geom)
),
excluded AS (
    SELECT *
    FROM s0
    WHERE (
        confidence >= 0.8
        AND geocode_status IN ('resolved_exact', 'resolved_alias', 'manual_override')
    ) IS NOT TRUE
)
SELECT 'excluded_by_confidence_knowledge' AS section,
       CASE WHEN confidence IS NULL THEN 'unknown' ELSE 'known' END AS confidence_state,
       count(*) AS excluded_rows
FROM excluded
GROUP BY CASE WHEN confidence IS NULL THEN 'unknown' ELSE 'known' END
ORDER BY confidence_state;

SELECT 'predicate_note' AS section,
       'ST_Covers(area, geom) includes points on the boundary of the study polygon; no entity_locations join is used, so each location_id can appear at most once.' AS explanation;


-- Exercise 3: four control points and before/after GiST.
-- On reruns the index already exists; preserve original before-index evidence.

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
control_points(label, geom) AS (
    VALUES
        ('POINT(-74.5 39.5)', ST_GeomFromText('POINT(-74.5 39.5)', 4326)),
        ('POINT(-72.5 41.5)', ST_GeomFromText('POINT(-72.5 41.5)', 4326)),
        ('POINT(-73.5 40.5)', ST_GeomFromText('POINT(-73.5 40.5)', 4326)),
        ('POINT(-80 35)', ST_GeomFromText('POINT(-80 35)', 4326))
)
SELECT
    'control_point' AS section,
    p.label,
    a.geom && p.geom AS in_bbox,
    ST_Covers(a.geom, p.geom) AS in_area_including_boundary
FROM study_area AS a
CROSS JOIN control_points AS p
ORDER BY p.label;

SELECT 'control_point_expected' AS section,
       *
FROM (
    VALUES
        ('POINT(-74.5 39.5)', true, true),
        ('POINT(-72.5 41.5)', true, false),
        ('POINT(-73.5 40.5)', true, true),
        ('POINT(-80 35)', false, false)
) AS expected(label, expected_in_bbox, expected_in_area_including_boundary);

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
bbox_candidates AS (
    SELECT l.location_id
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND l.geom && a.geom
),
exact_s0 AS (
    SELECT l.location_id
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND ST_Covers(a.geom, l.geom)
)
SELECT 'bbox_vs_exact' AS section,
       (SELECT count(*) FROM bbox_candidates) AS n_bbox,
       (SELECT count(*) FROM exact_s0) AS n_exact,
       (SELECT count(*) FROM bbox_candidates) - (SELECT count(*) FROM exact_s0) AS rejected_candidates,
       CASE
           WHEN (SELECT count(*) FROM bbox_candidates) = 0 THEN NULL
           ELSE ((SELECT count(*)::numeric FROM bbox_candidates) - (SELECT count(*)::numeric FROM exact_s0))
                / (SELECT count(*)::numeric FROM bbox_candidates)
       END AS rejected_fraction;

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
exact_s0 AS (
    SELECT l.location_id
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND ST_Covers(a.geom, l.geom)
)
SELECT 'pre_gist_hash_input' AS section,
       location_id,
    octet_length(location_id::text) || ':' || location_id::text AS canonical_hash_line
FROM exact_s0
ORDER BY location_id ASC;

SELECT 'pre_gist_reference' AS section,
       53 AS expected_count,
       '0e899c650204e92ae0979243427b76404611ceecf5279df1a1f01e221c3a367c' AS expected_location_id_sha256;

CREATE INDEX IF NOT EXISTS geo_locations_geom_gist_idx
    ON geo.locations USING GIST (geom);

SELECT 'gist_definition' AS section,
       indexname,
       indexdef
FROM pg_indexes
WHERE schemaname = 'geo'
  AND tablename = 'locations'
  AND indexname = 'geo_locations_geom_gist_idx';

WITH study_area AS (
    SELECT ST_GeomFromText(
        'POLYGON((-75 39, -72 39, -75 42, -75 39))',
        4326
    ) AS geom
),
exact_s0 AS (
    SELECT l.location_id
    FROM geo.locations AS l
    CROSS JOIN study_area AS a
    WHERE l.geom IS NOT NULL
      AND NOT ST_IsEmpty(l.geom)
      AND ST_IsValid(l.geom)
      AND ST_Covers(a.geom, l.geom)
)
SELECT 'post_gist_hash_input' AS section,
       location_id,
    octet_length(location_id::text) || ':' || location_id::text AS canonical_hash_line
FROM exact_s0
ORDER BY location_id ASC;

SELECT 'post_gist_reference' AS section,
       53 AS expected_count,
       '0e899c650204e92ae0979243427b76404611ceecf5279df1a1f01e221c3a367c' AS expected_location_id_sha256;

SELECT 'bbox_explanation' AS section,
       '&& compares bounding boxes and can return false positives; ST_Covers performs the exact topological test and includes points on the polygon boundary.' AS explanation;


-- Exercise 4: publication view.

-- Exercise 4: publish the same precise S0 selection as exercise 3.
-- Run in dbs2_c2. This changes only the publication schema/view.
BEGIN;
CREATE SCHEMA IF NOT EXISTS c2;
CREATE OR REPLACE VIEW c2.locations_in_area AS
SELECT
    l.location_id,
    l.geom,
    ST_X(l.geom) AS longitude,
    ST_Y(l.geom) AS latitude,
    l.geocode_status,
    l.confidence,
    l.source_layer
FROM geo.locations AS l
WHERE l.geom IS NOT NULL
  AND NOT ST_IsEmpty(l.geom)
  AND ST_IsValid(l.geom)
  AND ST_GeometryType(l.geom) = 'ST_Point'
  AND ST_SRID(l.geom) = 4326
  AND ST_Covers(
      ST_GeomFromText('POLYGON((-75 39, -72 39, -75 42, -75 39))', 4326),
      l.geom
  );
COMMIT;

-- The first two counts must match. Duplicates must not be hidden.
SELECT count(*) AS row_count, count(DISTINCT location_id) AS unique_ids
FROM c2.locations_in_area;

SELECT location_id, count(*) AS copies
FROM c2.locations_in_area
GROUP BY location_id
HAVING count(*) > 1;


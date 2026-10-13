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

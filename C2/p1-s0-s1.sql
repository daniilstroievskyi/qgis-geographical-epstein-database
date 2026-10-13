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

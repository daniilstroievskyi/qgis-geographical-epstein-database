-- P2: S1 object counts by region, a focused Q2 query.
-- Source: Q2 region analysis; only the S1 variant is retained for this test.
-- S1 means point geometry, resolved_* or manual_override, and confidence >= 0.8.
-- Both geometries are geometry in EPSG:4326 (longitude/latitude, degrees).
-- ST_Covers includes points on boundaries. Output counts distinct typed objects.
-- Only changed factor: presence of a GiST index on z2.regions.geom.
WITH eligible_locations AS (
    SELECT l.location_id, l.geom
    FROM geo.locations l
    WHERE l.geom IS NOT NULL
      AND (left(l.geocode_status, 9) = 'resolved_'
           OR l.geocode_status = 'manual_override')
      AND l.confidence IS NOT NULL
      AND l.confidence >= 0.8
),
region_locations AS (
    SELECT r.region_id, l.location_id
    FROM z2.regions r
    JOIN eligible_locations l ON ST_Covers(r.geom, l.geom)
),
object_counts AS (
    SELECT rl.region_id,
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
    GROUP BY rl.region_id
)
SELECT r.region_id, r.region_name, COALESCE(o.object_count, 0) AS s1_objects
FROM z2.regions r
LEFT JOIN object_counts o ON o.region_id = r.region_id
ORDER BY r.region_id;

-- Q3 verification for the complete 25 km membership result in S0 and S1.
-- Source points are EPSG:4326 geometry (degrees); geography distance uses the
-- WGS84 spheroid and returns metres. Both methods use the same S0/S1 eligibility.
-- optimized: exact spheroidal ST_DWithin filters radius candidates first.
-- reference: calculate every eligible object-location distance, then reduce.
-- Both resolve each object to nearest location (location_id breaks location ties).
WITH
variants(variant) AS (VALUES ('S0'::text), ('S1'::text)),
origin AS (
    SELECT geom::geography AS geog
    FROM geo.locations
    WHERE location_id = 109 AND geom IS NOT NULL
),
-- Expand eligible locations separately for both variants.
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
-- Preserve a distinct candidate for each typed object and location.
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
-- Candidate-filtered implementation: exact ST_DWithin includes the boundary.
optimized_candidates AS (
    SELECT ol.*, ST_Distance(ol.geom::geography, o.geog, true) AS distance_m
    FROM object_locations ol
    CROSS JOIN origin o
    WHERE ST_DWithin(ol.geom::geography, o.geog, 25000.0, true)
),
-- Deduplicate locations only after candidate selection and exact distance.
optimized_ranked AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY variant, source_object_type, source_object_id
        ORDER BY distance_m, location_id
    ) AS location_rank
    FROM optimized_candidates
),
-- Reference implementation evaluates all eligible points without KNN filtering.
reference_distances AS (
    SELECT ol.*, ST_Distance(ol.geom::geography, o.geog, true) AS distance_m
    FROM object_locations ol
    CROSS JOIN origin o
),
-- Select the nearest eligible location for each object in the exhaustive result.
reference_ranked AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY variant, source_object_type, source_object_id
        ORDER BY distance_m, location_id
    ) AS location_rank
    FROM reference_distances
),
-- Emit both complete result sets for canonical checksum comparison by exporter.
result_rows AS (
    SELECT 'optimized'::text AS method, variant, source_object_type,
           source_object_id, location_id, distance_m
    FROM optimized_ranked
    WHERE location_rank = 1 AND distance_m <= 25000.0
    UNION ALL
    SELECT 'reference'::text AS method, variant, source_object_type,
           source_object_id, location_id, distance_m
    FROM reference_ranked
    WHERE location_rank = 1 AND distance_m <= 25000.0
)
SELECT method, variant, source_object_type, source_object_id,
       location_id, distance_m
FROM result_rows
ORDER BY method, variant, distance_m, source_object_type, source_object_id, location_id;

-- Q3: nearest 20 distinct objects per variant, with no radius cutoff.
-- Source Point geometry is EPSG:4326 (longitude/latitude, degrees). It is cast
-- to geography; ST_Distance(..., true) uses the WGS84 spheroid and returns metres.
-- S0: point plus resolved_* or manual_override. S1 adds location confidence >= 0.8.
-- Resolve each object to its nearest qualifying location first; ties use location_id.
-- Then rank objects by exact distance, type, ID, and selected location_id.
WITH
variants(variant) AS (VALUES ('S0'::text), ('S1'::text)),
origin AS (
    SELECT geom::geography AS geog
    FROM geo.locations
    WHERE location_id = 109 AND geom IS NOT NULL
),
-- Keep only locations permitted by each variant.
eligible_locations AS (
    SELECT v.variant, l.location_id, l.location_name, l.source_layer,
           l.geocode_status, l.confidence, l.metadata, l.geom
    FROM geo.locations l
    CROSS JOIN variants v
    WHERE l.geom IS NOT NULL
      AND (left(l.geocode_status, 9) = 'resolved_'
           OR l.geocode_status = 'manual_override')
      AND (v.variant = 'S0'
           OR (l.confidence IS NOT NULL AND l.confidence >= 0.8))
),
-- Build distinct typed object/location candidates and keep geocoding metadata
-- needed to describe what the selected point represents in the exported CSV.
object_locations AS (
    SELECT DISTINCT e.variant,
        CASE
            WHEN el.event_id IS NOT NULL THEN 'event'
            WHEN el.financial_transaction_id IS NOT NULL THEN 'financial_transaction'
            WHEN el.investigative_record_id IS NOT NULL THEN 'investigative_record'
        END AS source_object_type,
        COALESCE(el.event_id, el.financial_transaction_id,
                 el.investigative_record_id)::bigint AS source_object_id,
        e.location_id, e.location_name, e.source_layer AS location_source_layer,
        e.geocode_status, e.confidence, e.metadata, e.geom
    FROM geo.entity_locations el
    JOIN eligible_locations e ON e.location_id = el.location_id
    WHERE el.event_id IS NOT NULL
       OR el.financial_transaction_id IS NOT NULL
       OR el.investigative_record_id IS NOT NULL
),
-- Distance is exact spheroidal geography distance, including valid zeroes.
distances AS (
    SELECT ol.*,
           ST_Distance(ol.geom::geography, o.geog, true) AS distance_m
    FROM object_locations ol
    CROSS JOIN origin o
),
-- Pick the nearest location for each object within each variant.
nearest_location AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY variant, source_object_type, source_object_id
        ORDER BY distance_m, location_id
    ) AS location_rank
    FROM distances
),
-- Rank distinct objects after location deduplication; there is no 20-location cap.
ranked_objects AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY variant
        ORDER BY distance_m, source_object_type, source_object_id, location_id
    ) AS nearest_rank
    FROM nearest_location
    WHERE location_rank = 1
)
-- Include the selected source status, confidence, geocoding match, and point meaning.
SELECT variant, nearest_rank, source_object_type, source_object_id,
       distance_m, location_id, location_name, location_source_layer,
       geocode_status, confidence,
       metadata->'geocoding'->>'request_kind' AS geocoding_request_kind,
       metadata->'geocoding'->>'matched_name' AS geocoding_matched_name,
       metadata->'geocoding'->>'matched_feature_code' AS geocoding_feature_code,
       metadata->>'source_table' AS location_source_table,
       concat('Geocoded ',
              COALESCE(metadata->'geocoding'->>'request_kind', 'location'),
              ' point matched to ',
              COALESCE(metadata->'geocoding'->>'matched_name', location_name),
              '; not proof of actual presence') AS point_represents
FROM ranked_objects
WHERE nearest_rank <= 20
ORDER BY variant, distance_m, source_object_type, source_object_id, location_id;

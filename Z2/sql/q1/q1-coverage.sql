-- Q1: coverage CSV (assignment section 3, "Co mate zistit").
-- One row per (source_layer, geocode_status). Layer-level totals and S0/S1
-- coverage are the same value repeated on every row of that layer, as the
-- assignment allows.
-- S0 requires geom plus literal resolved_ prefix or manual_override; S1 adds
-- the non-null location confidence threshold of 0.8. Confidence is not link confidence.
--
-- CTEs, in order:
--   loc            one row per location, with the S0/S1 flags computed once
--   object_links   one row per entity_locations link to an event /
--                  financial_transaction / investigative_record (person_id
--                  and kg_entity_id links are object-less and excluded)
--   location_stats location-level counts and confidence percentiles, grouped
--   object_stats   object/document counts from object_links, grouped the same way
--   all_objects    every event, financial_transaction and investigative_record
--                  in the package, regardless of whether it has a location
--                  (the denominator for S0/S1 share)
--   layer_summary  per-layer totals and S0/S1 coverage

WITH loc AS (
    SELECT
        location_id,
        source_layer,
        geocode_status,
        confidence,
        geom,
        bbox,
        geom IS NOT NULL
            AND (left(geocode_status, 9) = 'resolved_' OR geocode_status = 'manual_override')
            AS is_s0
    FROM geo.locations
),
loc_s AS (
    SELECT *, is_s0 AND confidence >= 0.8 AS is_s1
    FROM loc
),
-- Add object identity and S0/S1 flags to each object-bearing location link.
object_links AS (
    SELECT
        el.source_document_id,
        CASE
            WHEN el.event_id IS NOT NULL THEN 'derived_events'
            WHEN el.financial_transaction_id IS NOT NULL THEN 'financial_transactions'
            WHEN el.investigative_record_id IS NOT NULL THEN 'investigative_records'
        END AS source_object_type,
        COALESCE(el.event_id, el.financial_transaction_id, el.investigative_record_id)
            AS source_object_id,
        l.source_layer,
        l.geocode_status,
        l.is_s0,
        l.is_s1
    FROM geo.entity_locations el
    JOIN loc_s l ON l.location_id = el.location_id
    WHERE el.event_id IS NOT NULL
       OR el.financial_transaction_id IS NOT NULL
       OR el.investigative_record_id IS NOT NULL
),
-- Count and describe the locations themselves (one row per location in the table).
location_stats AS (
    SELECT
        source_layer,
        geocode_status,
        COUNT(DISTINCT location_name) AS distinct_names,
        COUNT(*) FILTER (WHERE geom IS NOT NULL) AS with_point,
        COUNT(*) FILTER (WHERE bbox IS NOT NULL) AS with_bbox,
        COUNT(*) FILTER (WHERE geom IS NULL AND bbox IS NULL) AS no_geometry,
        percentile_cont(0.5) WITHIN GROUP (ORDER BY confidence) AS confidence_p50,
        percentile_cont(0.1) WITHIN GROUP (ORDER BY confidence) AS confidence_p10,
        percentile_cont(0.9) WITHIN GROUP (ORDER BY confidence) AS confidence_p90
    FROM geo.locations
    GROUP BY source_layer, geocode_status
),
-- Count distinct typed objects/documents and objects whose link lacks a document.
object_stats AS (
    SELECT
        source_layer,
        geocode_status,
        COUNT(DISTINCT (source_object_type, source_object_id)) AS distinct_objects,
        COUNT(DISTINCT source_document_id) AS distinct_documents,
        COUNT(DISTINCT (source_object_type, source_object_id))
            FILTER (WHERE source_document_id IS NULL) AS objects_without_document
    FROM object_links
    GROUP BY source_layer, geocode_status
),
-- Build the denominator from every parent object, including objects without locations.
all_objects AS (
    SELECT 'derived_events' AS source_layer, event_id AS source_object_id FROM graph.derived_events
    UNION ALL
    SELECT 'financial_transactions', financial_transaction_id FROM records.financial_transactions
    UNION ALL
    SELECT 'investigative_records', investigative_record_id FROM records.investigative_records
),
-- Coverage is object-level: any eligible linked location covers that object.
layer_summary AS (
    SELECT
        a.source_layer,
        COUNT(*) AS total_objects,
        COUNT(*) FILTER (WHERE EXISTS (
            SELECT 1 FROM object_links ol
            WHERE ol.source_object_type = a.source_layer
              AND ol.source_object_id = a.source_object_id
              AND ol.is_s0
        )) AS objects_in_s0,
        COUNT(*) FILTER (WHERE EXISTS (
            SELECT 1 FROM object_links ol
            WHERE ol.source_object_type = a.source_layer
              AND ol.source_object_id = a.source_object_id
              AND ol.is_s1
        )) AS objects_in_s1
    FROM all_objects a
    GROUP BY a.source_layer
)
SELECT
    ls.source_layer,
    ls.geocode_status,
    ls.distinct_names,
    ls.with_point,
    ls.with_bbox,
    ls.no_geometry,
    COALESCE(os.distinct_objects, 0) AS distinct_objects,
    COALESCE(os.distinct_documents, 0) AS distinct_documents,
    COALESCE(os.objects_without_document, 0) AS objects_without_document,
    ls.confidence_p50,
    ls.confidence_p10,
    ls.confidence_p90,
    lsum.total_objects,
    lsum.objects_in_s0,
    round(lsum.objects_in_s0::numeric / lsum.total_objects, 4) AS s0_share,
    lsum.objects_in_s1,
    round(lsum.objects_in_s1::numeric / lsum.total_objects, 4) AS s1_share
FROM location_stats ls
LEFT JOIN object_stats os
    ON os.source_layer = ls.source_layer AND os.geocode_status = ls.geocode_status
LEFT JOIN layer_summary lsum
    ON lsum.source_layer = ls.source_layer
ORDER BY ls.source_layer, ls.geocode_status

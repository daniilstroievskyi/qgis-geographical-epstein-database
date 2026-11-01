-- Q2: one row per region with S0/S1 counts and ranks (assignment section 4).
-- Source location and region columns are geometry in EPSG:4326: X is longitude,
-- Y is latitude, and coordinates are in degrees. ST_Covers includes boundaries.
-- Transform region geometry to EPSG:8857 (Equal Earth, metres) before area;
-- ST_Area returns m2 there, so divide by 1,000,000 to report km2.

-- Create both variants. Null confidence is excluded from S1.
WITH variants(variant) AS (
    VALUES ('S0'::text), ('S1'::text)
),
-- S0 requires a point and resolved_* or manual_override; S1 also requires >= 0.8.
eligible_locations AS (
    SELECT
        v.variant,
        l.location_id,
        l.geom
    FROM geo.locations l
    CROSS JOIN variants v
    WHERE l.geom IS NOT NULL
      AND (left(l.geocode_status, 9) = 'resolved_'
           OR l.geocode_status = 'manual_override')
      AND (v.variant = 'S0'
           OR (l.confidence IS NOT NULL AND l.confidence >= 0.8))
),
-- Match each eligible point to every region that covers it, including its boundary.
region_locations AS (
    SELECT r.region_id, e.variant, e.location_id
    FROM z2.regions r
    JOIN eligible_locations e
      ON ST_Covers(r.geom, e.geom)
),
-- Count only the three assignment object types; deduplicate by typed ID per region.
object_counts AS (
    SELECT
        rl.region_id,
        rl.variant,
        COUNT(DISTINCT el.event_id) AS event_count,
        COUNT(DISTINCT el.financial_transaction_id) AS transaction_count,
        COUNT(DISTINCT el.investigative_record_id) AS investigative_record_count,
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
    GROUP BY region_id, variant
),
-- Count source documents attached to any eligible location link.
document_counts AS (
    SELECT
        rl.region_id,
        rl.variant,
        COUNT(DISTINCT el.source_document_id) AS document_count
    FROM region_locations rl
    JOIN geo.entity_locations el ON el.location_id = rl.location_id
    WHERE el.source_document_id IS NOT NULL
    GROUP BY rl.region_id, rl.variant
),
-- Cross join preserves every region, including regions with zero matched data.
region_variant AS (
    SELECT
        r.region_id,
        r.region_name,
        ST_Area(ST_Transform(r.geom, 8857)) / 1000000.0 AS area_km2,
        v.variant,
        COALESCE(o.event_count, 0) AS event_count,
        COALESCE(o.transaction_count, 0) AS transaction_count,
        COALESCE(o.investigative_record_count, 0) AS investigative_record_count,
        COALESCE(d.document_count, 0) AS document_count,
        COALESCE(o.object_count, 0) AS object_count
    FROM z2.regions r
    CROSS JOIN variants v
    LEFT JOIN object_counts o
      ON o.region_id = r.region_id AND o.variant = v.variant
    LEFT JOIN document_counts d
      ON d.region_id = r.region_id AND d.variant = v.variant
),
-- Rank by raw counts/density; region_id breaks ties deterministically.
ranked AS (
    SELECT
        rv.*,
        rv.object_count / NULLIF(rv.area_km2, 0) * 10000.0 AS objects_per_10000_km2,
        ROW_NUMBER() OVER (
            PARTITION BY rv.variant
            ORDER BY rv.object_count DESC, rv.region_id ASC
        ) AS count_rank,
        ROW_NUMBER() OVER (
            PARTITION BY rv.variant
            ORDER BY rv.object_count / NULLIF(rv.area_km2, 0) DESC NULLS LAST,
                     rv.region_id ASC
        ) AS density_rank
    FROM region_variant rv
)
-- Pivot S0/S1 back to one row per region for the requested CSV.
SELECT
    region_id,
    region_name,
    ROUND(MAX(area_km2)::numeric, 4) AS area_km2,
    MAX(event_count) FILTER (WHERE variant = 'S0') AS s0_events,
    MAX(transaction_count) FILTER (WHERE variant = 'S0') AS s0_transactions,
    MAX(investigative_record_count) FILTER (WHERE variant = 'S0') AS s0_investigative_records,
    MAX(document_count) FILTER (WHERE variant = 'S0') AS s0_documents,
    MAX(object_count) FILTER (WHERE variant = 'S0') AS s0_objects,
    ROUND(MAX(objects_per_10000_km2) FILTER (WHERE variant = 'S0')::numeric, 6)
        AS s0_objects_per_10000_km2,
    MAX(count_rank) FILTER (WHERE variant = 'S0') AS s0_count_rank,
    MAX(density_rank) FILTER (WHERE variant = 'S0') AS s0_density_rank,
    MAX(event_count) FILTER (WHERE variant = 'S1') AS s1_events,
    MAX(transaction_count) FILTER (WHERE variant = 'S1') AS s1_transactions,
    MAX(investigative_record_count) FILTER (WHERE variant = 'S1') AS s1_investigative_records,
    MAX(document_count) FILTER (WHERE variant = 'S1') AS s1_documents,
    MAX(object_count) FILTER (WHERE variant = 'S1') AS s1_objects,
    ROUND(MAX(objects_per_10000_km2) FILTER (WHERE variant = 'S1')::numeric, 6)
        AS s1_objects_per_10000_km2,
    MAX(count_rank) FILTER (WHERE variant = 'S1') AS s1_count_rank,
    MAX(density_rank) FILTER (WHERE variant = 'S1') AS s1_density_rank
FROM ranked
GROUP BY region_id, region_name
ORDER BY region_id;

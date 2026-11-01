-- Q3 comparison: identify objects present in S0 but absent from an S1 result.
-- Source is Point geometry in EPSG:4326; geography distance uses the WGS84
-- spheroid and returns metres. S0/S1 use the same eligibility rules as Q1/Q2.
-- For nearest-20, distinguish no S1-eligible location from an S1 rank beyond 20.
-- For radius results, distinguish no S1-eligible location from an S1 nearest
-- point outside the radius. A row is one dropped object/scope.
WITH
variants(variant) AS (VALUES ('S0'::text), ('S1'::text)),
origin AS (
    SELECT geom::geography AS geog
    FROM geo.locations
    WHERE location_id = 109 AND geom IS NOT NULL
),
-- Find every location eligible in each variant.
eligible_locations AS (
    SELECT v.variant, l.location_id, l.location_name, l.source_layer,
           l.geocode_status, l.confidence, l.geom
    FROM geo.locations l
    CROSS JOIN variants v
    WHERE l.geom IS NOT NULL
      AND (left(l.geocode_status, 9) = 'resolved_'
           OR l.geocode_status = 'manual_override')
      AND (v.variant = 'S0'
           OR (l.confidence IS NOT NULL AND l.confidence >= 0.8))
),
-- Attach each eligible location to its typed event/transaction/record identity.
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
        e.geocode_status, e.confidence, e.geom
    FROM geo.entity_locations el
    JOIN eligible_locations e ON e.location_id = el.location_id
    WHERE el.event_id IS NOT NULL
       OR el.financial_transaction_id IS NOT NULL
       OR el.investigative_record_id IS NOT NULL
),
-- Compute exact spheroidal distance for every candidate association.
distances AS (
    SELECT ol.*,
           ST_Distance(ol.geom::geography, o.geog, true) AS distance_m
    FROM object_locations ol
    CROSS JOIN origin o
),
-- Select the nearest location per object before ranking objects.
nearest_location AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY variant, source_object_type, source_object_id
        ORDER BY distance_m, location_id
    ) AS location_rank
    FROM distances
),
-- Rank all distinct objects; retaining full ranks lets us explain top-20 exits.
ranked_objects AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY variant
        ORDER BY distance_m, source_object_type, source_object_id, location_id
    ) AS nearest_rank
    FROM nearest_location
    WHERE location_rank = 1
),
-- Pair the S0 and S1 nearest-location/rank records by typed object identity.
paired AS (
    SELECT
        COALESCE(s0.source_object_type, s1.source_object_type) AS source_object_type,
        COALESCE(s0.source_object_id, s1.source_object_id) AS source_object_id,
        s0.distance_m AS s0_distance_m, s0.location_id AS s0_location_id,
        s0.location_name AS s0_location_name,
        s0.geocode_status AS s0_geocode_status, s0.confidence AS s0_confidence,
        s0.nearest_rank AS s0_nearest_rank,
        s1.distance_m AS s1_distance_m, s1.location_id AS s1_location_id,
        s1.location_name AS s1_location_name,
        s1.geocode_status AS s1_geocode_status, s1.confidence AS s1_confidence,
        s1.nearest_rank AS s1_nearest_rank
    FROM (SELECT * FROM ranked_objects WHERE variant = 'S0') s0
    FULL OUTER JOIN (SELECT * FROM ranked_objects WHERE variant = 'S1') s1
      USING (source_object_type, source_object_id)
),
-- The two radius scopes and unbounded nearest-20 scope requested by Q3.
scopes(scope, radius_m) AS (
    VALUES ('within_25km'::text, 25000::double precision),
           ('within_100km'::text, 100000::double precision),
           ('nearest_20'::text, NULL::double precision)
),
-- Keep S0 members that are absent from the corresponding S1 result.
dropped AS (
    SELECT p.*, s.scope, s.radius_m
    FROM paired p
    CROSS JOIN scopes s
    WHERE (s.scope = 'nearest_20'
           AND p.s0_nearest_rank <= 20
           AND (p.s1_nearest_rank IS NULL OR p.s1_nearest_rank > 20))
       OR (s.scope <> 'nearest_20'
           AND p.s0_distance_m <= s.radius_m
           AND (p.s1_distance_m IS NULL OR p.s1_distance_m > s.radius_m))
)
-- Label loss of eligibility separately from radius/rank exclusion.
SELECT scope, source_object_type, source_object_id,
       CASE
           WHEN scope = 'nearest_20' AND s1_nearest_rank IS NULL
               THEN 'no_s1_eligible_location'
           WHEN scope = 'nearest_20' THEN 's1_rank_beyond_20'
           WHEN s1_distance_m IS NULL THEN 'no_s1_eligible_location'
           ELSE 'nearest_s1_location_outside_radius'
       END AS drop_reason,
       s0_distance_m, s0_location_id, s0_location_name,
       s0_geocode_status, s0_confidence, s0_nearest_rank,
       s1_distance_m, s1_location_id, s1_location_name,
       s1_geocode_status, s1_confidence, s1_nearest_rank
FROM dropped
ORDER BY scope, s0_distance_m, source_object_type, source_object_id;

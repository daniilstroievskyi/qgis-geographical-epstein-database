-- Q1: import / data-quality checks. Run: psql -d dbs2_z2_v2 -f sql/audit.sql
-- (assignment section 3, "Co este overit pri import").
-- Checks 1-11 should return zero rows; any row is a problem to report.
-- Checks 12-16 are informational and return the values to compare or describe.
-- Table checksums are checked by the package's own verify.py (run through
-- scripts/package.py on Windows); check 13 repeats the manifest row counts in SQL.

-- 1. geocode_status outside the allowed list.
-- Already blocked by a table constraint; kept as a defensive check.
SELECT location_id, geocode_status
FROM geo.locations
WHERE geocode_status NOT IN (
    'resolved_alias', 'resolved_country', 'resolved_exact', 'resolved_fallback',
    'resolved_postal', 'resolved_region', 'resolved_route', 'resolved_route_partial',
    'unresolved_noise', 'unresolved_place', 'manual_override'
);

-- 2. confidence outside [0, 1].
-- Already blocked by a table constraint; kept as a defensive check.
SELECT location_id, confidence
FROM geo.locations
WHERE confidence IS NOT NULL
  AND (confidence < 0 OR confidence > 1);

-- 3. Resolved / manual_override locations with no geometry.
-- Already blocked by a table constraint; kept as a defensive check.
SELECT location_id, geocode_status, geom
FROM geo.locations
WHERE geom IS NULL
  AND (left(geocode_status, 9) = 'resolved_' OR geocode_status = 'manual_override');

-- 4. Geometry validity, type and SRID.
SELECT location_id, geocode_status
FROM geo.locations
WHERE geom IS NOT NULL
  AND (NOT ST_IsValid(geom) OR GeometryType(geom) <> 'POINT' OR ST_SRID(geom) <> 4326);

SELECT location_id, geocode_status
FROM geo.locations
WHERE bbox IS NOT NULL
  AND (NOT ST_IsValid(bbox) OR GeometryType(bbox) <> 'POLYGON' OR ST_SRID(bbox) <> 4326);

-- 5. Coordinates outside the valid lon/lat range (catches axis-swap style bugs).
SELECT location_id, ST_X(geom) AS lon, ST_Y(geom) AS lat
FROM geo.locations
WHERE geom IS NOT NULL
  AND (ST_X(geom) < -180 OR ST_X(geom) > 180 OR ST_Y(geom) < -90 OR ST_Y(geom) > 90);

-- 6. entity_locations links pointing at a location that does not exist.
-- Already blocked by the location_id foreign key; kept as a defensive check.
SELECT el.entity_location_id
FROM geo.entity_locations el
LEFT JOIN geo.locations l ON l.location_id = el.location_id
WHERE l.location_id IS NULL;

-- 7. entity_locations links that name no document and no entity at all.
-- Already blocked by a table constraint; kept as a defensive check.
SELECT entity_location_id
FROM geo.entity_locations
WHERE source_document_id IS NULL
  AND person_id IS NULL AND kg_entity_id IS NULL
  AND event_id IS NULL AND financial_transaction_id IS NULL AND investigative_record_id IS NULL;

-- 8. source_layer on the location does not match the type of any object link
--    pointing to it. Not enforced by any constraint; a real data-quality finding
--    if it returns rows.
SELECT l.location_id, l.source_layer, el.entity_location_id,
       CASE
           WHEN el.event_id IS NOT NULL THEN 'derived_events'
           WHEN el.financial_transaction_id IS NOT NULL THEN 'financial_transactions'
           WHEN el.investigative_record_id IS NOT NULL THEN 'investigative_records'
       END AS linked_object_type
FROM geo.locations l
JOIN geo.entity_locations el ON el.location_id = l.location_id
WHERE (el.event_id IS NOT NULL OR el.financial_transaction_id IS NOT NULL
       OR el.investigative_record_id IS NOT NULL)
  AND l.source_layer <> CASE
           WHEN el.event_id IS NOT NULL THEN 'derived_events'
           WHEN el.financial_transaction_id IS NOT NULL THEN 'financial_transactions'
           WHEN el.investigative_record_id IS NOT NULL THEN 'investigative_records'
       END;

-- 9. entity_locations links that reference an object that does not exist.
-- Already blocked by the event_id / financial_transaction_id / investigative_record_id
-- foreign keys; kept as a defensive check.
SELECT el.entity_location_id, 'event' AS source_object_type, el.event_id AS source_object_id
FROM geo.entity_locations el
LEFT JOIN graph.derived_events e ON e.event_id = el.event_id
WHERE el.event_id IS NOT NULL AND e.event_id IS NULL
UNION ALL
SELECT el.entity_location_id, 'financial_transaction', el.financial_transaction_id
FROM geo.entity_locations el
LEFT JOIN records.financial_transactions t ON t.financial_transaction_id = el.financial_transaction_id
WHERE el.financial_transaction_id IS NOT NULL AND t.financial_transaction_id IS NULL
UNION ALL
SELECT el.entity_location_id, 'investigative_record', el.investigative_record_id
FROM geo.entity_locations el
LEFT JOIN records.investigative_records r ON r.investigative_record_id = el.investigative_record_id
WHERE el.investigative_record_id IS NOT NULL AND r.investigative_record_id IS NULL;

-- 10. entity_locations links that reference a document that does not exist.
-- Already blocked by the source_document_id foreign key.
SELECT el.entity_location_id, el.source_document_id
FROM geo.entity_locations el
LEFT JOIN meta.documents d ON d.document_id = el.source_document_id
WHERE el.source_document_id IS NOT NULL AND d.document_id IS NULL;

-- 11. Links that reference a person or KG entity that does not exist.
SELECT el.entity_location_id, 'person' AS target_type, el.person_id AS target_id
FROM geo.entity_locations el
LEFT JOIN graph.persons p ON p.person_id = el.person_id
WHERE el.person_id IS NOT NULL AND p.person_id IS NULL
UNION ALL
SELECT el.entity_location_id, 'kg_entity', el.kg_entity_id
FROM geo.entity_locations el
LEFT JOIN graph.kg_entities k ON k.kg_entity_id = el.kg_entity_id
WHERE el.kg_entity_id IS NOT NULL AND k.kg_entity_id IS NULL;

-- 12. Locations used as a route's context point. Informational, not an error.
SELECT l.location_id, l.location_name, r.route_id, r.route_name
FROM geo.locations l
JOIN z2.routes r ON r.context_location_id = l.location_id;

-- 13. Row counts against manifest.json (checks / additional_tables / people_checks).
--     Informational: actual must equal expected on every row.
SELECT t.table_name, t.actual, t.expected, t.actual = t.expected AS matches
FROM (VALUES
    ('geo.locations',                         (SELECT COUNT(*) FROM geo.locations),                         551),
    ('geo.entity_locations',                  (SELECT COUNT(*) FROM geo.entity_locations),                  8849),
    ('graph.event_participants',              (SELECT COUNT(*) FROM graph.event_participants),              2801),
    ('graph.event_participant_person_map',    (SELECT COUNT(*) FROM graph.event_participant_person_map),    2479),
    ('graph.persons',                         (SELECT COUNT(*) FROM graph.persons),                         133),
    ('z2.regions',                            (SELECT COUNT(*) FROM z2.regions),                            258),
    ('z2.routes',                             (SELECT COUNT(*) FROM z2.routes),                             1),
    ('z2.dem',                                (SELECT COUNT(*) FROM z2.dem),                                144)
) AS t(table_name, actual, expected)
ORDER BY t.table_name;

-- 14. What a point represents. The geocoder's request_kind tells whether the
--     point is a place, a postal area, a region/country centroid, or a point
--     on a route (route midpoint/component), not an exact event location.
SELECT source_layer, geocode_status,
       COALESCE(metadata->'geocoding'->>'request_kind', 'no point') AS point_represents,
       COUNT(*) AS locations
FROM geo.locations
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;

-- 15. Region geometry: geom_raw is the source, geom the working copy, and
--     repair_method says how geom was obtained. Every changed region must have
--     a repair_method other than 'none'; the working geom must be valid.
--     Rows returned are the repaired regions (expected: 1, Egypt).
SELECT region_id, region_name, repair_method,
       ST_IsValid(geom_raw) AS raw_valid,
       ST_IsValidReason(geom_raw) AS raw_reason,
       ST_IsValid(geom) AS geom_valid,
       ST_SRID(geom) AS srid,
       ST_NPoints(geom_raw) AS raw_points,
       ST_NPoints(geom) AS geom_points
FROM z2.regions
WHERE repair_method <> 'none'
   OR NOT ST_IsValid(geom_raw)
   OR NOT ST_IsValid(geom)
   OR ST_SRID(geom) <> 4326;

-- 16. Route and raster input: SRID, validity, teaching-transect flag, tiles.
SELECT route_id, route_name, ST_SRID(geom) AS srid, ST_IsValid(geom) AS valid,
       GeometryType(geom) AS geom_type, is_observed_travel, context_location_id
FROM z2.routes;

SELECT COUNT(*) AS tiles,
       MIN(ST_SRID(rast)) AS min_srid, MAX(ST_SRID(rast)) AS max_srid,
       MIN(ST_BandNoDataValue(rast, 1)) AS nodata,
       COUNT(*) FILTER (WHERE ST_Width(rast) <> 300 OR ST_Height(rast) <> 300) AS non_300_tiles
FROM z2.dem;

-- 17. Person / KG links: assignment says they are checked but not counted as
--     objects. Expected: 0 geo links to persons/KG entities (manifest
--     people_checks.geo_person_links = 0); participant map rows must point to
--     existing participants and persons.
SELECT 'geo_person_or_kg_links' AS check_name,
       COUNT(*) FILTER (WHERE person_id IS NOT NULL OR kg_entity_id IS NOT NULL) AS bad_rows
FROM geo.entity_locations
UNION ALL
SELECT 'orphan_participant_map', COUNT(*)
FROM graph.event_participant_person_map m
LEFT JOIN graph.event_participants p ON p.event_participant_id = m.event_participant_id
LEFT JOIN graph.persons pe ON pe.person_id = m.person_id
WHERE p.event_participant_id IS NULL OR pe.person_id IS NULL;

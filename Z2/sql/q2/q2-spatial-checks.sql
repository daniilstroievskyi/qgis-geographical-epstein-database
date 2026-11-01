-- Q2 diagnostics for all locations that have a point, irrespective of S0/S1.
-- Assignment PDF section 4: boundary, multiple-region, and outside-region counts.
-- ST_Covers defines membership, so points on polygon boundaries are included.
-- ST_Touches marks a boundary point; counts below are locations, not objects.

WITH point_membership AS (
    SELECT
        l.location_id,
        COUNT(r.region_id) AS covered_region_count,
        COUNT(r.region_id) FILTER (WHERE ST_Touches(r.geom, l.geom))
            AS boundary_region_count
    FROM geo.locations l
    LEFT JOIN z2.regions r ON ST_Covers(r.geom, l.geom)
    WHERE l.geom IS NOT NULL
    GROUP BY l.location_id
)
SELECT
    COUNT(*) AS point_locations,
    COUNT(*) FILTER (WHERE boundary_region_count > 0) AS locations_on_boundary,
    COUNT(*) FILTER (WHERE covered_region_count > 1) AS locations_in_multiple_regions,
    COUNT(*) FILTER (WHERE covered_region_count = 0) AS locations_outside_all_regions
FROM point_membership;

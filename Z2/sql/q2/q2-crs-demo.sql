-- Q2 CRS demonstration. Source is geometry in EPSG:4326 (degrees): X=longitude,
-- Y=latitude. EPSG:8857 is Equal Earth with projected coordinates in metres.
-- Assignment PDF section 4: coordinate systems and units.
-- ST_SetSRID changes only the label; ST_Transform converts coordinates.
-- ST_Area after transforming returns m2; divide by 1,000,000 for km2.
-- WRONG example: ST_Area(geom) returns a planar number in degree-squared units.

WITH sample_region AS (
    SELECT region_id, geom
    FROM z2.regions
    ORDER BY region_id
    LIMIT 1
)
SELECT
    region_id,
    ST_SRID(geom) AS source_srid,
    ST_AsText(ST_PointOnSurface(geom)) AS point_in_4326_degrees,
    ST_SRID(ST_SetSRID(geom, 8857)) AS set_srid_label,
    ST_AsText(ST_PointOnSurface(ST_SetSRID(geom, 8857))) AS set_srid_keeps_degree_coordinates,
    ST_SRID(ST_Transform(geom, 8857)) AS transformed_srid,
    ST_AsText(ST_PointOnSurface(ST_Transform(geom, 8857))) AS transformed_point_in_metres,
    ST_Area(geom) AS wrong_area_degree_squared,
    ST_Area(ST_Transform(geom, 8857)) / 1000000.0 AS correct_area_km2
FROM sample_region;

-- Q4 input checks: route length and raster tiling/band/NoData metadata.
-- Raster pixels are in EPSG:4326; values in band 1 are metres above EGM2008.
WITH route_check AS (
    SELECT route_id, route_name, geom AS line_4326,
           ST_SRID(geom) AS route_srid,
           ST_Length(ST_Transform(geom, 32620)) AS route_length_m
    FROM z2.routes
    WHERE route_id = 1
),
tile_check AS (
    SELECT COUNT(*) AS tile_count,
           MIN(ST_SRID(rast)) AS raster_srid,
           MIN(ST_NumBands(rast)) AS band_count,
           MIN(ST_Width(rast)) AS tile_width,
           MIN(ST_Height(rast)) AS tile_height,
           MIN(ST_BandNoDataValue(rast, 1)) AS band1_nodata,
           MIN(ST_BandPixelType(rast, 1)) AS band1_pixel_type
    FROM z2.dem
),
-- Same tile selection used by the profile query, including a one-pixel margin.
profile_tiles AS (
    SELECT d.rast
    FROM z2.dem d
    JOIN route_check r
      ON ST_Intersects(d.rast, ST_Expand(ST_Envelope(r.line_4326), 0.0003))
),
profile_mosaic AS (
    SELECT ST_Union(rast, 1, 'LAST') AS rast
    FROM profile_tiles
),
profile_raster_check AS (
    SELECT (SELECT COUNT(*) FROM profile_tiles) AS profile_tile_count,
           ST_Width(m.rast) AS profile_mosaic_width,
           ST_Height(m.rast) AS profile_mosaic_height,
           s.count AS valid_pixel_count,
           ST_BandNoDataValue(m.rast, 1) AS mosaic_nodata,
           s.min AS profile_min_elevation_m,
           s.max AS profile_max_elevation_m
    FROM profile_mosaic m
    CROSS JOIN LATERAL ST_SummaryStats(m.rast, 1, true) s
)
SELECT r.route_id, r.route_name, r.route_srid, r.route_length_m,
       t.tile_count, t.raster_srid, t.band_count, t.tile_width, t.tile_height,
       t.band1_nodata, t.band1_pixel_type,
       p.profile_tile_count, p.profile_mosaic_width, p.profile_mosaic_height,
       p.valid_pixel_count, p.mosaic_nodata,
       p.profile_min_elevation_m, p.profile_max_elevation_m
FROM route_check r
CROSS JOIN tile_check t
CROSS JOIN profile_raster_check p;

-- Q4 profiles along z2.routes route_id=1, in the UTM distance system.
-- The route and source raster are geometry/raster in EPSG:4326; route X/Y are
-- longitude/latitude degrees. EPSG:32620 (UTM 20N) supplies metre distances.
-- Sample points return to the raster CRS before band-1 sampling.
-- ST_Value uses nearest for both intervals and bilinear additionally at 250 m.
-- ST_Union mosaics all aligned tiles so bilinear can see neighbors across tiles.
-- Imported -9999 is NODATA; ST_Value excludes NODATA, while a zero is valid.
WITH
route AS (
    SELECT route_id, route_name, geom AS line_4326,
           ST_Transform(geom, 32620) AS line_utm,
           ST_Length(ST_Transform(geom, 32620)) AS line_length_m
    FROM z2.routes
    WHERE route_id = 1
),
intervals(interval_m) AS (VALUES (250::integer), (1000::integer)),
methods(interval_m, sampling_method) AS (
    VALUES (250::integer, 'nearest'::text),
           (250::integer, 'bilinear'::text),
           (1000::integer, 'nearest'::text)
),
-- Generate regular positions, excluding an endpoint within 1 micrometre;
-- append the exact line end once, including when the last step is shorter.
sample_distances AS (
    SELECT r.route_id, i.interval_m, series.n * i.interval_m::double precision AS distance_m,
           r.line_length_m
    FROM route r
    CROSS JOIN intervals i
    CROSS JOIN LATERAL generate_series(
        0, floor(r.line_length_m / i.interval_m)::integer
    ) AS series(n)
    WHERE series.n * i.interval_m::double precision < r.line_length_m - 0.000001
    UNION ALL
    SELECT r.route_id, i.interval_m, r.line_length_m AS distance_m,
           r.line_length_m
    FROM route r
    CROSS JOIN intervals i
),
-- Build each sampling point by distance fraction along the projected line.
sample_points_utm AS (
    SELECT sd.route_id, r.route_name, sd.interval_m, sd.distance_m,
           sd.line_length_m,
           ST_LineInterpolatePoint(r.line_utm, sd.distance_m / sd.line_length_m) AS point_utm
    FROM sample_distances sd
    JOIN route r USING (route_id)
),
-- Return points to EPSG:4326, the raster's CRS.
sample_points_raster_crs AS (
    SELECT *, ST_Transform(point_utm, 4326) AS point_4326
    FROM sample_points_utm
),
-- Mosaic only tiles intersecting the route envelope buffered by more than one
-- source pixel (0.0003 degrees). This supplies bilinear neighbors across seams
-- without repeatedly sampling or materializing the full 3600 x 3600 raster.
raster_mosaic AS MATERIALIZED (
    SELECT ST_Union(d.rast, 1, 'LAST') AS rast
    FROM z2.dem d
    JOIN route r
      ON ST_Intersects(d.rast, ST_Expand(ST_Envelope(r.line_4326), 0.0003))
),
sample_values AS (
    SELECT p.route_id, p.route_name, p.interval_m, m.sampling_method,
           p.distance_m, p.line_length_m,
           ST_X(p.point_4326) AS longitude,
           ST_Y(p.point_4326) AS latitude,
           ST_Value(r.rast, 1, p.point_4326, true, m.sampling_method) AS elevation_m
    FROM sample_points_raster_crs p
    JOIN methods m USING (interval_m)
    CROSS JOIN raster_mosaic r
),
numbered_samples AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY interval_m, sampling_method ORDER BY distance_m
    ) - 1 AS sample_index
    FROM sample_values
)
-- One row per sample and method; NULL elevation is NODATA, not elevation zero.
SELECT route_id, route_name, interval_m, sampling_method, sample_index,
       line_length_m, distance_m, longitude, latitude, elevation_m,
       (elevation_m IS NULL)::text AS is_nodata
FROM numbered_samples
ORDER BY interval_m, sampling_method, distance_m;

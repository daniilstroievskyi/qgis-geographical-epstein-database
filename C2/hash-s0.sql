COPY (
    WITH study_area AS (
        SELECT ST_GeomFromText(
            'POLYGON((-75 39, -72 39, -75 42, -75 39))',
            4326
        ) AS geom
    ),
    s0 AS (
        SELECT l.location_id
        FROM geo.locations AS l
        CROSS JOIN study_area AS a
        WHERE l.geom IS NOT NULL
          AND NOT ST_IsEmpty(l.geom)
          AND ST_IsValid(l.geom)
          AND ST_Covers(a.geom, l.geom)
    )
    SELECT octet_length(location_id::text) || ':' || location_id::text
    FROM s0
    ORDER BY location_id ASC
) TO STDOUT WITH (FORMAT text, ENCODING 'UTF8');

CREATE EXTENSION IF NOT EXISTS postgis_raster;
CREATE SCHEMA z2;

CREATE TABLE z2.layer_sources (
 source_id text PRIMARY KEY,
 source_version text NOT NULL,
 source_url text NOT NULL,
 source_sha256 text NOT NULL CHECK (source_sha256 ~ '^[0-9a-f]{64}$'),
 license_name text NOT NULL,
 notes jsonb NOT NULL
);

CREATE TABLE z2.regions (
 region_id bigint PRIMARY KEY,
 region_name text NOT NULL,
 region_code text NOT NULL,
 source_id text NOT NULL REFERENCES z2.layer_sources(source_id),
 geom_raw geometry(MultiPolygon,4326) NOT NULL,
 geom geometry(MultiPolygon,4326) NOT NULL,
 repair_method text NOT NULL,
 CHECK (ST_IsValid(geom) AND NOT ST_IsEmpty(geom))
);

CREATE TABLE z2.routes (
 route_id bigint PRIMARY KEY,
 route_name text NOT NULL,
 source_id text NOT NULL REFERENCES z2.layer_sources(source_id),
 context_location_id bigint NOT NULL REFERENCES geo.locations(location_id),
 geom geometry(LineString,4326) NOT NULL,
 is_observed_travel boolean NOT NULL DEFAULT false CHECK (NOT is_observed_travel),
 metadata jsonb NOT NULL,
 CHECK (ST_IsValid(geom) AND NOT ST_IsEmpty(geom))
);

COMMENT ON SCHEMA z2 IS 'Independent teaching layers; original geo/meta/graph/records freeze unchanged';
COMMENT ON TABLE z2.regions IS 'Natural Earth 5.1.1 admin-0, cartographic de facto boundaries, not cadastral truth';
COMMENT ON COLUMN z2.regions.geom_raw IS 'Original selected source geometry before any validity repair';
COMMENT ON TABLE z2.routes IS 'Teacher-authored surface-profile transect, not a route observed in the corpus';

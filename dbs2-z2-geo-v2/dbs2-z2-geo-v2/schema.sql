--
-- PostgreSQL database dump
--

\restrict aSVYkIJNVrSYLj6WjmM9nlIbQfW5g9EIE1gu6hiE4WfvjaRbGqMePD6nsbZm8jD

-- Dumped from database version 18.6 (Postgres.app)
-- Dumped by pg_dump version 18.6 (Postgres.app)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: geo; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA geo;


--
-- Name: graph; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA graph;


--
-- Name: meta; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA meta;


--
-- Name: records; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA records;


--
-- Name: z2; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA z2;


--
-- Name: SCHEMA z2; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA z2 IS 'Independent teaching layers; original geo/meta/graph/records freeze unchanged';


--
-- Name: pg_trgm; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA public;


--
-- Name: EXTENSION pg_trgm; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pg_trgm IS 'text similarity measurement and index searching based on trigrams';


--
-- Name: postgis; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA public;


--
-- Name: EXTENSION postgis; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION postgis IS 'PostGIS geometry and geography spatial types and functions';


--
-- Name: postgis_raster; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS postgis_raster WITH SCHEMA public;


--
-- Name: EXTENSION postgis_raster; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION postgis_raster IS 'PostGIS raster types and functions';


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: entity_locations; Type: TABLE; Schema: geo; Owner: -
--

CREATE TABLE geo.entity_locations (
    entity_location_id bigint NOT NULL,
    location_id bigint NOT NULL,
    source_document_id bigint,
    person_id bigint,
    kg_entity_id bigint,
    event_id bigint,
    financial_transaction_id bigint,
    investigative_record_id bigint,
    relationship_type text DEFAULT 'mentioned_in'::text NOT NULL,
    confidence double precision,
    source_document_count integer,
    note text,
    CONSTRAINT c2_entity_locations_confidence_check CHECK (((confidence IS NULL) OR ((confidence >= (0)::double precision) AND (confidence <= (1)::double precision)))),
    CONSTRAINT c2_entity_locations_document_count_check CHECK (((source_document_count IS NULL) OR (source_document_count >= 0))),
    CONSTRAINT c2_entity_locations_one_entity_check CHECK ((num_nonnulls(person_id, kg_entity_id, event_id, financial_transaction_id, investigative_record_id) = 1)),
    CONSTRAINT entity_locations_check CHECK ((num_nonnulls(source_document_id, person_id, kg_entity_id, event_id, financial_transaction_id, investigative_record_id) >= 1))
);


--
-- Name: entity_locations_entity_location_id_seq; Type: SEQUENCE; Schema: geo; Owner: -
--

ALTER TABLE geo.entity_locations ALTER COLUMN entity_location_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME geo.entity_locations_entity_location_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: locations; Type: TABLE; Schema: geo; Owner: -
--

CREATE TABLE geo.locations (
    location_id bigint NOT NULL,
    location_name text NOT NULL,
    normalized_location_name text NOT NULL,
    source_layer text NOT NULL,
    geocode_status text DEFAULT 'unresolved_place'::text NOT NULL,
    confidence double precision,
    geom public.geometry(Point,4326),
    bbox public.geometry(Polygon,4326),
    metadata jsonb,
    CONSTRAINT c2_locations_confidence_check CHECK (((confidence IS NULL) OR ((confidence >= (0)::double precision) AND (confidence <= (1)::double precision)))),
    CONSTRAINT c2_locations_resolved_geometry_check CHECK (((geom IS NOT NULL) OR ((geocode_status !~~ 'resolved_%'::text) AND (geocode_status <> 'manual_override'::text)))),
    CONSTRAINT c2_locations_status_check CHECK ((geocode_status = ANY (ARRAY['resolved_alias'::text, 'resolved_country'::text, 'resolved_exact'::text, 'resolved_fallback'::text, 'resolved_postal'::text, 'resolved_region'::text, 'resolved_route'::text, 'resolved_route_partial'::text, 'unresolved_noise'::text, 'unresolved_place'::text, 'manual_override'::text])))
);


--
-- Name: locations_location_id_seq; Type: SEQUENCE; Schema: geo; Owner: -
--

ALTER TABLE geo.locations ALTER COLUMN location_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME geo.locations_location_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: derived_events; Type: TABLE; Schema: graph; Owner: -
--

CREATE TABLE graph.derived_events (
    event_id bigint NOT NULL,
    event_date_raw text,
    event_date date,
    event_end_date_raw text,
    event_end_date date,
    event_type text,
    track text,
    headline text,
    location_raw text,
    amount numeric(18,2),
    currency text,
    payer text,
    payee text,
    route_from text,
    route_to text,
    aircraft text,
    time_of_day text,
    confidence text,
    narrative text
);


--
-- Name: event_participant_person_map; Type: TABLE; Schema: graph; Owner: -
--

CREATE TABLE graph.event_participant_person_map (
    event_participant_id bigint NOT NULL,
    person_id bigint NOT NULL,
    match_method text NOT NULL,
    match_confidence numeric(5,4),
    is_primary boolean DEFAULT true NOT NULL,
    note text,
    CONSTRAINT event_participant_person_map_match_confidence_check CHECK (((match_confidence IS NULL) OR ((match_confidence >= (0)::numeric) AND (match_confidence <= (1)::numeric))))
);


--
-- Name: event_participant_resolution_candidates; Type: TABLE; Schema: graph; Owner: -
--

CREATE TABLE graph.event_participant_resolution_candidates (
    candidate_id bigint NOT NULL,
    event_participant_id bigint CONSTRAINT event_participant_resolution_cand_event_participant_id_not_null NOT NULL,
    person_id bigint NOT NULL,
    match_method text NOT NULL,
    similarity_score numeric(6,5),
    candidate_rank integer,
    note text
);


--
-- Name: event_participant_resolution_candidates_candidate_id_seq; Type: SEQUENCE; Schema: graph; Owner: -
--

ALTER TABLE graph.event_participant_resolution_candidates ALTER COLUMN candidate_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME graph.event_participant_resolution_candidates_candidate_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: event_participants; Type: TABLE; Schema: graph; Owner: -
--

CREATE TABLE graph.event_participants (
    event_participant_id bigint NOT NULL,
    event_id bigint NOT NULL,
    person_name_raw text NOT NULL,
    role text
);


--
-- Name: kg_entities; Type: TABLE; Schema: graph; Owner: -
--

CREATE TABLE graph.kg_entities (
    kg_entity_id bigint NOT NULL,
    name text NOT NULL,
    entity_type text NOT NULL,
    description text,
    metadata_raw text,
    metadata jsonb
);


--
-- Name: persons; Type: TABLE; Schema: graph; Owner: -
--

CREATE TABLE graph.persons (
    person_id bigint NOT NULL,
    canonical_name text NOT NULL,
    slug text,
    category text,
    aliases_raw text,
    aliases jsonb,
    search_terms_raw text,
    search_terms jsonb,
    sources_raw text,
    sources jsonb,
    notes text
);


--
-- Name: dataset_sources; Type: TABLE; Schema: meta; Owner: -
--

CREATE TABLE meta.dataset_sources (
    dataset_code text NOT NULL,
    source_group text,
    description text,
    snapshot_version text DEFAULT 'dbs2-dataset-v1'::text NOT NULL
);


--
-- Name: documents; Type: TABLE; Schema: meta; Owner: -
--

CREATE TABLE meta.documents (
    document_id bigint NOT NULL,
    file_key text NOT NULL,
    dataset_code text NOT NULL,
    full_text text,
    document_type text,
    doc_date_raw text,
    doc_date date,
    is_photo boolean DEFAULT false NOT NULL,
    has_handwriting boolean DEFAULT false NOT NULL,
    has_stamps boolean DEFAULT false NOT NULL,
    ocr_source text,
    additional_notes text,
    page_number_raw text,
    document_number text,
    char_count integer,
    created_at_raw text,
    created_at timestamp with time zone,
    email_fields_raw text,
    email_fields jsonb
);


--
-- Name: financial_transactions; Type: TABLE; Schema: records; Owner: -
--

CREATE TABLE records.financial_transactions (
    financial_transaction_id bigint NOT NULL,
    document_id bigint NOT NULL,
    raw_file_key text NOT NULL,
    dataset_code text NOT NULL,
    transaction_date_raw text,
    transaction_date date,
    amount numeric(18,2),
    currency text,
    merchant_name text,
    merchant_raw text,
    merchant_category text,
    location text,
    cardholder text,
    description text,
    card_type text,
    account_digits text,
    statement_date_raw text,
    statement_date date,
    flight_from text,
    flight_to text,
    flight_carrier text,
    flight_departure_raw text,
    flight_departure timestamp without time zone,
    flight_ticket text,
    flight_passenger text,
    source_page integer,
    extraction_model text,
    extraction_confidence double precision
);


--
-- Name: investigative_records; Type: TABLE; Schema: records; Owner: -
--

CREATE TABLE records.investigative_records (
    investigative_record_id bigint NOT NULL,
    document_id bigint NOT NULL,
    raw_file_key text NOT NULL,
    dataset_code text NOT NULL,
    record_type text,
    person_name text,
    address text,
    city text,
    state text,
    zip text,
    phone_number text,
    associated_person text,
    date_start_raw text,
    date_start date,
    date_end_raw text,
    date_end date,
    item_number text,
    item_description text,
    location_found text,
    case_number text,
    agency text,
    agent_name text,
    vin text,
    vehicle_year text,
    vehicle_make text,
    vehicle_model text,
    vehicle_body text,
    plate_number text,
    plate_state text,
    owner_name text,
    purchase_price numeric(18,2),
    source_page integer,
    extraction_model text,
    extraction_confidence double precision
);


--
-- Name: dem; Type: TABLE; Schema: z2; Owner: -
--

CREATE TABLE z2.dem (
    rid integer NOT NULL,
    rast public.raster,
    filename text,
    CONSTRAINT enforce_height_rast CHECK ((public.st_height(rast) = 300)),
    CONSTRAINT enforce_nodata_values_rast CHECK ((public._raster_constraint_nodata_values(rast) = '{-9999.0000000000}'::numeric[])),
    CONSTRAINT enforce_num_bands_rast CHECK ((public.st_numbands(rast) = 1)),
    CONSTRAINT enforce_out_db_rast CHECK ((public._raster_constraint_out_db(rast) = '{f}'::boolean[])),
    CONSTRAINT enforce_pixel_types_rast CHECK ((public._raster_constraint_pixel_types(rast) = '{32BF}'::text[])),
    CONSTRAINT enforce_same_alignment_rast CHECK (public.st_samealignment(rast, '0100000000DFBC9A785634323FDFBC9A78563432BF13CF8A46024050C04D3C2B1A0900334000000000000000000000000000000000E610000001000100'::public.raster)),
    CONSTRAINT enforce_scalex_rast CHECK ((round((public.st_scalex(rast))::numeric, 10) = round(0.0002777777777777778, 10))),
    CONSTRAINT enforce_scaley_rast CHECK ((round((public.st_scaley(rast))::numeric, 10) = round('-0.0002777777777777778'::numeric, 10))),
    CONSTRAINT enforce_srid_rast CHECK ((public.st_srid(rast) = 4326)),
    CONSTRAINT enforce_width_rast CHECK ((public.st_width(rast) = 300))
);


--
-- Name: TABLE dem; Type: COMMENT; Schema: z2; Owner: -
--

COMMENT ON TABLE z2.dem IS 'In-db, lossless 300x300 tiling of Copernicus GLO-30 N18W065 DSM';


--
-- Name: dem_rid_seq; Type: SEQUENCE; Schema: z2; Owner: -
--

CREATE SEQUENCE z2.dem_rid_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: dem_rid_seq; Type: SEQUENCE OWNED BY; Schema: z2; Owner: -
--

ALTER SEQUENCE z2.dem_rid_seq OWNED BY z2.dem.rid;


--
-- Name: layer_sources; Type: TABLE; Schema: z2; Owner: -
--

CREATE TABLE z2.layer_sources (
    source_id text NOT NULL,
    source_version text NOT NULL,
    source_url text NOT NULL,
    source_sha256 text NOT NULL,
    license_name text NOT NULL,
    notes jsonb NOT NULL,
    CONSTRAINT layer_sources_source_sha256_check CHECK ((source_sha256 ~ '^[0-9a-f]{64}$'::text))
);


--
-- Name: regions; Type: TABLE; Schema: z2; Owner: -
--

CREATE TABLE z2.regions (
    region_id bigint NOT NULL,
    region_name text NOT NULL,
    region_code text NOT NULL,
    source_id text NOT NULL,
    geom_raw public.geometry(MultiPolygon,4326) NOT NULL,
    geom public.geometry(MultiPolygon,4326) NOT NULL,
    repair_method text NOT NULL,
    CONSTRAINT regions_geom_check CHECK ((public.st_isvalid(geom) AND (NOT public.st_isempty(geom))))
);


--
-- Name: TABLE regions; Type: COMMENT; Schema: z2; Owner: -
--

COMMENT ON TABLE z2.regions IS 'Natural Earth 5.1.1 admin-0, cartographic de facto boundaries, not cadastral truth';


--
-- Name: COLUMN regions.geom_raw; Type: COMMENT; Schema: z2; Owner: -
--

COMMENT ON COLUMN z2.regions.geom_raw IS 'Original selected source geometry before any validity repair';


--
-- Name: routes; Type: TABLE; Schema: z2; Owner: -
--

CREATE TABLE z2.routes (
    route_id bigint NOT NULL,
    route_name text NOT NULL,
    source_id text NOT NULL,
    context_location_id bigint NOT NULL,
    geom public.geometry(LineString,4326) NOT NULL,
    is_observed_travel boolean DEFAULT false NOT NULL,
    metadata jsonb NOT NULL,
    CONSTRAINT routes_geom_check CHECK ((public.st_isvalid(geom) AND (NOT public.st_isempty(geom)))),
    CONSTRAINT routes_is_observed_travel_check CHECK ((NOT is_observed_travel))
);


--
-- Name: TABLE routes; Type: COMMENT; Schema: z2; Owner: -
--

COMMENT ON TABLE z2.routes IS 'Teacher-authored surface-profile transect, not a route observed in the corpus';


--
-- Name: dem rid; Type: DEFAULT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.dem ALTER COLUMN rid SET DEFAULT nextval('z2.dem_rid_seq'::regclass);


--
-- Name: entity_locations entity_locations_pkey; Type: CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_pkey PRIMARY KEY (entity_location_id);


--
-- Name: locations locations_normalized_location_name_source_layer_key; Type: CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.locations
    ADD CONSTRAINT locations_normalized_location_name_source_layer_key UNIQUE (normalized_location_name, source_layer);


--
-- Name: locations locations_pkey; Type: CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.locations
    ADD CONSTRAINT locations_pkey PRIMARY KEY (location_id);


--
-- Name: derived_events derived_events_pkey; Type: CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.derived_events
    ADD CONSTRAINT derived_events_pkey PRIMARY KEY (event_id);


--
-- Name: event_participant_person_map event_participant_person_map_pkey; Type: CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participant_person_map
    ADD CONSTRAINT event_participant_person_map_pkey PRIMARY KEY (event_participant_id, person_id);


--
-- Name: event_participant_resolution_candidates event_participant_resolution_candidates_pkey; Type: CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participant_resolution_candidates
    ADD CONSTRAINT event_participant_resolution_candidates_pkey PRIMARY KEY (candidate_id);


--
-- Name: event_participants event_participants_pkey; Type: CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participants
    ADD CONSTRAINT event_participants_pkey PRIMARY KEY (event_participant_id);


--
-- Name: kg_entities kg_entities_pkey; Type: CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.kg_entities
    ADD CONSTRAINT kg_entities_pkey PRIMARY KEY (kg_entity_id);


--
-- Name: persons persons_pkey; Type: CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.persons
    ADD CONSTRAINT persons_pkey PRIMARY KEY (person_id);


--
-- Name: dataset_sources dataset_sources_pkey; Type: CONSTRAINT; Schema: meta; Owner: -
--

ALTER TABLE ONLY meta.dataset_sources
    ADD CONSTRAINT dataset_sources_pkey PRIMARY KEY (dataset_code);


--
-- Name: documents documents_file_key_key; Type: CONSTRAINT; Schema: meta; Owner: -
--

ALTER TABLE ONLY meta.documents
    ADD CONSTRAINT documents_file_key_key UNIQUE (file_key);


--
-- Name: documents documents_pkey; Type: CONSTRAINT; Schema: meta; Owner: -
--

ALTER TABLE ONLY meta.documents
    ADD CONSTRAINT documents_pkey PRIMARY KEY (document_id);


--
-- Name: financial_transactions financial_transactions_pkey; Type: CONSTRAINT; Schema: records; Owner: -
--

ALTER TABLE ONLY records.financial_transactions
    ADD CONSTRAINT financial_transactions_pkey PRIMARY KEY (financial_transaction_id);


--
-- Name: investigative_records investigative_records_pkey; Type: CONSTRAINT; Schema: records; Owner: -
--

ALTER TABLE ONLY records.investigative_records
    ADD CONSTRAINT investigative_records_pkey PRIMARY KEY (investigative_record_id);


--
-- Name: dem dem_pkey; Type: CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.dem
    ADD CONSTRAINT dem_pkey PRIMARY KEY (rid);


--
-- Name: dem enforce_max_extent_rast; Type: CHECK CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE z2.dem
    ADD CONSTRAINT enforce_max_extent_rast CHECK ((public.st_envelope(rast) OPERATOR(public.@) '0103000020E6100000010000000500000013CF8A46024050C04D3C2B1A0900324013CF8A46024050C04D3C2B1A0900334013CF8A46020050C04D3C2B1A0900334013CF8A46020050C04D3C2B1A0900324013CF8A46024050C04D3C2B1A09003240'::public.geometry)) NOT VALID;


--
-- Name: layer_sources layer_sources_pkey; Type: CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.layer_sources
    ADD CONSTRAINT layer_sources_pkey PRIMARY KEY (source_id);


--
-- Name: regions regions_pkey; Type: CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.regions
    ADD CONSTRAINT regions_pkey PRIMARY KEY (region_id);


--
-- Name: routes routes_pkey; Type: CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.routes
    ADD CONSTRAINT routes_pkey PRIMARY KEY (route_id);


--
-- Name: entity_locations_event_idx; Type: INDEX; Schema: geo; Owner: -
--

CREATE INDEX entity_locations_event_idx ON geo.entity_locations USING btree (event_id);


--
-- Name: entity_locations_financial_idx; Type: INDEX; Schema: geo; Owner: -
--

CREATE INDEX entity_locations_financial_idx ON geo.entity_locations USING btree (financial_transaction_id);


--
-- Name: entity_locations_investigative_idx; Type: INDEX; Schema: geo; Owner: -
--

CREATE INDEX entity_locations_investigative_idx ON geo.entity_locations USING btree (investigative_record_id);


--
-- Name: entity_locations_location_idx; Type: INDEX; Schema: geo; Owner: -
--

CREATE INDEX entity_locations_location_idx ON geo.entity_locations USING btree (location_id);


--
-- Name: entity_locations_source_document_idx; Type: INDEX; Schema: geo; Owner: -
--

CREATE INDEX entity_locations_source_document_idx ON geo.entity_locations USING btree (source_document_id);


--
-- Name: derived_events_date_type_idx; Type: INDEX; Schema: graph; Owner: -
--

CREATE INDEX derived_events_date_type_idx ON graph.derived_events USING btree (event_date, event_type);


--
-- Name: event_participant_candidates_participant_idx; Type: INDEX; Schema: graph; Owner: -
--

CREATE INDEX event_participant_candidates_participant_idx ON graph.event_participant_resolution_candidates USING btree (event_participant_id, candidate_rank);


--
-- Name: event_participant_map_person_idx; Type: INDEX; Schema: graph; Owner: -
--

CREATE INDEX event_participant_map_person_idx ON graph.event_participant_person_map USING btree (person_id);


--
-- Name: event_participants_event_idx; Type: INDEX; Schema: graph; Owner: -
--

CREATE INDEX event_participants_event_idx ON graph.event_participants USING btree (event_id);


--
-- Name: event_participants_name_trgm_idx; Type: INDEX; Schema: graph; Owner: -
--

CREATE INDEX event_participants_name_trgm_idx ON graph.event_participants USING gin (person_name_raw public.gin_trgm_ops);


--
-- Name: persons_canonical_name_idx; Type: INDEX; Schema: graph; Owner: -
--

CREATE INDEX persons_canonical_name_idx ON graph.persons USING btree (canonical_name);


--
-- Name: persons_canonical_name_trgm_idx; Type: INDEX; Schema: graph; Owner: -
--

CREATE INDEX persons_canonical_name_trgm_idx ON graph.persons USING gin (canonical_name public.gin_trgm_ops);


--
-- Name: documents_dataset_doc_date_idx; Type: INDEX; Schema: meta; Owner: -
--

CREATE INDEX documents_dataset_doc_date_idx ON meta.documents USING btree (dataset_code, doc_date);


--
-- Name: documents_doc_date_id_idx; Type: INDEX; Schema: meta; Owner: -
--

CREATE INDEX documents_doc_date_id_idx ON meta.documents USING btree (doc_date, document_id);


--
-- Name: documents_document_number_trgm_idx; Type: INDEX; Schema: meta; Owner: -
--

CREATE INDEX documents_document_number_trgm_idx ON meta.documents USING gin (document_number public.gin_trgm_ops);


--
-- Name: documents_document_type_idx; Type: INDEX; Schema: meta; Owner: -
--

CREATE INDEX documents_document_type_idx ON meta.documents USING btree (document_type);


--
-- Name: documents_file_key_prefix8_idx; Type: INDEX; Schema: meta; Owner: -
--

CREATE INDEX documents_file_key_prefix8_idx ON meta.documents USING btree ("left"(file_key, 8));


--
-- Name: documents_file_key_trgm_idx; Type: INDEX; Schema: meta; Owner: -
--

CREATE INDEX documents_file_key_trgm_idx ON meta.documents USING gin (file_key public.gin_trgm_ops);


--
-- Name: financial_transactions_date_idx; Type: INDEX; Schema: records; Owner: -
--

CREATE INDEX financial_transactions_date_idx ON records.financial_transactions USING btree (transaction_date);


--
-- Name: financial_transactions_document_idx; Type: INDEX; Schema: records; Owner: -
--

CREATE INDEX financial_transactions_document_idx ON records.financial_transactions USING btree (document_id);


--
-- Name: financial_transactions_merchant_idx; Type: INDEX; Schema: records; Owner: -
--

CREATE INDEX financial_transactions_merchant_idx ON records.financial_transactions USING btree (merchant_name);


--
-- Name: investigative_records_document_idx; Type: INDEX; Schema: records; Owner: -
--

CREATE INDEX investigative_records_document_idx ON records.investigative_records USING btree (document_id);


--
-- Name: dem_st_convexhull_idx; Type: INDEX; Schema: z2; Owner: -
--

CREATE INDEX dem_st_convexhull_idx ON z2.dem USING gist (public.st_convexhull(rast));


--
-- Name: entity_locations entity_locations_event_id_fkey; Type: FK CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_event_id_fkey FOREIGN KEY (event_id) REFERENCES graph.derived_events(event_id) ON DELETE CASCADE;


--
-- Name: entity_locations entity_locations_financial_transaction_id_fkey; Type: FK CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_financial_transaction_id_fkey FOREIGN KEY (financial_transaction_id) REFERENCES records.financial_transactions(financial_transaction_id) ON DELETE CASCADE;


--
-- Name: entity_locations entity_locations_investigative_record_id_fkey; Type: FK CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_investigative_record_id_fkey FOREIGN KEY (investigative_record_id) REFERENCES records.investigative_records(investigative_record_id) ON DELETE CASCADE;


--
-- Name: entity_locations entity_locations_kg_entity_id_fkey; Type: FK CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_kg_entity_id_fkey FOREIGN KEY (kg_entity_id) REFERENCES graph.kg_entities(kg_entity_id) ON DELETE CASCADE;


--
-- Name: entity_locations entity_locations_location_id_fkey; Type: FK CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_location_id_fkey FOREIGN KEY (location_id) REFERENCES geo.locations(location_id) ON DELETE CASCADE;


--
-- Name: entity_locations entity_locations_person_id_fkey; Type: FK CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_person_id_fkey FOREIGN KEY (person_id) REFERENCES graph.persons(person_id) ON DELETE CASCADE;


--
-- Name: entity_locations entity_locations_source_document_id_fkey; Type: FK CONSTRAINT; Schema: geo; Owner: -
--

ALTER TABLE ONLY geo.entity_locations
    ADD CONSTRAINT entity_locations_source_document_id_fkey FOREIGN KEY (source_document_id) REFERENCES meta.documents(document_id) ON DELETE CASCADE;


--
-- Name: event_participant_person_map event_participant_person_map_event_participant_id_fkey; Type: FK CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participant_person_map
    ADD CONSTRAINT event_participant_person_map_event_participant_id_fkey FOREIGN KEY (event_participant_id) REFERENCES graph.event_participants(event_participant_id) ON DELETE CASCADE;


--
-- Name: event_participant_person_map event_participant_person_map_person_id_fkey; Type: FK CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participant_person_map
    ADD CONSTRAINT event_participant_person_map_person_id_fkey FOREIGN KEY (person_id) REFERENCES graph.persons(person_id) ON DELETE CASCADE;


--
-- Name: event_participant_resolution_candidates event_participant_resolution_candidat_event_participant_id_fkey; Type: FK CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participant_resolution_candidates
    ADD CONSTRAINT event_participant_resolution_candidat_event_participant_id_fkey FOREIGN KEY (event_participant_id) REFERENCES graph.event_participants(event_participant_id) ON DELETE CASCADE;


--
-- Name: event_participant_resolution_candidates event_participant_resolution_candidates_person_id_fkey; Type: FK CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participant_resolution_candidates
    ADD CONSTRAINT event_participant_resolution_candidates_person_id_fkey FOREIGN KEY (person_id) REFERENCES graph.persons(person_id) ON DELETE CASCADE;


--
-- Name: event_participants event_participants_event_id_fkey; Type: FK CONSTRAINT; Schema: graph; Owner: -
--

ALTER TABLE ONLY graph.event_participants
    ADD CONSTRAINT event_participants_event_id_fkey FOREIGN KEY (event_id) REFERENCES graph.derived_events(event_id) ON DELETE CASCADE;


--
-- Name: documents documents_dataset_code_fkey; Type: FK CONSTRAINT; Schema: meta; Owner: -
--

ALTER TABLE ONLY meta.documents
    ADD CONSTRAINT documents_dataset_code_fkey FOREIGN KEY (dataset_code) REFERENCES meta.dataset_sources(dataset_code);


--
-- Name: financial_transactions financial_transactions_dataset_code_fkey; Type: FK CONSTRAINT; Schema: records; Owner: -
--

ALTER TABLE ONLY records.financial_transactions
    ADD CONSTRAINT financial_transactions_dataset_code_fkey FOREIGN KEY (dataset_code) REFERENCES meta.dataset_sources(dataset_code);


--
-- Name: financial_transactions financial_transactions_document_id_fkey; Type: FK CONSTRAINT; Schema: records; Owner: -
--

ALTER TABLE ONLY records.financial_transactions
    ADD CONSTRAINT financial_transactions_document_id_fkey FOREIGN KEY (document_id) REFERENCES meta.documents(document_id) ON DELETE CASCADE;


--
-- Name: investigative_records investigative_records_dataset_code_fkey; Type: FK CONSTRAINT; Schema: records; Owner: -
--

ALTER TABLE ONLY records.investigative_records
    ADD CONSTRAINT investigative_records_dataset_code_fkey FOREIGN KEY (dataset_code) REFERENCES meta.dataset_sources(dataset_code);


--
-- Name: investigative_records investigative_records_document_id_fkey; Type: FK CONSTRAINT; Schema: records; Owner: -
--

ALTER TABLE ONLY records.investigative_records
    ADD CONSTRAINT investigative_records_document_id_fkey FOREIGN KEY (document_id) REFERENCES meta.documents(document_id) ON DELETE CASCADE;


--
-- Name: regions regions_source_id_fkey; Type: FK CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.regions
    ADD CONSTRAINT regions_source_id_fkey FOREIGN KEY (source_id) REFERENCES z2.layer_sources(source_id);


--
-- Name: routes routes_context_location_id_fkey; Type: FK CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.routes
    ADD CONSTRAINT routes_context_location_id_fkey FOREIGN KEY (context_location_id) REFERENCES geo.locations(location_id);


--
-- Name: routes routes_source_id_fkey; Type: FK CONSTRAINT; Schema: z2; Owner: -
--

ALTER TABLE ONLY z2.routes
    ADD CONSTRAINT routes_source_id_fkey FOREIGN KEY (source_id) REFERENCES z2.layer_sources(source_id);


--
-- PostgreSQL database dump complete
--

\unrestrict aSVYkIJNVrSYLj6WjmM9nlIbQfW5g9EIE1gu6hiE4WfvjaRbGqMePD6nsbZm8jD


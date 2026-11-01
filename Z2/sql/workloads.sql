-- Q2-Q4 workloads: regions, radius/nearest, elevation profile (sections 4-6).
-- Run from the solution folder:  psql -X -d dbs2_z2_v2 -f sql/workloads.sql
-- Each included file is one read-only query; nothing is created or modified.
-- The CSVs in results/ are written by scripts/export_q2_csv.py,
-- export_q3_csv.py and export_q4_csv.py from these same files.
-- Source data: geometry EPSG:4326 (X = longitude, Y = latitude, degrees).

\set ON_ERROR_STOP on
\pset pager off

-- Q2: regions (ST_Covers in EPSG:4326, area in EPSG:8857 m2 -> km2)
\echo '== Q2 regions (258 rows, S0 and S1) =='
\ir q2/q2-regions.sql
\echo '== Q2 boundary / multiple-region / outside checks (locations) =='
\ir q2/q2-spatial-checks.sql
\echo '== Q2 ST_SetSRID vs ST_Transform demonstration =='
\ir q2/q2-crs-demo.sql

-- Q3: location 109, geography on the WGS84 spheroid, metres
\echo '== Q3 radius summary (25 km, 100 km) =='
\ir q3/q3-radius-summary.sql
\echo '== Q3 nearest 20 objects =='
\ir q3/q3-nearest.sql
\echo '== Q3 objects dropped from S0 results in S1 =='
\ir q3/q3-dropped.sql
\echo '== Q3 25 km optimized vs reference rows =='
\ir q3/q3-radius-validation.sql

-- Q4: route 1 in EPSG:32620 (metres), raster sampled in EPSG:4326
\echo '== Q4 raster and route checks =='
\ir q4/q4-raster-checks.sql
\echo '== Q4 profile samples (250 m nearest+bilinear, 1000 m nearest) =='
\ir q4/q4-profile-samples.sql

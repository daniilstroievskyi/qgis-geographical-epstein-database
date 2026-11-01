-- Main SQL setup and control entrypoint for an already-restored Z2 database.
-- Run from any directory with:
--   psql -X -v ON_ERROR_STOP=1 -d dbs2_z2_v2 -f sql/setup.sql
-- The supplied package's restore.py creates the source tables. This script
-- runs the import audit and Q2-Q4 workloads, creates the solution's read-only
-- Q5 publication views, and runs their control queries.

\set ON_ERROR_STOP on
\pset pager off

\echo '== Q1 import audit =='
\ir audit.sql
\echo '== Q2-Q4 analytical workloads =='
\ir workloads.sql
\echo '== Q5 publication views and controls =='
\ir q5-publication.sql

# P1 Z1 input and restore bundle

This folder contains the source code and pinned source manifest needed to
re-create the Z1 database used by P1. It deliberately contains no downloaded
Parquet dataset, database dump, credentials, Docker image, virtual environment,
or cache. The full input is fetched from the pinned Hugging Face dataset revision
in `source-manifest.json` by `scripts/download_z1.py`.

## P1 experiment

P1 runs on database `dbs2`, schema `z1`, using the complete
`financial_transactions` layer. It uses the existing Q4_FILTER aggregate for
currency `USD` and normalized merchant `fedex`. The single changed measure is
the presence of `financial_currency_merchant_btree` on
`(currency, search_value)`. `../sql/performance-p1.sql` is the exact query used
by the benchmark; `sql/query-indexes.sql` contains the indexed definition.
Only that Z1 query block and index definition are included. The shared model,
source, transformation, and database modules remain because the full Z1 downloader
and importer depend on them; unrelated query runners and index setup scripts are
excluded.

The benchmark runner is `../scripts/benchmark.py p1` (shared with P2). It
expects the full import to be complete, takes one warm-up and ten measured runs
per variant (index absent, then present), saves the full
`EXPLAIN (ANALYZE, BUFFERS, SETTINGS)` plans, checks that both result CSVs are
identical, and leaves the P1 index in place. The files in
`../results/performance/p1/` are `timings.csv` (all runs), `summary.csv` (p50,
p95, min, max, result SHA-256), the two result CSVs, `plan-before.txt`,
`plan-after.txt` and `environment.json`. `../performance-report.md` explains them.

## Restore the Z1 input

Requirements: PostgreSQL 18, Python 3.10 or later, and internet access for the
one-time pinned source download. Docker is not required; a locally installed
PostgreSQL service works.

1. From this folder, make a private local settings file and set a local password:

   ```powershell
   Copy-Item .env.example .env
   ```

   `.env` is ignored and must not be submitted. Create database `dbs2` in your
   local PostgreSQL service and configure its host, port, database, user, and
   password in `.env`.

2. Create the environment and install the pinned dependencies:

   ```powershell
   py -3.13 -m venv .venv
   .\.venv\Scripts\python.exe -m pip install -r requirements.txt
   ```

3. Download and verify all prescribed layers at the exact revision in the
   manifest, then import and validate them:

   ```powershell
   .\.venv\Scripts\python.exe scripts\download_z1.py
   .\.venv\Scripts\python.exe scripts\download_z1.py --verify-only
   .\.venv\Scripts\python.exe scripts\import_z1.py
   .\.venv\Scripts\python.exe scripts\validate_z1.py
   ```

4. From the Z2 project root, point the `PG*` variables at this Z1 database
   (same values as in `.env`) and run the benchmark:

   ```powershell
   $env:PGHOST = "localhost"; $env:PGPORT = "5432"; $env:PGUSER = "postgres"
   $env:PGDATABASE = "dbs2"; $env:PGPASSWORD = "<your local password>"
   p1-z1\.venv\Scripts\python.exe scripts\benchmark.py p1
   ```

Do not run imports or other workloads during the timed comparison. The benchmark
does not force a planner method or clear caches, and prints no credentials.

## Submission contents

Include this source-only folder, `sql/performance-p1.sql`, the benchmark runner,
P1 results, and `performance-report.md` in the Z2 submission archive. Do not
include `.env`, `.venv`, `data/`, a database dump, a Docker image, or caches.

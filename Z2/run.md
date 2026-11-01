# Z2: run instructions

Paths are relative to this solution folder. Connection uses `PGHOST`, `PGPORT`, `PGUSER` and `.pgpass` or `PGPASSWORD`; no password is stored here. If PostgreSQL tools are not in `PATH`, set `PG_BIN` to their directory.

## 1. Restore the dataset

Dataset `dbs2-z2-geo-v2` into a new database `dbs2_z2_v2` (PostgreSQL 18, PostGIS 3.6 with `postgis_raster`, Python 3.10+).

macOS/Linux, the package's own scripts:

```sh
cd <package>/dbs2-z2-geo-v2
python3 verify.py
python3 restore.py --database dbs2_z2_v2
python3 verify.py --database dbs2_z2_v2
```

Windows, the same scripts through `scripts/package.py`:

```powershell
python scripts\package.py verify --bundle <package>\dbs2-z2-geo-v2
python scripts\package.py restore --bundle <package>\dbs2-z2-geo-v2 --database dbs2_z2_v2
python scripts\package.py verify --bundle <package>\dbs2-z2-geo-v2 --database dbs2_z2_v2
```

On Windows the package checks fail although the data is correct: the file list compares `assets\x` with `assets/x`, and `psql` writes `\r\n` line endings, which changes every table hash. `package.py` fixes only these two comparisons (the second only on Windows) and otherwise runs the package code unchanged. On macOS/Linux it behaves like the package scripts.

## 2. Main SQL setup and Q1-Q4 results

After restoring the supplied dataset, this is the main SQL command. It runs the
Q1 import audit and Q2-Q4 queries, creates the read-only Q5 publication views,
and runs their control queries. The source tables themselves come from the
package's `restore.py`; this solution does not create replacement data tables.

```powershell
psql -X -v ON_ERROR_STOP=1 -d dbs2_z2_v2 -f sql\setup.sql
```

The exporters then write the requested CSVs from those same SQL sources:

```powershell
python scripts\export_q1_csv.py dbs2_z2_v2    # results/z2-q1-coverage.csv
python scripts\export_q2_csv.py dbs2_z2_v2    # results/z2-q2-regions.csv, results/q2/
python scripts\export_q3_csv.py dbs2_z2_v2    # results/z2-q3-*.csv, results/q3/ (fails if 25 km check differs)
python scripts\export_q4_csv.py dbs2_z2_v2    # results/z2-q4-*.csv, results/q4/
```

Exporters write UTF-8 CSV with LF line endings; SHA-256 values are listed in
`results/analytical-answers.md`.

## 3. P1 and P2 performance experiments

One runner for both: `scripts/benchmark.py` (needs `psycopg`:
`py -3.13 -m pip install -r requirements-performance.txt`). It reads the
connection from the `PG*` variables. For each variant it runs 1 warm-up + 10
measured queries, first without the index and then with it, saves both
`EXPLAIN (ANALYZE, BUFFERS, SETTINGS)` plans, and checks that the full result
CSV is identical. Output goes to `results/performance/p1|p2/`; the interpretation
is in `performance-report.md`. Do not run imports or other load at the same time.

**P2** (Z2 database, GiST on `z2.regions.geom`; the runner removes the index
again at the end because it was slower):

```powershell
$env:PGHOST = "localhost"; $env:PGPORT = "5432"; $env:PGUSER = "postgres"
$env:PGDATABASE = "dbs2_z2_v2"          # password via $env:PGPASSWORD or pgpass
python scripts\benchmark.py p2
```

**P1** (my Z1 database `dbs2`, B-tree on `(currency, search_value)`; the index
stays). Restore Z1 first as described in [`p1-z1/README.md`](p1-z1/README.md);
in my setup it runs in the Z1 Docker container on port 5433:

```powershell
$env:PGHOST = "localhost"; $env:PGPORT = "5433"; $env:PGUSER = "postgres"
$env:PGDATABASE = "dbs2"
python scripts\benchmark.py p1
```

## 4. Q5: QGIS Server (WMS/WFS) and client

Everything for Q5 is in `service-requests/`. The server is the course image
`dbs2/qgis-server:1.0` (QGIS Server 3.44.15, from the `dbs2-qgis-server-v1`
package, loaded once with `docker load` as described there) started with
`service-requests/compose.yaml`: Compose project `dbs2-z2-qgis`, port
`127.0.0.1:8080` -> container `80`, limits 2 CPU / 2 GB. Stop the C2 server
first (`docker compose stop` in the `dbs2-qgis-server-v1` folder), since both use port 8080.

Mounted directories (host -> container, read-only):

| Host | Container | Content |
| --- | --- | --- |
| `service-requests/project/` | `/projects` | `mapa.qgz`, served at `/ows/` |
| `service-requests/config/pg_service.conf` | `/config/pg_service.conf` | libpq service `[dbs2_c2]` -> `host.docker.internal:5432`, db `dbs2_z2_v2` |
| `service-requests/build_project.py` | `/opt/z2/build_project.py` | project builder (only for rebuilding) |

No raster file is mounted: the profile is read from PostGIS (`z2.dem`) by the
`z2_pub.q4_profile_250m` view. The service name stays `dbs2_c2` because the
image's start script requires it and writes `DB_USER` / `DB_PASSWORD` from
`.env` only into that section. For Z2 it points to `dbs2_z2_v2`.

```powershell
# 1. local login for the container (not submitted)
cd service-requests
copy .env.example .env      # then set DB_USER / DB_PASSWORD

# 2. (re)build the project with the server's own QGIS 3.44 (optional; mapa.qgz is submitted)
docker compose --env-file .env run --rm --no-deps --entrypoint "" -v ./project:/out qgis env PGSERVICEFILE=/config/pg_service.conf QT_QPA_PLATFORM=offscreen python3 /opt/z2/build_project.py /out/mapa.qgz

# 3. start the server
docker compose --env-file .env up -d --no-build --pull never
cd ..

# 4. client: capabilities, 1 warm-up + 10 GetMap and 10 GetFeature, checks, SQL comparison
python service-requests\q5_client.py
```

On Git Bash prefix the `docker compose run` command with `MSYS_NO_PATHCONV=1`.
The client uses only the Python standard library plus `psql` (same `PG*`
variables and `PG_BIN` as above) for the SQL comparison. Use
`127.0.0.1`, not `localhost`: on Windows `localhost` tries IPv6 first and the
port is bound to IPv4 only, which adds about 2 s to every connection.

To open or restyle the project in QGIS Desktop, copy
`service-requests/config/pg_service.desktop.conf.example` to a private file
and start QGIS Desktop with `PGSERVICEFILE` pointing to it (same service name,
host `localhost`). QGIS asks for the login and does not store it in the project.
After saving the project to `service-requests/project/mapa.qgz`, the server
picks it up within about 1 s (periodic project cache check).

Outputs: `results/z2-q5-service-metrics.csv`, `results/q5/z2-q5-service-timings.csv`,
raw responses and headers in `service-requests/responses/`.

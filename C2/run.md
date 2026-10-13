# C2: run instructions

Verified on 12 October 2026. Dataset: `dbs2-c2-geo-v1`, exported 28 September 2026; its manifest is in the original `dbs2-c2-geo-v1/manifest.json`. Verified runtime versions: PostgreSQL 18.3, PostGIS 3.6.2, QGIS Server 3.44.15.

## Database and SQL

For another machine, obtain the instructor's original `dbs2-c2-geo-v1` package and place it at the workspace root. The dataset and dump are deliberately excluded from Git. Restore its `data.dump` into a fresh `dbs2_c2` database, then run `C2/kontroly-a-dotazy.sql` to recreate the index and S0 view. The QGIS project reads this recreated view. A Docker image contains the server software; the current PostgreSQL database contents are stored separately and are not included by pushing that image. No custom image push is required for C2. Keep `vysledky/` with the solution as the recorded verification evidence.

The existing `dbs2_c2` database has already been restored. Earlier checks and results are in `vysledky/step1-kontroly.txt`, `step2-p1-s0-s1-summary.txt`, and `step3-bbox-gist-summary.txt`.

For a fresh database, PostgreSQL must have PostGIS and pg_trgm available. From the workspace root, use your local database login and these commands (PostgreSQL 18 client tools must be in PATH):

```powershell
.\.venv\Scripts\python.exe dbs2-c2-geo-v1\verify.py
createdb --username YOUR_DB_LOGIN --template=template0 --encoding=UTF8 dbs2_c2
pg_restore --username YOUR_DB_LOGIN --exit-on-error --single-transaction --no-owner --no-privileges --dbname dbs2_c2 dbs2-c2-geo-v1\data.dump
psql --username YOUR_DB_LOGIN -X -v ON_ERROR_STOP=1 --dbname dbs2_c2 --command ANALYZE
```

Do not restore again into the current populated database. The original package README also describes restoring through pgAdmin.

Run `kontroly-a-dotazy.sql` in pgAdmin Query Tool connected to `dbs2_c2`. It contains data controls, P1/S0/S1, four test points, the GiST experiment, and view creation. The GiST index already exists in the current database; the saved before-index evidence comes from the original experiment.

The full successful SQL rerun is saved in `vysledky/sql-results.txt`, including all 53 P1/S0 rows, all 42 S1 rows, and the remaining checks. It can be reproduced with:

```powershell
psql --username YOUR_DB_LOGIN -X -v ON_ERROR_STOP=1 --dbname dbs2_c2 --file C2\kontroly-a-dotazy.sql
```

`vysledky/package-verification.txt` records that all seven supplied files match SHA256SUMS, and records the restored-content, foreign-key and geometry audit. Eight table hashes match the manifest directly. For `meta.dataset_sources`, the current C-collation sort places `USAvJE` before `internet_archive`, while the manifest hash uses the opposite order. Its six rows match the supplied `data.dump` exactly, and reproducing the manifest's row order gives its expected hash. The supplied verifier's default-order database check therefore reports a mismatch for this table in this environment; the discrepancy is documented without changing the data. SQL/WFS result hashes use numeric location_id ordering and are unaffected.

## QGIS project and server

Obtain the instructor's supplied `dbs2-qgis-server-v1` folder and place it at the workspace root. It is excluded from Git along with the supplied dataset; the repository contains the student's C2 solution and evidence. Configure the server's local `.env` with your own database credentials before starting it.

The view `c2.locations_in_area` contains the precise S0 selection, including the triangle boundary. It exposes only the required geo attributes and geometry. `mapa.qgz` reads that view using service `dbs2_c2`, key `location_id`, geometry `geom`, and EPSG:4326. The layer short name is `locations_in_area`; WFS publication is enabled and editing operations are disabled. The project was generated with the supplied server's PyQGIS and contains no password or authcfg reference.

Keep the Windows PostgreSQL service running. From the workspace root:

```powershell
Copy-Item C2\mapa.qgz dbs2-qgis-server-v1\projects\mapa.qgz
docker start dbs2-qgis-qgis-1
```

After changing the project, run `docker restart dbs2-qgis-qgis-1`.

To regenerate the view and project using `prepare-publication.py`, run from the workspace root after starting the container:

```powershell
docker cp C2\kontroly-a-dotazy.sql dbs2-qgis-qgis-1:/tmp/kontroly-a-dotazy.sql
docker cp C2\vysledky\s0-post-hash-input-lf.txt dbs2-qgis-qgis-1:/tmp/s0-post-hash-input-lf.txt
docker cp C2\prepare-publication.py dbs2-qgis-qgis-1:/tmp/prepare-publication.py
docker exec -e PGSERVICEFILE=/run/dbs2/pg_service.conf -e QT_QPA_PLATFORM=offscreen dbs2-qgis-qgis-1 /usr/bin/python3 /tmp/prepare-publication.py
docker cp dbs2-qgis-qgis-1:/tmp/mapa.qgz C2\mapa.qgz
Copy-Item C2\mapa.qgz dbs2-qgis-server-v1\projects\mapa.qgz
docker restart dbs2-qgis-qgis-1
```

The generator runs only the publication section of `kontroly-a-dotazy.sql`, checks the actual view identities against the saved S0 SQL result, then creates the layer/style/publication settings and saves the password-free project. It does not rerun the before/after GiST experiment.

The server listens at `http://localhost:8080`; the assignment endpoint is `/ows/`. The root page lists endpoints. The project copy in the server's `projects` folder is required because that folder is mounted into Docker.

Credentials stay in the existing local server `.env` (DB_USER and DB_PASSWORD). `config/pg_service.conf` connects to `host.docker.internal:5432`, database `dbs2_c2`. The entrypoint creates a restricted runtime service file for QGIS. Do not include credentials in the submission. After changing `.env`, run `docker compose up -d --no-build --force-recreate qgis` from the server-package directory.

For QGIS Desktop, use the supplied `config/pg_service.desktop.conf.example` as a libpq service file, with service `dbs2_c2` connecting to `localhost:5432`. Set PGSERVICEFILE to its path before launching QGIS and enter the database password interactively.

## Requests and verification

`requests.http` contains complete WMS 1.3.0 and WFS 1.1.0 requests. The SQL extent is X/Y: `-75,39,-72,42`. WMS 1.3.0 with EPSG:4326 uses latitude/longitude BBOX: `39,-75,42,-72`. WFS requests the entire already-filtered view without a feature limit or extra BBOX filter.

Saved evidence in `vysledky/`:

- `wms-capabilities.xml`, `wfs-capabilities.xml`: service descriptions.
- `map.png`: successful WMS GetMap response.
- `features.geojson`: complete WFS GetFeature response.
- `identity-check.json`, `wfs-hash-input-lf.txt`: 53 objects, no duplicate IDs, and the same IDs/hash as SQL.
- `wms-times-and-headers.json`: two identical WMS request timings and response headers. Interpretations are in `odpovede.md`.

To regenerate all part 4 responses and identity/timing evidence using `verify-publication.py`, run from the workspace root:

```powershell
.\.venv\Scripts\python.exe C2\verify-publication.py
```

This script reads the URLs from `requests.http`, downloads and validates the XML/PNG/GeoJSON responses, uses the supplied package's `check_server.py` ID-hash function, rejects duplicate or mismatching IDs, and saves the canonical WFS IDs and comparison JSON. It then measures two identical WMS requests with Python urllib and saves their actual timings/headers. The output is limited to the listed part 4 evidence files. Regeneration updates those files; timings and response dates will vary. These are observations after an earlier map request, not cold-start measurements.

Stop the server with `docker stop dbs2-qgis-qgis-1`. Submit the `C2` folder according to the instructor's Teams instructions; review the explanations and AI audit first.

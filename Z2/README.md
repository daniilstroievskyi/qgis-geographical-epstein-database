# Z2: PostGIS and performance analysis

Dataset: `dbs2-z2-geo-v2` restored into database `dbs2_z2_v2` (PostgreSQL 18,
PostGIS 3.6 with `postgis_raster`). Tools: Python 3.13 (`psycopg` 3.3.6 for the
P1/P2 benchmark runner), Docker Desktop, QGIS Server 3.44.15
(`dbs2/qgis-server:1.0`). `assignment-parameters.json` is the unchanged package copy.

| Part | SQL | Script | Results |
| --- | --- | --- | --- |
| Q1 data quality | `sql/audit.sql`, `sql/q1/` | `scripts/export_q1_csv.py` | `results/z2-q1-coverage.csv` |
| Q2 regions | `sql/q2/` | `scripts/export_q2_csv.py` | `results/z2-q2-regions.csv`, `results/q2/` |
| Q3 radius/nearest | `sql/q3/` | `scripts/export_q3_csv.py` | `results/z2-q3-*.csv`, `results/q3/` |
| Q4 elevation profile | `sql/q4/` | `scripts/export_q4_csv.py` | `results/z2-q4-*.csv`, `results/q4/` |
| P1 (Z1 B-tree) | `sql/performance-p1.sql` | `scripts/benchmark.py p1`, `p1-z1/` | `results/performance/p1/` |
| P2 (Q2 GiST) | `sql/performance-p2.sql` | `scripts/benchmark.py p2` | `results/performance/p2/` |
| Q5 WMS/WFS | `sql/q5-publication.sql` | `service-requests/` | `results/z2-q5-service-metrics.csv`, `results/q5/` |

`sql/workloads.sql` runs all Q2-Q4 queries in one psql call. The only database
objects the solution creates are the read-only views in schema `z2_pub` (Q5).
Answers with units, checks and SHA-256 values are in
[results/analytical-answers.md](results/analytical-answers.md); the performance
analysis is in [performance-report.md](performance-report.md); step-by-step
restore and run instructions without passwords are in [run.md](run.md).

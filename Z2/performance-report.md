# Performance report (P1, P2)

**Method (both):** [`scripts/benchmark.py`](scripts/benchmark.py) `p1|p2`. Per variant:
1 warm-up (not counted) + 10 measured runs, same client (Python 3.13, psycopg 3.3.6),
timed from sending the query to fetching the last row. p95 = nearest rank (the maximum
of 10). Order: index absent, then present. No cache clearing, no forced plan, no other
load. The only change is one index; all other indexes and all primary, foreign and unique
keys stay as they were (recorded and checked by the runner). The full result CSV must be identical (SHA-256).
Plans (`EXPLAIN (ANALYZE, BUFFERS, SETTINGS)`), all times, results and the environment
(versions, settings, CPU, RAM, baseline indexes and keys) are in `results/performance/p1|p2/`.
Client: Windows 11, Intel64 Family 6 Model 183, 24 logical CPUs, 16.9 GB RAM.

## P1 - Z1: USD / FedEx aggregate (B-tree)

- **Input:** my Z1 solution, version `df158e9` ("Complete full Z1", branch `main`), database `dbs2`,
  `z1.financial_transactions`, 49,770 rows (source
  `kabasshouse/epstein-data@133ef9f0a539fafc270cde8fa8638dc38d89968d`). Z1 Docker container,
  PostgreSQL 18.3, no CPU/RAM limit. Restore: [`p1-z1/README.md`](p1-z1/README.md).
- **Query:** [`sql/performance-p1.sql`](sql/performance-p1.sql) = my Z1 `Q4_FILTER`
  (currency `USD`, merchant `fedex`), 1 result row.
- **Change:** `CREATE INDEX financial_currency_merchant_btree ON z1.financial_transactions (currency, search_value)`;
  1.9 MB, built in 0.14 s (not timed). The index is kept. Baseline: only the primary key and
  the unique key `(input_file_id, source_row)` exist on the table.
- **Hypothesis:** only 13% of the rows match, so the index should avoid reading the whole table.
- **Same result:** SHA-256 `37d8a5bf2df411a173fb8cc2f7421b53ccb7f58fa7c1b0ce6bc869d89165d4a3`.

| Variant | p50 (s) | p95 (s) | Min (s) | Max (s) |
|---|---:|---:|---:|---:|
| Index absent | 0.019427 | 0.020053 | 0.018281 | 0.020053 |
| Index present | 0.004116 | 0.004566 | 0.003904 | 0.004566 |

**Before:** `Seq Scan` reads all 2,951 pages; the filter keeps 6,520 rows and removes 43,250.
`GroupAggregate` builds 1 row. 19.3 ms.

**After:** `Bitmap Index Scan` finds the 6,520 rows (8 index pages), and `Bitmap Heap Scan`
reads only the 361 pages that contain them (`exact=361`, no `lossy`); 369 pages in total. `Recheck Cond`
is part of every bitmap heap scan; it removed no rows. 3.7 ms.

**Estimates:** 6,500 estimated vs 6,520 actual rows, `loops=1` everywhere, so the plan
choice was correct. All pages were `shared hit` (already in PostgreSQL's cache, not a disk
read); no temp buffers. `cost` is a planner unit, not ms.

**Result:** 4.7x faster (p50). Trade-off: 1.9 MB of space, and inserts/updates must also update
the index. It would not help a query that reads most of the table.

## P2 - Q2 S1 counts by region (GiST)

- **Input:** `dbs2_z2_v2` (`dbs2-z2-geo-v2`): 476 S1 points, 258 regions, 8,849 links.
  Local PostgreSQL 18.3 + PostGIS 3.6.2, no container.
- **Query:** [`sql/performance-p2.sql`](sql/performance-p2.sql) = the S1 part of Q2:
  `ST_Covers(region.geom, location.geom)` on EPSG:4326 `geometry`, distinct objects per region,
  258 rows by `region_id`.
- **Change:** `CREATE INDEX regions_geom_gist ON z2.regions USING gist (geom)`; 8 KB,
  0.01 s. It was slower, so the runner removes it again. Baseline: no spatial index on any
  of the three tables (only primary/unique keys and B-tree indexes on `entity_locations`).
- **Hypothesis:** GiST finds regions by bounding box, so fewer exact `ST_Covers` checks than 476 × 258.
- **Same result:** SHA-256 `fcf9ee9861f1ede2b8b81e3edef11fcbe54d209563530c693ecc0cee4040b369`.

| Variant | p50 (s) | p95 (s) | Min (s) | Max (s) |
|---|---:|---:|---:|---:|
| GiST absent | 0.196365 | 0.209575 | 0.188793 | 0.209575 |
| GiST present | 3.408449 | 3.717969 | 3.333427 | 3.717969 |

**Before:** nested loop with regions as the outer side. The 476 points are kept in memory
(`Materialize`), and each region is tested against all of them by `Join Filter: st_covers(...)`:
122,389 of 122,808 pairs removed, 419 kept. Each region polygon is read once (1,277 buffer hits). 199 ms.

**After:** the loop flips. For each of the 476 points the planner probes the index
(`loops=476`): `Index Cond: (geom ~ l.geom)` is the bounding-box step, and `Filter: st_covers`
is the exact check (about 1 candidate removed per probe). Row counts are per loop:
0.88 × 476 ≈ 419. This node takes 27,377 buffer hits and about 3.4 s (7.1 ms × 476) of the 3.45 s.

**Why slower:** the region polygons are large (34 KB on average, mostly in TOAST); every
probe reads and decompresses its polygon again, while the plan without the index reads each once.

**Why chosen:** the planner estimated **2** S1 points instead of **476** (default guess for the
`left(...)` and `confidence` filter), so 2 index probes looked cheap. No temp buffers.

**Result:** 17.4x slower (p50), so the index is not kept. Keeping it would also cost space and
work on every insert/update of a region geometry. For another query, e.g. one point against
many regions or a much larger region table, I would test GiST again; the exact `ST_Covers`
check is always still needed.

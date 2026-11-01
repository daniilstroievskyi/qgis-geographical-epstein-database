# Z2: AI report

**Claim** (from the AI assistant Claude, while planning P2): "`ST_Covers` automatically
uses a GiST index: the index finds candidate regions by bounding box, then `ST_Covers`
checks the exact geometry. So a GiST index on `z2.regions.geom` will make Q2 faster."

**Expected:** an index scan with a bounding-box condition plus an exact `st_covers`
filter, and a faster query.

**Documentation:** PostGIS manual, [`ST_Covers`](https://postgis.net/docs/ST_Covers.html):
"This function automatically includes a bounding box comparison that makes use of
any spatial indexes" available; `_ST_Covers` avoids the index. It does not say the
index is always faster.

**Test:** P2 ([`sql/performance-p2.sql`](sql/performance-p2.sql),
`python scripts/benchmark.py p2`): the same Q2 S1 query without and with
`CREATE INDEX regions_geom_gist ON z2.regions USING gist (geom)`, 1 warm-up + 10 runs
each, `EXPLAIN (ANALYZE, BUFFERS, SETTINGS)`. Identical result in both variants
(SHA-256 `fcf9ee9861f1ede2b8b81e3edef11fcbe54d209563530c693ecc0cee4040b369`).

**Result:**
- Index use **confirmed**: [`plan-after.txt`](results/performance/p2/plan-after.txt) shows
  `Index Cond: (geom ~ l.geom)` (bounding box) followed by `Filter: st_covers(geom, l.geom)` (exact check).
- Faster: **wrong**. p50 went from 0.196 s to 3.408 s (17.4x slower). The planner
  expected 2 points instead of 476, so it probed the index 476 times, re-reading a large
  polygon each time ([`performance-report.md`](performance-report.md)).

**Conclusion / correction:** the claim is half right. A GiST index lets `ST_Covers`
filter candidates by bounding box, but whether that is faster must be measured: it
depends on table sizes, geometry size and the row estimate. Here the index was not kept.

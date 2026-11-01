"""P1/P2 benchmark: the same query without and with one index.

Usage (connection from PG* environment variables, no password in files):
    python scripts/benchmark.py p1     # Z1 database dbs2:      B-tree on z1.financial_transactions
    python scripts/benchmark.py p2     # Z2 database dbs2_z2_v2: GiST on z2.regions.geom

Steps for each experiment:
  1. remove the index (baseline state)
  2. 1 warm-up + 10 measured runs, then EXPLAIN (ANALYZE, BUFFERS, SETTINGS)
  3. create the index (build time is not part of the query times)
  4. 1 warm-up + 10 measured runs, then EXPLAIN (ANALYZE, BUFFERS, SETTINGS)
  5. check that both full result CSVs are identical (SHA-256)
  6. P1 keeps the index (it helped), P2 removes it again (it was slower)
Timer: perf_counter from sending the query until the last row is fetched.
Caches are not cleared and no plan is forced. Run with no other load.
Output: results/performance/<p1|p2>/
"""
import csv
import hashlib
import io
import json
import os
import platform
import statistics
import sys
import time
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parent.parent
EXPERIMENTS = {
    "p1": {
        "database": "dbs2",
        "query": ROOT / "sql" / "performance-p1.sql",
        "create": "CREATE INDEX financial_currency_merchant_btree "
                  "ON z1.financial_transactions USING btree (currency, search_value)",
        "drop": "DROP INDEX IF EXISTS z1.financial_currency_merchant_btree",
        "index": "z1.financial_currency_merchant_btree",
        "tables": ["z1.financial_transactions"],
        "keep_index": True,
    },
    "p2": {
        "database": "dbs2_z2_v2",
        "query": ROOT / "sql" / "performance-p2.sql",
        "create": "CREATE INDEX regions_geom_gist ON z2.regions USING gist (geom)",
        "drop": "DROP INDEX IF EXISTS z2.regions_geom_gist",
        "index": "z2.regions_geom_gist",
        "tables": ["geo.locations", "geo.entity_locations", "z2.regions"],
        "keep_index": False,
    },
}
RUNS = 10


def read_query(path):
    """SQL file without comment lines and without the final semicolon."""
    lines = [line for line in path.read_text(encoding="utf-8").splitlines()
             if not line.lstrip().startswith("--")]
    return "\n".join(lines).strip().rstrip(";")


def result_csv(cursor, rows):
    """Full result as CSV: UTF-8, header, comma, LF, empty field for NULL."""
    buffer = io.StringIO(newline="")
    writer = csv.writer(buffer, lineterminator="\n")
    writer.writerow([column.name for column in cursor.description])
    writer.writerows([["" if value is None else value for value in row] for row in rows])
    return buffer.getvalue().encode("utf-8")


def measure(db, sql, variant):
    """1 warm-up (run 0, not counted) + 10 measured runs; every result must be identical."""
    times, first_csv = [], None
    for run in range(RUNS + 1):
        with db.cursor() as cursor:
            start = time.perf_counter()
            cursor.execute(sql, prepare=False)
            rows = cursor.fetchall()
            seconds = time.perf_counter() - start
            data = result_csv(cursor, rows)
        first_csv = first_csv or data
        assert data == first_csv, f"{variant}: result changed in run {run}"
        times.append(seconds)
        print(f"  {variant} run {run:2d}{' (warm-up)' if run == 0 else ''}: {seconds:.6f} s")
    return times, first_csv


def explain(db, sql):
    rows = db.execute("EXPLAIN (ANALYZE, BUFFERS, SETTINGS) " + sql).fetchall()
    return "\n".join(row[0] for row in rows) + "\n"


def indexes_and_keys(db, tables):
    """Baseline state of the queried tables: all indexes and all PK/FK/unique keys."""
    indexes = db.execute(
        "SELECT schemaname || '.' || tablename, indexname FROM pg_indexes "
        "WHERE schemaname || '.' || tablename = ANY(%s) ORDER BY 1, 2", (tables,)).fetchall()
    keys = db.execute(
        "SELECT conrelid::regclass::text, conname, contype FROM pg_constraint "
        "WHERE conrelid::regclass::text = ANY(%s) AND contype IN ('p', 'f', 'u') ORDER BY 1, 2",
        (tables,)).fetchall()
    return [f"{t}: {i}" for t, i in indexes], [f"{t}: {c} ({k})" for t, c, k in keys]


def ram_bytes():
    """Physical RAM of this computer (Windows API; os.sysconf elsewhere)."""
    if os.name == "nt":
        import ctypes

        class Status(ctypes.Structure):
            _fields_ = [("length", ctypes.c_ulong), ("load", ctypes.c_ulong)] + \
                       [(name, ctypes.c_ulonglong) for name in
                        ("total", "free", "page", "page_free", "virtual", "virtual_free", "extra")]
        status = Status(length=ctypes.sizeof(Status))
        ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
        return status.total
    return os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE")


def write_csv(path, header, rows):
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def main():
    name = sys.argv[1] if len(sys.argv) > 1 else ""
    if name not in EXPERIMENTS:
        raise SystemExit("usage: python scripts/benchmark.py p1|p2")
    config = EXPERIMENTS[name]
    sql = read_query(config["query"])
    out = ROOT / "results" / "performance" / name
    out.mkdir(parents=True, exist_ok=True)

    with psycopg.connect("", autocommit=True, application_name=f"z2-{name}-benchmark") as db:
        database = db.execute("SELECT current_database()").fetchone()[0]
        assert database == config["database"], f"connected to {database}, expected {config['database']}"

        # Baseline: index absent. Record the other indexes and the keys.
        db.execute(config["drop"])
        baseline_indexes, keys_before = indexes_and_keys(db, config["tables"])
        before_times, before_csv = measure(db, sql, "index_absent")
        (out / "plan-before.txt").write_text(explain(db, sql), encoding="utf-8")

        # The only change: create the index.
        start = time.perf_counter()
        db.execute(config["create"])
        build_seconds = time.perf_counter() - start
        index_bytes = db.execute("SELECT pg_relation_size(%s::regclass)", (config["index"],)).fetchone()[0]
        after_times, after_csv = measure(db, sql, "index_present")
        (out / "plan-after.txt").write_text(explain(db, sql), encoding="utf-8")

        if not config["keep_index"]:
            db.execute(config["drop"])
        assert indexes_and_keys(db, config["tables"])[1] == keys_before, "PK/FK/unique keys changed"

        settings = dict(db.execute(
            "SELECT name, setting || COALESCE(' ' || unit, '') FROM pg_settings WHERE name IN "
            "('shared_buffers', 'work_mem', 'effective_cache_size', 'random_page_cost', "
            "'max_parallel_workers_per_gather', 'jit') ORDER BY name").fetchall())
        server_version = db.execute("SELECT version()").fetchone()[0]

    # Same result in both variants (complete CSV, including order and NULLs).
    assert before_csv == after_csv, "the result differs between the variants"
    sha256 = hashlib.sha256(before_csv).hexdigest()
    (out / "result-index-absent.csv").write_bytes(before_csv)
    (out / "result-index-present.csv").write_bytes(after_csv)

    timing_rows, summary_rows = [], []
    for variant, times in (("index_absent", before_times), ("index_present", after_times)):
        timing_rows += [[variant, run, run > 0, f"{seconds:.6f}"] for run, seconds in enumerate(times)]
        measured = sorted(times[1:])
        p95 = measured[-(-95 * len(measured) // 100) - 1]      # nearest rank: ceil(0.95 * n)
        summary_rows.append([variant, len(measured), f"{statistics.median(measured):.6f}",
                             f"{p95:.6f}", f"{measured[0]:.6f}", f"{measured[-1]:.6f}", sha256])
    write_csv(out / "timings.csv", ["variant", "run", "counted", "seconds"], timing_rows)
    write_csv(out / "summary.csv", ["variant", "measured_runs", "p50_s", "p95_nearest_rank_s",
                                    "min_s", "max_s", "result_csv_sha256"], summary_rows)
    (out / "environment.json").write_text(json.dumps({
        "experiment": name, "database": database, "query_file": config["query"].name,
        "order": ["index_absent", "index_present"], "warmups": 1, "measured_runs": RUNS,
        "baseline_indexes": baseline_indexes, "keys_unchanged": keys_before,
        "index_ddl": config["create"], "index_bytes": index_bytes,
        "index_build_seconds_not_in_timings": round(build_seconds, 6),
        "index_left_in_database": config["keep_index"],
        "server": server_version, "settings": settings,
        "client": {"os": platform.platform(), "cpu": platform.processor(),
                   "logical_cpus": os.cpu_count(), "ram_bytes": ram_bytes(),
                   "python": platform.python_version(), "psycopg": psycopg.__version__},
    }, indent=2) + "\n", encoding="utf-8")

    for row in summary_rows:
        print(f"{row[0]}: p50 {row[2]} s, p95 {row[3]} s")
    print(f"identical result in both variants, SHA-256 {sha256}")
    print(f"saved to {out.relative_to(ROOT)}")


if __name__ == "__main__":
    main()

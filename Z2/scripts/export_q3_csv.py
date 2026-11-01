"""Export Q3 radius, nearest-object, and comparison CSVs from PostgreSQL.

Usage: python scripts/export_q3_csv.py [database]
Connection uses PGHOST/PGPORT/PGUSER/PGPASSWORD. Set PG_BIN if psql is not on PATH.
"""
import csv
import hashlib
import io
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATABASE = sys.argv[1] if len(sys.argv) > 1 else "dbs2_z2_v2"
DATASET_VERSION = "dbs2-z2-geo-v2"
PSQL = os.path.join(os.environ.get("PG_BIN", ""), "psql")
EXPORTS = {
    "q3-radius-summary.sql": ("z2-q3-radius-summary.csv",),
    "q3-nearest.sql": ("z2-q3-nearest.csv",),
    "q3-dropped.sql": ("z2-q3-dropped.csv",),
    "q3-radius-validation.sql": ("q3/z2-q3-radius-validation-detail.csv",),
}
ENV = {**os.environ, "PGCLIENTENCODING": "UTF8"}


def run_query(filename):
    source = (ROOT / "sql" / "q3" / filename).read_text(encoding="utf-8")
    # Strip SQL comments before sending the query as a Windows command argument.
    query = "\n".join(
        line for line in source.splitlines()
        if not line.lstrip().startswith("--")
    ).strip().rstrip(";")
    copy_sql = f"COPY ({query}) TO STDOUT WITH (FORMAT csv, HEADER true)"
    return subprocess.run(
        [PSQL, "-X", "-q", "-d", DATABASE, "-c", copy_sql],
        stdout=subprocess.PIPE,
        check=True,
        env=ENV,
    ).stdout.replace(b"\r\n", b"\n")


def write_outputs(data, paths):
    for relative in paths:
        output = ROOT / "results" / relative
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(data)
        print(f"wrote {output} ({len(data.splitlines())} lines)")


for sql_name, output_paths in EXPORTS.items():
    write_outputs(run_query(sql_name), output_paths)

# Compare the complete optimized and exhaustive 25 km membership CSVs.
detail_path = ROOT / "results" / "q3" / "z2-q3-radius-validation-detail.csv"
detail = list(csv.DictReader(io.StringIO(detail_path.read_text(encoding="utf-8"))))
method_columns = [
    "variant", "source_object_type", "source_object_id", "location_id", "distance_m"
]
method_results = {}
for method in ("optimized", "reference"):
    rows = [[record[column] for column in method_columns]
            for record in detail if record["method"] == method]
    buffer = io.StringIO(newline="")
    writer = csv.writer(buffer, lineterminator="\n")
    writer.writerow(method_columns)
    writer.writerows(rows)
    method_results[method] = (rows, hashlib.sha256(buffer.getvalue().encode("utf-8")).hexdigest())

optimized_rows, optimized_sha = method_results["optimized"]
reference_rows, reference_sha = method_results["reference"]
matches = optimized_rows == reference_rows
validation_columns = [
    "dataset_version", "radius_km", "optimized_objects", "reference_objects",
    "optimized_result_sha256", "reference_result_sha256", "full_results_match",
]
validation_buffer = io.StringIO(newline="")
writer = csv.writer(validation_buffer, lineterminator="\n")
writer.writerow(validation_columns)
writer.writerow([
    DATASET_VERSION, 25, len(optimized_rows), len(reference_rows),
    optimized_sha, reference_sha, str(matches).lower(),
])
write_outputs(validation_buffer.getvalue().encode("utf-8"), ("q3/z2-q3-radius-validation.csv",))
print(f"25 km full-result check: optimized={len(optimized_rows)}, reference={len(reference_rows)}, match={matches}")
print(f"optimized result SHA-256: {optimized_sha}")
print(f"reference result SHA-256: {reference_sha}")
if not matches:
    raise SystemExit("Q3 optimized and reference radius results differ")

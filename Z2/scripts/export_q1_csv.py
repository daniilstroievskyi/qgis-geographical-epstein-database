"""Run sql/q1/q1-coverage.sql and write the required CSV plus its Q1 copy.

Uses `psql ... COPY (...) TO STDOUT` and captures raw bytes instead of text,
because on Windows psql's stdout is opened in text mode and turns every \n
into \r\n, which would corrupt the CSV. Capturing bytes and stripping any \r
back out avoids that regardless of platform.

Usage: python scripts/export_q1_csv.py [database]
Connection uses PGHOST/PGPORT/PGUSER/PGPASSWORD like the rest of the project.
If psql is not on PATH, set PG_BIN to its directory.
"""
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
query = (ROOT / "sql" / "q1" / "q1-coverage.sql").read_text(encoding="utf-8").strip().rstrip(";")
database = sys.argv[1] if len(sys.argv) > 1 else "dbs2_z2_v2"

psql = os.path.join(os.environ.get("PG_BIN", ""), "psql")
copy_sql = f"COPY ({query}) TO STDOUT WITH (FORMAT csv, HEADER true)"

result = subprocess.run(
    [psql, "-X", "-q", "-d", database, "-c", copy_sql],
    stdout=subprocess.PIPE,
    check=True,
)
data = result.stdout.replace(b"\r\n", b"\n")

out_path = ROOT / "results" / "z2-q1-coverage.csv"
out_path.parent.mkdir(parents=True, exist_ok=True)
out_path.write_bytes(data)
print(f"wrote {out_path} ({len(data.splitlines())} lines)")

"""Run the Q2 SQL scripts and export their results as UTF-8 CSV files.

Usage: python scripts/export_q2_csv.py [database]
Connection uses PGHOST/PGPORT/PGUSER/PGPASSWORD like the other Z2 scripts.
Set PG_BIN to the PostgreSQL client directory if psql is not on PATH.
"""
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPORTS = {
    "q2-regions.sql": ("z2-q2-regions.csv",),
    "q2-spatial-checks.sql": ("q2/z2-q2-spatial-checks.csv",),
    "q2-crs-demo.sql": ("q2/z2-q2-crs-demo.csv",),
}
database = sys.argv[1] if len(sys.argv) > 1 else "dbs2_z2_v2"
psql = os.path.join(os.environ.get("PG_BIN", ""), "psql")

for sql_name, output_paths in EXPORTS.items():
    source = (ROOT / "sql" / "q2" / sql_name).read_text(encoding="utf-8")
    # PowerShell may encode non-ASCII SQL comments using the active Windows
    # code page when passing -c arguments to psql. Comments are not part of the
    # query, so remove full-line comments before invoking the client.
    query = "\n".join(
        line for line in source.splitlines()
        if not line.lstrip().startswith("--")
    ).strip().rstrip(";")
    copy_sql = f"COPY ({query}) TO STDOUT WITH (FORMAT csv, HEADER true)"
    result = subprocess.run(
        [psql, "-X", "-q", "-d", database, "-c", copy_sql],
        stdout=subprocess.PIPE,
        check=True,
    )
    data = result.stdout.replace(b"\r\n", b"\n")
    for relative_path in output_paths:
        out_path = ROOT / "results" / relative_path
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_bytes(data)
        print(f"wrote {out_path} ({len(data.splitlines())} lines)")

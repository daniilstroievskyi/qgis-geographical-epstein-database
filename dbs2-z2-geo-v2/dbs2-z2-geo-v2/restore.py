#!/usr/bin/env python3
"""Restore Z2 only into a new database; never overwrite Z1, C2 or an existing DB."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

import base_verify as base
from verify import verify_database


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", default="dbs2_z2_v2")
    parser.add_argument("--bundle", type=Path, default=Path(__file__).resolve().parent)
    args = parser.parse_args()
    if not re.fullmatch(r"dbs2_z2(?:_[a-z0-9]+)*", args.database):
        raise ValueError("Use dbs2_z2 or dbs2_z2_<suffix>, never your Z1 database")
    root = args.bundle.resolve()
    base.verify_files(root)
    manifest = json.loads((root / "manifest.json").read_text(encoding="utf-8"))
    exists = base.run_sql("postgres", "SELECT count(*) FROM pg_database WHERE datname='"
                          + args.database + "';").strip()
    if exists != b"0":
        raise RuntimeError("Target already exists. Nothing changed; choose a new suffix.")
    subprocess.run([base.pg_tool("createdb"), "--template=template0", "--encoding=UTF8",
                    args.database], check=True)
    try:
        subprocess.run([base.pg_tool("pg_restore"), "--exit-on-error", "--single-transaction",
                        "--no-owner", "--no-privileges", "--dbname", args.database,
                        str(root / "data.dump")], check=True)
        base.run_sql(args.database, "ANALYZE;", readonly=False)
        verify_database(root, args.database, manifest)
    except Exception:
        print("Restore failed. Only the newly created database may contain partial data; "
              "it is retained for diagnosis. No existing DB was changed.", file=sys.stderr)
        raise
    print(f"OK: {args.database} restored and verified; no online downloads required")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        sys.exit(1)

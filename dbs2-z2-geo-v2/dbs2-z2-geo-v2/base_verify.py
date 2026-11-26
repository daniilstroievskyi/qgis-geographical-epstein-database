#!/usr/bin/env python3
"""Verify a C2 freeze using Python's standard library and PostgreSQL CLI tools."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys


SETTINGS = """
SET timezone = 'UTC';
SET datestyle = 'ISO, YMD';
SET intervalstyle = 'postgres';
SET extra_float_digits = 3;
SET bytea_output = 'hex';
SET client_encoding = 'UTF8';
"""


def pg_tool(name):
    directory = os.environ.get("PG_BIN")
    return str(Path(directory) / name) if directory else name


def quote_ident(value):
    return '"' + value.replace('"', '""') + '"'


def qualified(value):
    return ".".join(quote_ident(part) for part in value.split("."))


def run_sql(database, query, *, readonly=True, snapshot=None, output=None):
    prefix = "BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;" if readonly else "BEGIN;"
    if snapshot:
        prefix += "SET TRANSACTION SNAPSHOT '" + snapshot.replace("'", "''") + "';"
    result = subprocess.run(
        [pg_tool("psql"), "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-d", database],
        input=(prefix + SETTINGS + query + "\nCOMMIT;\n").encode(),
        stdout=output if output is not None else subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if result.returncode:
        raise RuntimeError(result.stderr.decode(errors="replace"))
    return result.stdout


def sql_json(database, query, **kwargs):
    return json.loads(run_sql(database, query, **kwargs))


def sha256_file(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def table_copy_sql(name, columns, primary_key):
    names = ", ".join(quote_ident(column) for column in columns)
    return (
        f"COPY (SELECT {names} FROM {qualified(name)} "
        f"ORDER BY {quote_ident(primary_key)}) "
        "TO STDOUT WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');"
    )


def verify_files(root):
    entries = (root / "SHA256SUMS").read_text(encoding="utf-8").splitlines()
    if not entries:
        raise RuntimeError("SHA256SUMS is empty")
    seen = set()
    for entry in entries:
        expected, relative = entry.split("  ", 1)
        path = (root / relative).resolve()
        if not path.is_relative_to(root.resolve()) or relative in seen:
            raise RuntimeError(f"Invalid checksum path: {relative}")
        seen.add(relative)
        if sha256_file(path) != expected:
            raise RuntimeError(f"File checksum mismatch: {relative}")
    actual = {
        str(path.relative_to(root)) for path in root.rglob("*")
        if path.is_file() and path.name != "SHA256SUMS"
        and "__pycache__" not in path.parts
    }
    if actual != seen:
        raise RuntimeError(f"Unexpected or unchecked files: {actual ^ seen}")
    return len(entries)


def database_report(database, manifest):
    report = {"tables": {}}
    for name, spec in manifest["tables"].items():
        actual_count = int(run_sql(database, f"SELECT count(*) FROM {qualified(name)};"))
        data = run_sql(database, table_copy_sql(name, spec["columns"], spec["primary_key"]))
        actual_hash = hashlib.sha256(data).hexdigest()
        if actual_count != spec["rows"] or actual_hash != spec["ordered_csv_sha256"]:
            raise RuntimeError(f"Data mismatch: {name} ({actual_count} rows)")
        report["tables"][name] = {"rows": actual_count, "sha256": actual_hash}

    fks = sql_json(database, """
        SELECT coalesce(json_agg(row_to_json(t) ORDER BY child, name), '[]'::json)
        FROM (
          SELECT conrelid::regclass::text AS child, conname AS name,
                 confrelid::regclass::text AS parent, convalidated AS validated,
                 pg_get_constraintdef(c.oid) AS definition
          FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace
          WHERE c.contype='f' AND n.nspname IN ('geo','meta','graph','records')
        ) t;
    """)
    if fks != manifest["foreign_keys"] or not all(fk["validated"] for fk in fks):
        raise RuntimeError("Foreign key definitions or validation state differ from freeze")
    report["foreign_keys"] = len(fks)
    report["geometry"] = sql_json(database, """
        SELECT json_build_object(
          'rows', count(*), 'with_geom', count(geom),
          'unknown_confidence', count(*) FILTER (WHERE confidence IS NULL),
          'invalid', count(*) FILTER (WHERE geom IS NOT NULL AND (
             ST_SRID(geom) <> 4326 OR GeometryType(geom) <> 'POINT'
             OR ST_IsEmpty(geom) OR NOT ST_IsValid(geom)
             OR ST_X(geom) NOT BETWEEN -180 AND 180
             OR ST_Y(geom) NOT BETWEEN -90 AND 90)))
        FROM geo.locations;
    """)
    if report["geometry"] != manifest["geometry"] or report["geometry"]["invalid"]:
        raise RuntimeError("Geometry checks differ from freeze")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument("--database", help="Optional restored database; never modified")
    args = parser.parse_args()
    count = verify_files(args.bundle)
    print(f"OK: {count} package files match SHA256SUMS")
    manifest = json.loads((args.bundle / "manifest.json").read_text(encoding="utf-8"))
    if args.database:
        report = database_report(args.database, manifest)
        print(json.dumps(report, indent=2, ensure_ascii=False))
        print("OK: all table data, foreign keys and geometry checks match the freeze")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        sys.exit(1)

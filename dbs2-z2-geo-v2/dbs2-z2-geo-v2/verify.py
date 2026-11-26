#!/usr/bin/env python3
"""Verify the offline Z2 freeze without changing the database."""

import argparse
import copy
import json
from pathlib import Path
import sys
import tempfile

import base_verify as base


def table_digest(database, spec, name, *, snapshot=None):
    keys = spec["primary_key"]
    if isinstance(keys, str):
        keys = [keys]
    columns = ", ".join(base.quote_ident(column) for column in spec["columns"])
    ordering = ", ".join(base.quote_ident(key) for key in keys)
    query = (f"COPY (SELECT {columns} FROM {base.qualified(name)} ORDER BY {ordering}) "
             "TO STDOUT WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');")
    with tempfile.TemporaryFile() as stream:
        base.run_sql(database, query, snapshot=snapshot, output=stream)
        stream.seek(0)
        import hashlib
        digest = hashlib.sha256()
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def extra_report(database):
    return base.sql_json(database, """
      SELECT json_build_object(
        'regions', (SELECT count(*) FROM z2.regions),
        'repaired_regions', (SELECT count(*) FROM z2.regions
                            WHERE repair_method <> 'none'),
        'invalid_regions', (SELECT count(*) FROM z2.regions WHERE
          NOT ST_IsValid(geom) OR ST_IsEmpty(geom) OR ST_SRID(geom)<>4326
          OR GeometryType(geom)<>'MULTIPOLYGON'),
        'routes', (SELECT count(*) FROM z2.routes),
        'invalid_routes', (SELECT count(*) FROM z2.routes WHERE
          NOT ST_IsValid(geom) OR ST_IsEmpty(geom) OR ST_SRID(geom)<>4326
          OR GeometryType(geom)<>'LINESTRING'),
        'raster_tiles', (SELECT count(*) FROM z2.dem),
        'invalid_tiles', (SELECT count(*) FROM z2.dem WHERE
          ST_SRID(rast)<>4326 OR ST_Width(rast)<>300 OR ST_Height(rast)<>300
          OR ST_NumBands(rast)<>1 OR ST_BandPixelType(rast,1)<>'32BF'
          OR ST_BandNoDataValue(rast,1) IS DISTINCT FROM -9999::float8),
        'pixels', (SELECT sum(ST_Width(rast)::bigint*ST_Height(rast)) FROM z2.dem),
        'unaligned_tiles', (SELECT count(*) FROM z2.dem d WHERE
          NOT ST_SameAlignment(d.rast,(SELECT rast FROM z2.dem ORDER BY rid LIMIT 1))),
        'unvalidated_z2_fks', (SELECT count(*) FROM pg_constraint c
          JOIN pg_namespace n ON n.oid=c.connamespace
          WHERE n.nspname='z2' AND c.contype='f' AND NOT c.convalidated));
    """)


def people_report(database):
    return base.sql_json(database, """
      SELECT json_build_object(
        'persons', (SELECT count(*) FROM graph.persons),
        'participants', (SELECT count(*) FROM graph.event_participants),
        'mapped_links', (SELECT count(*) FROM graph.event_participant_person_map),
        'mapped_persons', (SELECT count(DISTINCT person_id) FROM graph.event_participant_person_map),
        'candidate_links', (SELECT count(*) FROM graph.event_participant_resolution_candidates),
        'candidate_persons', (SELECT count(DISTINCT person_id) FROM graph.event_participant_resolution_candidates),
        'unmapped_participants', (SELECT count(*) FROM graph.event_participants p WHERE NOT EXISTS
          (SELECT 1 FROM graph.event_participant_person_map m WHERE m.event_participant_id=p.event_participant_id)),
        'orphan_events', (SELECT count(*) FROM graph.event_participants p LEFT JOIN
          graph.derived_events e USING(event_id) WHERE e.event_id IS NULL),
        'orphan_maps', (SELECT count(*) FROM graph.event_participant_person_map m LEFT JOIN
          graph.event_participants p USING(event_participant_id) LEFT JOIN graph.persons s USING(person_id)
          WHERE p.event_participant_id IS NULL OR s.person_id IS NULL),
        'orphan_candidates', (SELECT count(*) FROM graph.event_participant_resolution_candidates c LEFT JOIN
          graph.event_participants p USING(event_participant_id) LEFT JOIN graph.persons s USING(person_id)
          WHERE p.event_participant_id IS NULL OR s.person_id IS NULL),
        'unused_persons', (SELECT count(*) FROM graph.persons s WHERE NOT EXISTS
          (SELECT 1 FROM graph.event_participant_person_map m WHERE m.person_id=s.person_id)
          AND NOT EXISTS (SELECT 1 FROM graph.event_participant_resolution_candidates c WHERE c.person_id=s.person_id)),
        'invalid_match_confidence', (SELECT count(*) FROM graph.event_participant_person_map
          WHERE match_confidence < 0 OR match_confidence > 1),
        'geo_person_links', (SELECT count(*) FROM geo.entity_locations WHERE person_id IS NOT NULL));
    """)


def verify_database(root, database, manifest):
    original = json.loads((root / "base-c2-manifest.json").read_text(encoding="utf-8"))
    reference = copy.deepcopy(original)
    expanded = manifest.get("expanded_base_tables", {})
    if expanded:
        if set(expanded) != {"graph.persons"} or original["tables"]["graph.persons"]["rows"] != 0:
            raise RuntimeError("Only the originally empty persons table may be expanded")
        reference["tables"].update(expanded)
        reference["foreign_keys"] = manifest["core_foreign_keys"]
        if any(fk not in reference["foreign_keys"] for fk in original["foreign_keys"]):
            raise RuntimeError("Original C2 foreign key removed or changed")
        prior = json.loads((root / "base-v1-manifest.json").read_text(encoding="utf-8"))
        if any(manifest["additional_tables"].get(name) != spec
               for name, spec in prior["additional_tables"].items()):
            raise RuntimeError("Original Z2 layer changed")
    report = {"c2_core": base.database_report(database, reference), "additional_tables": {}}
    for name, spec in manifest["additional_tables"].items():
        count = int(base.run_sql(database, f"SELECT count(*) FROM {base.qualified(name)};"))
        digest = table_digest(database, spec, name)
        if count != spec["rows"] or digest != spec["ordered_csv_sha256"]:
            raise RuntimeError(f"Z2 data mismatch: {name} ({count} rows)")
        report["additional_tables"][name] = {"rows": count, "sha256": digest}
    report["checks"] = extra_report(database)
    if report["checks"] != manifest["checks"]:
        raise RuntimeError("Additional geometry/raster checks differ from freeze")
    if expanded:
        report["people"] = people_report(database)
        if report["people"] != manifest["people_checks"]:
            raise RuntimeError("People/participant checks differ from freeze")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument("--database")
    args = parser.parse_args()
    root = args.bundle.resolve()
    count = base.verify_files(root)
    print(f"OK: {count} package files match SHA256SUMS")
    manifest = json.loads((root / "manifest.json").read_text(encoding="utf-8"))
    if args.database:
        print(json.dumps(verify_database(root, args.database, manifest), indent=2))
        print("OK: preserved core rows, declared expansions, all Z2 geometry and pixel hashes match")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        sys.exit(1)

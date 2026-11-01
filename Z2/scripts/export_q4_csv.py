"""Generate the Q4 elevation-profile CSVs from the Z2 PostgreSQL database.

Usage: python scripts/export_q4_csv.py [database]
Connection uses PGHOST/PGPORT/PGUSER/PGPASSWORD. Set PG_BIN if psql is not on PATH.
The SQL samples raster elevations; this script writes profiles and calculates
summary statistics, ascent/descent, and the steepest adjacent-sample segment.
"""
import csv
import hashlib
import io
import os
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATABASE = sys.argv[1] if len(sys.argv) > 1 else "dbs2_z2_v2"
DATASET_VERSION = "dbs2-z2-geo-v2"
PSQL = os.path.join(os.environ.get("PG_BIN", ""), "psql")
ENV = {**os.environ, "PGCLIENTENCODING": "UTF8"}


def run_query(sql_name):
    source = (ROOT / "sql" / "q4" / sql_name).read_text(encoding="utf-8")
    # Avoid passing explanatory comments through the Windows command code page.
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


def write_csv(relative_paths, header, rows):
    buffer = io.StringIO(newline="")
    writer = csv.DictWriter(buffer, fieldnames=header, lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
    data = buffer.getvalue().encode("utf-8")
    for relative in relative_paths:
        path = ROOT / "results" / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        print(f"wrote {path} ({len(data.splitlines())} lines)")
    return data


def fmt(value):
    return "" if value is None else f"{value:.6f}"


sample_bytes = run_query("q4-profile-samples.sql")
sample_reader = csv.DictReader(io.StringIO(sample_bytes.decode("utf-8")))
sample_header = sample_reader.fieldnames
all_samples = list(sample_reader)
if not all_samples:
    raise SystemExit("Q4 profile query returned no samples")

# Check the required start/end behavior and one row per distance/method.
groups = defaultdict(list)
for row in all_samples:
    groups[(int(row["interval_m"]), row["sampling_method"])].append(row)
for key, rows in groups.items():
    distances = [float(row["distance_m"]) for row in rows]
    length = float(rows[0]["line_length_m"])
    if distances[0] != 0.0 or distances[-1] != length:
        raise SystemExit(f"Q4 endpoint check failed for {key}")
    if len(distances) != len(set(distances)):
        raise SystemExit(f"Q4 duplicate sample position for {key}")
    if any(a >= b for a, b in zip(distances, distances[1:])):
        raise SystemExit(f"Q4 sample order check failed for {key}")

# Required CSVs: 250 m includes both methods; 1000 m includes nearest only.
for interval, root_name in (
    (250, "z2-q4-profile-250m.csv"),
    (1000, "z2-q4-profile-1000m.csv"),
):
    rows = [row for row in all_samples if int(row["interval_m"]) == interval]
    data = write_csv((root_name,), sample_header, rows)
    print(f"SHA-256 {root_name}: {hashlib.sha256(data).hexdigest()}")

# Compute summary metrics using only adjacent samples that are both valid.
summary_rows = []
summary_header = [
    "profile_variant", "route_id", "route_name", "line_length_m",
    "sample_count", "valid_sample_count", "nodata_sample_count",
    "minimum_elevation_m", "maximum_elevation_m", "mean_elevation_m",
    "total_ascent_m", "total_descent_m", "steepest_segment_start_m",
    "steepest_segment_end_m", "steepest_segment_start_elevation_m",
    "steepest_segment_end_elevation_m", "steepest_segment_direction",
    "steepest_segment_slope_percent",
]
for (interval, method), rows in sorted(groups.items()):
    rows.sort(key=lambda row: float(row["distance_m"]))
    valid = [row for row in rows if row["is_nodata"].lower() != "true"
             and row["elevation_m"] != ""]
    heights = [float(row["elevation_m"]) for row in valid]
    ascent = 0.0
    descent = 0.0
    segments = []
    for previous, current in zip(rows, rows[1:]):
        # Do not bridge across an NODATA sample.
        if (previous["is_nodata"].lower() == "true" or previous["elevation_m"] == ""
                or current["is_nodata"].lower() == "true" or current["elevation_m"] == ""):
            continue
        start_m = float(previous["distance_m"])
        end_m = float(current["distance_m"])
        start_z = float(previous["elevation_m"])
        end_z = float(current["elevation_m"])
        delta = end_z - start_z
        ascent += max(delta, 0.0)
        descent += max(-delta, 0.0)
        slope = abs(delta) / (end_m - start_m) * 100.0
        direction = "uphill" if delta > 0 else "downhill" if delta < 0 else "level"
        segments.append((slope, start_m, end_m, start_z, end_z, direction))
    # Greatest absolute slope; for an exact tie, choose the earliest segment.
    steepest = min(segments, key=lambda segment: (-segment[0], segment[1])) if segments else None
    summary_rows.append({
        "profile_variant": f"{interval}m_{method}",
        "route_id": rows[0]["route_id"],
        "route_name": rows[0]["route_name"],
        "line_length_m": fmt(float(rows[0]["line_length_m"])),
        "sample_count": len(rows),
        "valid_sample_count": len(valid),
        "nodata_sample_count": len(rows) - len(valid),
        "minimum_elevation_m": fmt(min(heights) if heights else None),
        "maximum_elevation_m": fmt(max(heights) if heights else None),
        "mean_elevation_m": fmt(sum(heights) / len(heights) if heights else None),
        "total_ascent_m": fmt(ascent),
        "total_descent_m": fmt(descent),
        "steepest_segment_start_m": fmt(steepest[1] if steepest else None),
        "steepest_segment_end_m": fmt(steepest[2] if steepest else None),
        "steepest_segment_start_elevation_m": fmt(steepest[3] if steepest else None),
        "steepest_segment_end_elevation_m": fmt(steepest[4] if steepest else None),
        "steepest_segment_direction": steepest[5] if steepest else "",
        "steepest_segment_slope_percent": fmt(steepest[0] if steepest else None),
    })

summary_data = write_csv(
    ("z2-q4-summary.csv",), summary_header, summary_rows
)
print(f"SHA-256 z2-q4-summary.csv: {hashlib.sha256(summary_data).hexdigest()}")

# Export raster/route input metadata and the tiles used to build the local mosaic.
checks_data = run_query("q4-raster-checks.sql")
checks_path = ROOT / "results" / "q4" / "z2-q4-raster-checks.csv"
checks_path.parent.mkdir(parents=True, exist_ok=True)
checks_path.write_bytes(checks_data)
print(f"wrote {checks_path} ({len(checks_data.splitlines())} lines)")
print(f"SHA-256 z2-q4-raster-checks.csv: {hashlib.sha256(checks_data).hexdigest()}")
print(f"dataset version: {DATASET_VERSION}")

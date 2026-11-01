"""Q5 client: call the QGIS Server, check the answers, measure 10 requests.

Usage (from the solution folder, server running on port 8080):
    python service-requests/q5_client.py
Uses psql (PG* variables, PG_BIN if psql is not on PATH) for the SQL comparison.

Both products use the same extent and CRS: EPSG:4326, lon -80..-60, lat 15..45.
  WMS 1.3.0 GetMap:     EPSG:4326 axis order is lat,lon -> BBOX=15,-80,45,-60
  WFS 1.1.0 GetFeature: QGIS reads EPSG:4326 as lon,lat -> BBOX=-80,15,-60,45
"""
import csv
import hashlib
import io
import json
import os
import statistics
import subprocess
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "service-requests" / "responses"
BASE = "http://127.0.0.1:8080/ows/"   # 127.0.0.1: "localhost" tries IPv6 first (+2 s)

WMS = {"SERVICE": "WMS", "VERSION": "1.3.0", "REQUEST": "GetMap",
       "LAYERS": "q2_regions", "STYLES": "", "CRS": "EPSG:4326",
       "BBOX": "15,-80,45,-60", "WIDTH": "600", "HEIGHT": "900", "FORMAT": "image/png"}
WFS = {"SERVICE": "WFS", "VERSION": "1.1.0", "REQUEST": "GetFeature",
       "TYPENAME": "q3_nearest_s1", "MAXFEATURES": "20", "SRSNAME": "EPSG:4326",
       "BBOX": "-80,15,-60,45,EPSG:4326", "OUTPUTFORMAT": "application/vnd.geo+json"}
FIELDS = ["nearest_rank", "source_object_type", "source_object_id", "distance_m",
          "location_id", "location_name", "geocode_status", "confidence", "point_kind"]


def get(params):
    """Send one request. wait = until headers arrive, total = until last byte."""
    url = BASE + "?" + urllib.parse.urlencode(params)
    start = time.perf_counter()
    with urllib.request.urlopen(url, timeout=120) as response:
        headers_at = time.perf_counter()
        body = response.read()
        end = time.perf_counter()
        return {"url": url, "status": response.status, "headers": dict(response.headers),
                "body": body, "total_s": end - start, "wait_s": headers_at - start,
                "download_s": end - headers_at}


def save(name, r, extension):
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"{name}.{extension}").write_bytes(r["body"])
    info = {"url": r["url"], "status": r["status"], "headers": r["headers"], "bytes": len(r["body"])}
    (OUT / f"{name}.headers.json").write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")


def check_wms(r):
    body = r["body"]
    assert r["status"] == 200 and r["headers"]["Content-Type"].startswith("image/png"), "not a PNG"
    assert body.startswith(b"\x89PNG"), "body is not PNG (service exception?)"
    width, height = int.from_bytes(body[16:20], "big"), int.from_bytes(body[20:24], "big")
    assert (width, height) == (600, 900), f"wrong image size {width}x{height}"


def wfs_rows(r):
    """Features as dicts; raises if the body is a service exception, not GeoJSON."""
    rows = []
    for feature in json.loads(r["body"])["features"]:
        row = {field: feature["properties"][field] for field in FIELDS}
        row["lon"], row["lat"] = feature["geometry"]["coordinates"]
        rows.append(row)
    return rows


def check_wfs(r):
    assert r["status"] == 200 and "json" in r["headers"]["Content-Type"], "not GeoJSON"
    rows = wfs_rows(r)
    assert len(rows) == 20, f"expected 20 features (limit), got {len(rows)}"
    assert all(-80 <= x["lon"] <= -60 and 15 <= x["lat"] <= 45 for x in rows), "outside BBOX"
    assert len({x["nearest_rank"] for x in rows}) == 20, "duplicate nearest_rank"
    return rows


def canonical_sha256(rows):
    """Checksum over attributes and coordinates, sorted by nearest_rank, fixed rounding."""
    lines = []
    for row in sorted(rows, key=lambda x: int(x["nearest_rank"])):
        values = [str(row[field]) for field in FIELDS[:3]]
        values += [f"{float(row['distance_m']):.3f}", str(row["location_id"]),
                   str(row["location_name"]), str(row["geocode_status"]),
                   f"{float(row['confidence']):.6f}", str(row["point_kind"]),
                   f"{float(row['lon']):.7f}", f"{float(row['lat']):.7f}"]
        lines.append(",".join(values))
    return hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest()


def psql_csv(query):
    """Run one SELECT through psql and return the rows as dicts."""
    psql = os.path.join(os.environ.get("PG_BIN", ""), "psql")
    output = subprocess.run(
        [psql, "-X", "-q", "-d", os.environ.get("PGDATABASE", "dbs2_z2_v2"),
         "-c", f"COPY ({query}) TO STDOUT WITH (FORMAT csv, HEADER true)"],
        stdout=subprocess.PIPE, check=True, env={**os.environ, "PGCLIENTENCODING": "UTF8"},
    ).stdout.decode("utf-8")
    return list(csv.DictReader(io.StringIO(output)))


EXTENT = "ST_MakeEnvelope(-80, 15, -60, 45, 4326)"
SQL_NEAREST = (f"SELECT {', '.join(FIELDS)}, ST_X(geom) AS lon, ST_Y(geom) AS lat "
               f"FROM z2_pub.q3_nearest_s1 WHERE geom && {EXTENT} ORDER BY nearest_rank")
SQL_REGIONS_IN_EXTENT = f"SELECT COUNT(*) AS n FROM z2_pub.q2_regions WHERE ST_Intersects(geom, {EXTENT})"


def p95_nearest_rank(values):
    ordered = sorted(values)
    return ordered[-(-95 * len(ordered) // 100) - 1]     # ceil(0.95 * n)-th value


def main():
    # 1. Capabilities: must be the capabilities document, not an exception.
    #    WMS lists all three layers; WFS publishes only the Q3 layer.
    for service, version, root, layers in (
            ("WMS", "1.3.0", b"WMS_Capabilities", ["q2_regions", "q4_profile_250m", "q3_nearest_s1"]),
            ("WFS", "1.1.0", b"WFS_Capabilities", ["q3_nearest_s1"])):
        r = get({"SERVICE": service, "VERSION": version, "REQUEST": "GetCapabilities"})
        assert r["status"] == 200 and root in r["body"][:500], f"{service} GetCapabilities failed"
        for layer in layers:
            assert f">{layer}<".encode() in r["body"], f"{service} is missing layer {layer}"
        if service == "WFS":
            assert b">q2_regions<" not in r["body"], "q2_regions must not be published via WFS"
        save(f"{service.lower()}-getcapabilities", r, "xml")
    print("GetCapabilities ok: WMS has 3 layers, WFS only q3_nearest_s1")

    # 2. One warm-up (run 0, not counted) and 10 measured requests per product.
    all_runs, summary = [], []
    for product, params, check, extension in (("wms_getmap_q2_regions", WMS, check_wms, "png"),
                                              ("wfs_getfeature_q3_nearest_s1", WFS, check_wfs, "geojson")):
        measured = []
        for run in range(11):
            r = get(params)
            result = check(r)
            all_runs.append({"product": product, "run": run, "counted": run > 0,
                             "http_status": r["status"], "bytes": len(r["body"]),
                             "total_s": f"{r['total_s']:.6f}", "wait_s": f"{r['wait_s']:.6f}",
                             "download_s": f"{r['download_s']:.6f}"})
            if run > 0:
                measured.append(r)
        save(product, r, extension)
        assert len({m["body"] for m in measured}) == 1, "responses differ between runs"
        totals = [m["total_s"] for m in measured]
        row = {"product": product, "request": r["url"], "measured_runs": len(measured),
               "p50_s": f"{statistics.median(totals):.6f}",
               "p95_nearest_rank_s": f"{p95_nearest_rank(totals):.6f}",
               "min_s": f"{min(totals):.6f}", "max_s": f"{max(totals):.6f}",
               "p50_wait_s": f"{statistics.median(m['wait_s'] for m in measured):.6f}",
               "p50_download_s": f"{statistics.median(m['download_s'] for m in measured):.6f}",
               "database_render_serialize_s": "not measured separately (inside wait_s)",
               "bytes": len(r["body"]), "db_objects": "", "wfs_sha256": "", "sql_sha256": ""}
        if product.startswith("wms"):
            row["db_objects"] = psql_csv(SQL_REGIONS_IN_EXTENT)[0]["n"]   # regions drawn
        if product.startswith("wfs"):
            row["db_objects"] = len(result)
            row["wfs_sha256"] = canonical_sha256(result)
            row["sql_sha256"] = canonical_sha256(psql_csv(SQL_NEAREST))
            assert row["wfs_sha256"] == row["sql_sha256"], "WFS result differs from SQL"
        summary.append(row)
        print(f"{product}: p50 {row['p50_s']} s, p95 {row['p95_nearest_rank_s']} s, {row['bytes']} bytes")

    # 3. Axis order: lat,lon BBOX for WFS EPSG:4326 -> HTTP 200 but 0 features.
    swapped = get({**WFS, "BBOX": "15,-80,45,-60,EPSG:4326"})
    save("wfs_axis_order_swapped_bbox", swapped, "geojson")
    assert swapped["status"] == 200 and len(wfs_rows(swapped)) == 0, "swapped BBOX returned features"
    print("swapped BBOX: HTTP 200 but 0 features -> HTTP 200 alone is no proof")

    # 4. Results: one row per product + every run.
    for path, rows in ((ROOT / "results" / "z2-q5-service-metrics.csv", summary),
                       (ROOT / "results" / "q5" / "z2-q5-service-timings.csv", all_runs)):
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=list(rows[0]), lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
        print(f"wrote {path.relative_to(ROOT)}  sha256 {hashlib.sha256(path.read_bytes()).hexdigest()}")
    print(f"WFS = SQL: {summary[1]['wfs_sha256']}")


if __name__ == "__main__":
    main()

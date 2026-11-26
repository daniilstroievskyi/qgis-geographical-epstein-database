"""Check OGC responses; an HTTP 200 alone may contain a service exception."""

import argparse
import hashlib
import json
from pathlib import Path
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET


def fetch(base, params):
    url = base + ("&" if "?" in base else "?") + urllib.parse.urlencode(params)
    with urllib.request.urlopen(url, timeout=30) as response:
        return url, response.read(), dict(response.headers)


def result_hash(ids):
    ordered = sorted(int(value) for value in ids)
    if len(ordered) != len(set(ordered)):
        raise ValueError("Duplicate location_id in WFS response")
    content = "".join(f"{len(str(value).encode('utf-8'))}:{value}\n" for value in ordered)
    return hashlib.sha256(content.encode("utf-8")).hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base-url", default="http://localhost:8080/demo/")
    parser.add_argument("--layer", default="demo_points")
    parser.add_argument("--capabilities-only", action="store_true")
    parser.add_argument("--expected-count", type=int)
    parser.add_argument("--expected-hash")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    report = {"base_url": args.base_url}
    for service, version, root in (
        ("WMS", "1.3.0", "WMS_Capabilities"),
        ("WFS", "1.1.0", "WFS_Capabilities"),
    ):
        url, body, headers = fetch(args.base_url, {
            "SERVICE": service, "VERSION": version, "REQUEST": "GetCapabilities",
        })
        tree = ET.fromstring(body)
        if tree.tag.rsplit("}", 1)[-1] != root:
            raise RuntimeError(f"{service} returned an exception or wrong document: {body[:500]!r}")
        report[service] = {"url": url, "bytes": len(body)}
        if args.output:
            args.output.mkdir(parents=True, exist_ok=True)
            (args.output / f"{service.lower()}-capabilities.xml").write_bytes(body)
    if not args.capabilities_only:
        url, body, headers = fetch(args.base_url, {
            "SERVICE": "WMS", "VERSION": "1.3.0", "REQUEST": "GetMap",
            "LAYERS": args.layer, "STYLES": "", "CRS": "EPSG:4326",
            "BBOX": "39,-75,42,-72", "WIDTH": "600", "HEIGHT": "600",
            "FORMAT": "image/png", "TRANSPARENT": "TRUE",
        })
        if not body.startswith(b"\x89PNG\r\n\x1a\n"):
            raise RuntimeError(f"GetMap did not return PNG: {body[:500]!r}")
        report["map"] = {"url": url, "bytes": len(body)}
        feature_url, features, feature_headers = fetch(args.base_url, {
            "SERVICE": "WFS", "VERSION": "1.1.0", "REQUEST": "GetFeature",
            "TYPENAME": args.layer, "OUTPUTFORMAT": "GeoJSON",
        })
        collection = json.loads(features)
        if collection.get("type") != "FeatureCollection":
            raise RuntimeError("GetFeature did not return a FeatureCollection")
        ids = [feature["properties"]["location_id"] for feature in collection["features"]]
        checksum = result_hash(ids)
        if args.expected_count is not None and len(ids) != args.expected_count:
            raise RuntimeError(f"Expected {args.expected_count} features, got {len(ids)}")
        if args.expected_hash and checksum != args.expected_hash:
            raise RuntimeError("WFS location_id hash differs from SQL reference")
        report["features"] = {"url": feature_url, "count": len(ids), "sha256": checksum}
        if args.output:
            (args.output / "map.png").write_bytes(body)
            (args.output / "features.geojson").write_bytes(features)
            (args.output / "headers.json").write_text(json.dumps({
                "map": headers, "features": feature_headers,
            }, indent=2), encoding="utf-8")
    if args.output:
        (args.output / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()

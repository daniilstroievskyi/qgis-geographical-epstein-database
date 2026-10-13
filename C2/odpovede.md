# C2 answers

## Uncertainty and coordinates

Automatic geocoding and valid geometry do not guarantee the correct real-world location. Confidence is a heuristic score; NULL means unknown. Region/route points can represent approximate locations, so status, provenance and metadata matter. An allowed NULL source_document_id differs from a missing required parent.

POINT(-74 40) means longitude -74, latitude 40. Swapped values can still pass range checks, so ranges alone do not prove axis order.

## Spatial selection and index

ST_Covers includes the triangle interior and boundary. The bbox operator && can accept points outside the triangle: (-72.5,41.5) passes bbox but fails the precise test. The boundary point (-73.5,40.5) passes ST_Covers. See the official [ST_Covers](https://postgis.net/docs/ST_Covers.html) and [bbox](https://postgis.net/docs/geometry_overlaps.html) documentation.

S0 has 53 locations; S1 has 42 after applying the assigned confidence/status policy. Unknown confidence fails S1. This policy does not guarantee accurate positions.

There are 82 bbox candidates and 53 exact results: 29/82 = 35.37% rejected. GiST provides a possible access path; count and ID hash remain unchanged. Its existence does not prove use or acceleration; a sequential scan is acceptable here.

## WMS/WFS

GetCapabilities describes each service. WMS GetMap returns an image; WFS GetFeature returns objects with attributes and geometry. Both use the same S0 view. Overlapping symbols prevent reliable counting from the image.

WMS 1.3.0/EPSG:4326 requires latitude/longitude BBOX: 39,-75,42,-72. Stored point X/Y and GeoJSON use longitude/latitude. WFS 1.1.0 returned all 53 objects without duplicate IDs; its canonical ID hash matches SQL (identity-check.json).

## Cache

The two measured WMS requests follow an earlier map request; their latest timings are in wms-times-and-headers.json. Headers include Cache-Control: no-store. Two timings cannot identify a cache layer; no-store does not disable database/OS caches.

Distinguishing caches requires browser network evidence for client caching, configured cache hit/miss and rendering logs for server map caching, and controlled database measurements such as EXPLAIN (ANALYZE, BUFFERS). Timings/headers are saved in wms-times-and-headers.json.

## AI audit

Tool/purpose: Codex for SQL, server setup and verification. Claim checked: "Bbox inclusion does not imply triangle inclusion; ST_Covers includes the boundary."

Test: the four assigned points were evaluated using && and ST_Covers without insertion. Results: interior true/true, bbox-only true/false, boundary true/true, exterior false/false. SQL and results are in kontroly-a-dotazy.sql and step3-bbox-gist-summary.txt. The claim was accepted after checking these results and the official documentation.

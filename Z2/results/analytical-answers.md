# Z2: analytical answers (Q1-Q5)

## Q1

Source: `dbs2-z2-geo-v2`; [Q1 SQL](../sql/q1/q1-coverage.sql), [audit SQL](../sql/audit.sql), [CSV](z2-q1-coverage.csv). CSV sort: `source_layer, geocode_status`. SHA-256: `87210707b3da2e84671315ff18b354709dab96f41bea8ce758ab39d57734b16c`. Recreate with `python scripts/export_q1_csv.py dbs2_z2_v2`.

An object is lost from S0 when none of its linked locations has a point with a `resolved_*` or `manual_override` status. `financial_transactions` loses the most in absolute terms: 23 of 6,791 (0.339%), versus 7 of 2,031 events (0.345%) and 0 of 27 investigative records; by share, events are marginally highest. S1 covers 6,502 transactions (95.74%), 2,005 events (98.72%) and all 27 investigative records. The two statuses with confidence 0.72 (`resolved_fallback` and `resolved_route_partial`) fall below the S1 threshold. The share denominator is every object of the layer in the package (with or without a point), so missing locations lower the share instead of disappearing. NULL confidence counts as unknown, not as 0: it is left out of the percentiles (`percentile_cont` ignores NULL), and such a location can never be in S1. In this package only the 14 unresolved locations have NULL confidence, and they also have no point, so they are in neither S0 nor S1.

The CSV counts distinct literal `location_name` values and distinct `(object type, ID)` pairs per status. Each object has one location link in this snapshot. All 2,031 events lack source documents; transactions and investigative records have them. All 82 locations with a `bbox` are `resolved_route` points (32 event, 50 transaction locations): their `geom` is a route point and the `bbox` is the route envelope; no location has a bbox without a point. By geocoder `request_kind`, points represent a place (`resolved_alias/exact/fallback`), postal area, region or country centroid, or a route (`resolved_route*`), so a point is not necessarily an exact event location ([audit](../sql/audit.sql) check 14). Package verification matched manifest counts and hashes, and audit check 13 repeats the row counts in SQL. The audit found no integrity issues. One region (Egypt) has an invalid `geom_raw` (ring self-intersection) and a valid working `geom` produced by `ST_MakeValid + polygon extraction + ST_Multi`; source data was not changed. There is also one informational route-context row (location 322, Saint Thomas, VI). Confidence is a matching score, not a probability of correctness.

## Q2

Source: `dbs2-z2-geo-v2`; [region query](../sql/q2/q2-regions.sql), [spatial checks](../sql/q2/q2-spatial-checks.sql), [CRS demonstration](../sql/q2/q2-crs-demo.sql); [CSV generator](../scripts/export_q2_csv.py). Outputs: [regions](z2-q2-regions.csv), [spatial checks](q2/z2-q2-spatial-checks.csv), [CRS demonstration](q2/z2-q2-crs-demo.csv). Regenerate with `python scripts/export_q2_csv.py dbs2_z2_v2`.

The 258-row region CSV retains regions with zero objects. It uses `ST_Covers`, so boundary points are included, and counts each object once per region by `(type, ID)`. Source columns are `geometry` in EPSG:4326: X is longitude and Y is latitude, in degrees. For area, `ST_Transform(geom, 8857)` converts geometry to EPSG:8857 (Equal Earth), whose coordinates are in metres; `ST_Area` returns m^2, divided by 1,000,000 for km^2. Density is objects per 10,000 km^2. No `geography` cast is used. S1 excludes locations with NULL confidence. Both rankings (`count_rank`, `density_rank`) cover all regions and break ties by the smaller `region_id`.

The top three regions by object count are the same in S0 and S1: United States (6,928 / 6,801), U.S. Virgin Islands (361 / 361), and France (202 / 202). By density, S0 is U.S. Virgin Islands (10,174.99), Montserrat (3,012.19), Monaco (530.80); S1 is U.S. Virgin Islands (10,174.99), Monaco (530.80), Bermuda (160.51). Montserrat's 30 objects all use `resolved_fallback` at confidence 0.72, so none remain in S1. The high density in small regions reflects their small area; it does not mean they have the most objects.

Of 537 point locations, 0 lie on region boundaries, 0 are covered by multiple regions, and 58 are outside all region polygons. The CRS example uses Afghanistan: the transformed area is 642,181.1013 km^2, while direct `ST_Area` in EPSG:4326 returns 62.591664 degree^2, which is not a physical area. The transformed area is the expected order of magnitude for a country; this is the size check. `ST_SetSRID` leaves coordinates unchanged; `ST_Transform` converts them. Natural Earth regions are cartographic boundaries, and point coverage does not prove an event occurred there.

CSV metadata: `z2-q2-regions.csv`, sorted by `region_id`: SHA-256 `69a41bc86efcab4f77000639838713a41d42a59bae519bab3faf883a69e412f3`; `q2/z2-q2-spatial-checks.csv`, one aggregate row: `adcdf89353901f7599f2e6dc1a29f08c504fb05379f9c055be336481e2dadc40`; `q2/z2-q2-crs-demo.csv`, sample region ordered by `region_id`: `398356f103cb4a0f6580f57656347ceea220ae4d38003e63c3e8cc0d5a878679`.

## Q3

Source: `dbs2-z2-geo-v2`; SQL: [radius summary](../sql/q3/q3-radius-summary.sql), [nearest 20](../sql/q3/q3-nearest.sql), [objects dropped from S0 results](../sql/q3/q3-dropped.sql), and [25 km reference comparison](../sql/q3/q3-radius-validation.sql). Recreate all files with [the exporter](../scripts/export_q3_csv.py): `python scripts/export_q3_csv.py dbs2_z2_v2`.

The origin is location 109, New York City, NY (`POINT(-74.00597 40.71427)`). Both origin and candidate points are EPSG:4326 `geometry` (longitude/latitude degrees); the SQL casts them to EPSG:4326 `geography` and uses the WGS84 spheroid with `ST_Distance(..., true)`, returning metres. S0 keeps points with a `resolved_*` or `manual_override` status; S1 additionally requires location confidence >= 0.8. For each typed object and variant, the nearest qualifying location is chosen first, with smaller `location_id` breaking an equal-distance tie. Radius comparisons include equality and zero distance. As a size check, the selected point for location 44 has the same coordinates as the origin and correctly measures 0 m.

| Variant | Radius | Events | Transactions | Investigative records | Total objects |
| --- | ---: | ---: | ---: | ---: | ---: |
| S0 | 25 km | 991 | 4,123 | 0 | 5,114 |
| S1 | 25 km | 991 | 4,117 | 0 | 5,108 |
| S0 | 100 km | 1,005 | 4,201 | 0 | 5,206 |
| S1 | 100 km | 1,005 | 4,193 | 0 | 5,198 |

The nearest-20 lists are identical in S0 and S1: all 20 are distinct events at 0 m through location 44 (`NY`). Its point is a geocoded match to New York City (`PPL`), with status `resolved_alias` and confidence 0.93. This is why no object drops from the nearest-20 list; the origin’s own location is allowed, as required. These are records linked to a shared point, not evidence that each event occurred at that point. 5,055 objects in S0 (5,053 in S1) lie at exactly 0 m, so the top 20 is a deterministic slice of them chosen by the required tie-break (`source_object_type`, then `source_object_id`), not the 20 "most relevant" objects.

Six transactions leave the 25 km set in S1: IDs 17522, 20104, 21109, 21998, 22001, and 22449. Two more leave the 100 km set: 14538 and 17773. All eight have no S1-eligible location: they use `resolved_route_partial` or `resolved_fallback` at confidence 0.72. The 25 km losses include two zero-distance route-partial points; zero distance itself does not exclude them from S0. The fallback points show why S1 matters. Location 244 `Newark, DE` was matched to Newark, **NJ** (GeoNames `matched_admin1_code = NJ`), because the request treated `DE` as a country code. That is why it lies 14.3 km from New York instead of about 170 km away. Likewise, `Somerville, MA` (location 443) was matched to Somerville, NJ, 53.4 km away. These objects are within the S0 radii only because of a wrong geocode.

The 25 km candidate-filtered result was compared for both variants with an exhaustive reference that measures every eligible object-location pair. Both produced 10,222 object rows across S0 and S1 and the same SHA-256 (`a3993660de0fecd51f3d6393fa7d6dd29877c74f44272434f39d3557840bd79e`); see the [validation record](q3/z2-q3-radius-validation.csv). No KNN approximation was used.

`source_object_type` uses the assignment's type values `event`, `financial_transaction`, `investigative_record`. CSV metadata (dataset version `dbs2-z2-geo-v2`; hashes are SHA-256): [radius summary](z2-q3-radius-summary.csv), sorted by `radius_km, variant, source_object_type`: `f2b7f4f0d6a3376de4281627a6bae0588ec97c9b96abe9381f308883bbfd4020`; [nearest 20](z2-q3-nearest.csv), sorted by `variant, distance_m, source_object_type, source_object_id, location_id`: `0f8c196e765bc309859bc5bc9f27adc18c33b74d7ee5a705bdf93a604128f2ae`; [S0 drops](z2-q3-dropped.csv), sorted by `scope, s0_distance_m, source_object_type, source_object_id`: `fef593325976b646e9f915752e8c3d0cb9fe357479bebcfefaf5aca170bdaf4f`; [validation record](q3/z2-q3-radius-validation.csv), one row: `c929a2c583c92f838b090cd61126d7bf107a073c1effd189d703e415ba5b83db`; [validation detail](q3/z2-q3-radius-validation-detail.csv), sorted by `method, variant, distance_m, source_object_type, source_object_id, location_id`: `f9636faf95dc67d3016c0c69b067adc840e5e86d6111adb20c56430b34fb8e07`.

## Q4

Source: dataset `dbs2-z2-geo-v2`; [profile SQL](../sql/q4/q4-profile-samples.sql), [raster/route checks](../sql/q4/q4-raster-checks.sql), and [CSV exporter](../scripts/export_q4_csv.py). Recreate with `python scripts/export_q4_csv.py dbs2_z2_v2`.

The transect is route 1, length 9,908.598 m after transforming its EPSG:4326 `geometry` (longitude/latitude degrees) to EPSG:32620. Sampling distances use geometry in that UTM CRS; sample points are transformed back to EPSG:4326 geometry to read raster band 1. No `geography` distance is used. The raster is the one-band Copernicus GLO-30 DSM in EPSG:4326, with elevations in metres above EGM2008. It is stored as 144 tiles of 300 × 300 pixels; the imported NODATA marker is -9999. The original GeoTIFF SHA-256 in the dataset bundle is `8da4eea0978113f2464d3eeb64905431f797558b8c056117ca447d3748b8e4c1`. The query mosaics tiles intersecting the buffered route envelope so bilinear samples can access neighbors across tile seams. This transect uses one tile. Zero is retained as a valid elevation.

The 250 m profiles each have 41 samples: 0 through 9,750 m, then the exact 9,908.598 m endpoint. The 1,000 m profile has 11 samples: 0 through 9,000 m, then the endpoint. The endpoint occurs once in each profile. All 93 sample rows have valid values and no NODATA samples. If a sample were NODATA, it would be stored as an empty value (never as 0) and ascent/descent would skip both segments around it instead of bridging the gap.

| Profile | Min (m) | Max (m) | Mean (m) | Ascent (m) | Descent (m) | Steepest segment | Direction | Slope |
| --- | ---: | ---: | ---: | ---: | ---: | --- | --- | ---: |
| 250 m nearest | 0.000 | 420.336 | 169.488 | 787.535 | 777.510 | 1,250–1,500 m | Uphill | 60.535% |
| 250 m bilinear | 0.000 | 418.524 | 168.582 | 795.023 | 784.737 | 1,250–1,500 m | Uphill | 55.860% |
| 1,000 m nearest | 0.000 | 420.336 | 156.126 | 505.584 | 495.560 | 1,000–2,000 m | Uphill | 42.034% |

The 250 m nearest profile records more cumulative ascent/descent than the 1,000 m profile because it samples more local rises and dips. Bilinear changes elevations by interpolating neighboring pixels; nearest takes a single pixel. Neither finer spacing nor interpolation guarantees greater truth: the raster is a DSM that includes vegetation and buildings, and it represents a sampled surface rather than a perfect ground survey.

Outputs and SHA-256 (dataset version `dbs2-z2-geo-v2`): [250 m profile](z2-q4-profile-250m.csv), sorted by `sampling_method, distance_m`: `99d3d92cad4a3d527c001a99f2fd0b9d7bb1f60cf437c5561d0936d9ec93bea9`; [1,000 m profile](z2-q4-profile-1000m.csv), sorted by `distance_m`: `82cba8169dce84ad0930edee4aa3345650901aeb258fd3abc533849e74dfd5a6`; [summary](z2-q4-summary.csv), sorted by numeric interval then method: `620d5063f858a677debca827fd5621caecbd337dfe0821aef1339ad1dce89500`; [input checks](q4/z2-q4-raster-checks.csv), one row: `1e714dc4122e2c869d0276a3ae50f101f55565273a2ae5bf0d39a7a767121148`.

## Q5

Source: `dbs2-z2-geo-v2`; [views](../sql/q5-publication.sql), [project](../service-requests/project/mapa.qgz) built by [build_project.py](../service-requests/build_project.py), [Compose](../service-requests/compose.yaml), [client](../service-requests/q5_client.py), [requests](../service-requests/requests.http), [responses and headers](../service-requests/responses/). Steps: [run.md](../run.md#4-q5-qgis-server-wmswfs-and-client).

**Setup.** PostGIS -> 3 read-only views in `z2_pub` (the Q2/Q3/Q4 SQL) -> QGIS project (libpq service, no password stored) -> QGIS Server 3.44.15 in Docker (`127.0.0.1:8080`) -> Python client. Both products use the same extent and CRS: EPSG:4326 `geometry` in degrees, lon -80..-60, lat 15..45.

- **WMS (Q2):** `q2_regions`, S1 objects per 10,000 km² (area from EPSG:8857), 0 as its own grey class. WMS 1.3.0 uses lat,lon order: `BBOX=15,-80,45,-60`, 600 × 900 PNG. Checked: HTTP 200, `image/png`, PNG signature, image size 600 × 900, no `ServiceException`. 28 regions in the extent. The Q4 profile (`q4_profile_250m`) is a second WMS layer.
- **WFS (Q3):** `q3_nearest_s1`, the only WFS layer, read-only. WFS 1.1.0, `MAXFEATURES=20`, `BBOX=-80,15,-60,45` (QGIS reads `EPSG:4326` here as lon,lat), GeoJSON. Checked: 20 features, all inside the BBOX. Checksum over the features sorted by `nearest_rank` (all attributes, fixed rounding, lon/lat to 7 decimals): `faa74475dc33252c8c43836cfbdd232376391135d4910e6318a81c46bac7e75c`, **equal to the same rows from SQL**.
- **Axis order:** the same WFS request with lat,lon order returns **HTTP 200 but 0 features**, so HTTP 200 alone proves nothing.

1 warm-up + 10 measured requests per product, same client; p95 = nearest rank (the maximum of 10).

| Product | p50 (s) | p95 (s) | Min (s) | Max (s) | Wait p50 (s) | Download p50 (s) | Bytes | DB objects |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| WMS GetMap `q2_regions` | 1.759 | 1.920 | 0.797 | 1.920 | 1.759 | 0.0002 | 78,403 | 28 regions |
| WFS GetFeature `q3_nearest_s1` | 0.125 | 0.149 | 0.113 | 0.149 | 0.125 | 0.0002 | 6,501 | 20 objects |

**Time parts.** `download` (headers -> last byte) is the network transfer and is negligible on localhost. `wait` (request -> headers) contains the database, rendering/serialization and encoding together; these are **not measured separately**. For orientation, the view alone in psql (`EXPLAIN ANALYZE`) takes about 0.6 s for `q2_regions` (it recomputes Q2 on every request) and about 0.07 s for `q3_nearest_s1`. The difference between the HTTP time and EXPLAIN is **not** network time: it is mostly QGIS work (rendering, serialization). Note: using `localhost` instead of `127.0.0.1` added 2 s per request (Windows tries IPv6 first).

**Client vs server.** WMS sends pixels: any new extent, size, layer or style needs a new GetMap. WFS sends features: the client can restyle, sort, filter and compute locally; only a new extent, limit or attributes need a new request. On the server: region labels only at scales above 1:30,000,000, the profile only below 1:2,000,000; polygons simplified to about 1 px only when drawn (the data is not simplified); limits of WMS 2048 × 2048 px and WFS 20 features. No HTTP cache (`Cache-Control: no-store`). QGIS Server caches the project and reloads it within 1 s after a change. The views are not materialized, so a data change is visible on the next request.

**Comparison and risks.** WMS shows a finished map and reveals only what is drawn, but it cannot be analysed further and is slower here. WFS is small, fast and verifiable, but it hands out the data itself (exact coordinates, IDs, location names), which anyone can copy. So only the needed attributes are published: no documents, person names or geocoder metadata, and no WFS editing. The server listens only on `127.0.0.1`. **Limitation:** a published point is a geocoded point linked to a record (all 20 objects share the NYC point of location 44); it does not prove the event happened there.

CSV SHA-256 (`dbs2-z2-geo-v2`): [metrics](z2-q5-service-metrics.csv), one row per product (WMS, WFS): `b27e869a570e8729c397d700b356036f1e59e1a1823472ee669e37ebaada2a83`; [all runs](q5/z2-q5-service-timings.csv), sorted by product (WMS, WFS) then run, run 0 = warm-up: `59b08f529d1c9024f6ffa5dba05a2bc1fd2f444a25c5ab17b596d8be96c3e28f`.

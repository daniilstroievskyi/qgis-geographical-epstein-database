"""Build the Z2 Q5 QGIS project (project/mapa.qgz) from the z2_pub views.

Runs with the QGIS 3.44 Python bindings inside the dbs2/qgis-server:1.0 image,
so the project is written by the same QGIS version that serves it:

    docker compose --env-file .env run --rm --no-deps --entrypoint "" \
        -v ./project:/out qgis \
        env PGSERVICEFILE=/config/pg_service.conf QT_QPA_PLATFORM=offscreen \
        python3 /opt/z2/build_project.py /out/mapa.qgz

Layers use only the libpq service name 'dbs2_c2' (see config/); no host,
login or password is written into the project. The project can be opened and
restyled in QGIS Desktop with config/pg_service.desktop.conf.example.

Publication:
  WMS  q2_regions       thematic map, S1 objects per 10 000 km2 (graduated)
  WMS  q4_profile_250m  derived elevation profile, visible below 1:2 000 000
  WMS+WFS q3_nearest_s1 S1 nearest 20 objects; the only WFS layer, read-only
"""

import sys

from qgis.core import (
    Qgis, QgsApplication, QgsCoordinateReferenceSystem, QgsDataSourceUri,
    QgsFillSymbol, QgsGraduatedSymbolRenderer, QgsMarkerSymbol,
    QgsPalLayerSettings, QgsProject, QgsRectangle, QgsReferencedRectangle,
    QgsRendererRange, QgsTextFormat, QgsVectorLayer,
    QgsVectorLayerSimpleLabeling, QgsVectorSimplifyMethod, QgsWkbTypes,
)
from qgis.PyQt.QtGui import QColor

SERVICE = "dbs2_c2"
# Common extent for the WMS and WFS measurements: NYC (Q3) to the U.S. Virgin
# Islands (Q4 transect), EPSG:4326 lon/lat order here.
EXTENT = QgsRectangle(-80.0, 15.0, -60.0, 45.0)


def pg_layer(table, key, geometry_type, title, short_name):
    uri = QgsDataSourceUri()
    uri.setService(SERVICE)
    uri.setDataSource("z2_pub", table, "geom", "", key)
    uri.setSrid("4326")
    uri.setWkbType(geometry_type)
    uri.setUseEstimatedMetadata(False)
    layer = QgsVectorLayer(uri.uri(False), title, "postgres")
    if not layer.isValid():
        raise RuntimeError(f"Cannot load z2_pub.{table} via service {SERVICE}")
    layer.setShortName(short_name)
    layer.setTitle(title)
    return layer


def graduated(field, classes, symbol_factory):
    ranges = []
    for lower, upper, color, label in classes:
        symbol = symbol_factory(color)
        ranges.append(QgsRendererRange(lower, upper, symbol, label))
    renderer = QgsGraduatedSymbolRenderer(field, ranges)
    renderer.setMode(QgsGraduatedSymbolRenderer.Custom)
    return renderer


def style_regions(layer):
    def fill(color):
        return QgsFillSymbol.createSimple({
            "color": color, "outline_color": "#6b6b6b", "outline_width": "0.15",
        })
    # Manual log-like classes; 0 is its own class so empty regions stay visible.
    layer.setRenderer(graduated("s1_objects_per_10000_km2", [
        (0.0, 0.0, "#f2f2f2", "0"),
        (0.000001, 1.0, "#fde0c5", "> 0 - 1"),
        (1.000001, 10.0, "#facba6", "1 - 10"),
        (10.000001, 100.0, "#f59e72", "10 - 100"),
        (100.000001, 1000.0, "#e4572e", "100 - 1 000"),
        (1000.000001, 1.0e9, "#a52a2a", "> 1 000"),
    ], fill))
    # Rendering-time simplification only (data and WFS are not simplified).
    simplify = QgsVectorSimplifyMethod()
    simplify.setSimplifyHints(Qgis.VectorRenderingSimplificationFlag.GeometrySimplification)
    simplify.setThreshold(1.0)
    simplify.setForceLocalOptimization(True)
    layer.setSimplifyMethod(simplify)
    # Names only at regional scales; at continental scales they would overlap.
    labels = QgsPalLayerSettings()
    labels.fieldName = "region_name"
    labels.scaleVisibility = True
    labels.minimumScale = 30_000_000
    labels.maximumScale = 0
    text = QgsTextFormat()
    text.setSize(8)
    labels.setFormat(text)
    layer.setLabeling(QgsVectorLayerSimpleLabeling(labels))
    layer.setLabelsEnabled(True)


def style_profile(layer):
    def marker(color):
        return QgsMarkerSymbol.createSimple({
            "name": "circle", "color": color, "outline_color": "#333333", "size": "2.4",
        })
    layer.setRenderer(graduated("elevation_nearest_m", [
        (-1.0e6, 0.0, "#2c7bb6", "<= 0 m"),
        (0.000001, 100.0, "#abd9e9", "0 - 100 m"),
        (100.000001, 200.0, "#ffffbf", "100 - 200 m"),
        (200.000001, 300.0, "#fdae61", "200 - 300 m"),
        (300.000001, 1.0e6, "#d7191c", "> 300 m"),
    ], marker))
    layer.setScaleBasedVisibility(True)
    layer.setMinimumScale(2_000_000)
    layer.setMaximumScale(0)


def style_nearest(layer):
    layer.renderer().setSymbol(QgsMarkerSymbol.createSimple({
        "name": "star", "color": "#1f4e9e", "outline_color": "#ffffff", "size": "4",
    }))


def main(output):
    app = QgsApplication([], False)
    app.initQgis()
    project = QgsProject.instance()
    project.setTitle("DBS2 Z2 Q5 - dbs2-z2-geo-v2")
    project.setCrs(QgsCoordinateReferenceSystem("EPSG:4326"))

    regions = pg_layer("q2_regions", "region_id", QgsWkbTypes.MultiPolygon,
                       "Q2 regions: S1 objects per 10 000 km2", "q2_regions")
    profile = pg_layer("q4_profile_250m", "sample_index", QgsWkbTypes.Point,
                       "Q4 profile 250 m (DSM, m EGM2008)", "q4_profile_250m")
    nearest = pg_layer("q3_nearest_s1", "nearest_rank", QgsWkbTypes.Point,
                       "Q3 S1 nearest 20 objects from location 109", "q3_nearest_s1")
    style_regions(regions)
    style_profile(profile)
    style_nearest(nearest)
    for layer in (regions, profile, nearest):
        project.addMapLayer(layer)

    project.viewSettings().setDefaultViewExtent(
        QgsReferencedRectangle(EXTENT, project.crs()))

    # WMS: advertise capabilities, short names, CRS list, extent, size limits.
    project.writeEntry("WMSServiceCapabilities", "/", True)
    project.writeEntry("WMSServiceTitle", "/", "DBS2 Z2 Q5 (dbs2-z2-geo-v2)")
    project.writeEntry("WMSServiceAbstract", "/",
                       "Q2 regions and Q4 profile (WMS); Q3 S1 nearest 20 (WFS). Local course server.")
    project.writeEntry("WMSUseLayerIDs", "/", False)
    project.writeEntry("WMSCrsList", "/", ["EPSG:4326"])
    project.writeEntry("WMSExtent", "/", [str(v) for v in (-180.0, -90.0, 180.0, 90.0)])
    project.writeEntry("WMSMaxWidth", "/", 2048)
    project.writeEntry("WMSMaxHeight", "/", 2048)
    # WFS: only the Q3 layer, read-only, 7 decimal places (~1 cm) in output.
    project.writeEntry("WFSLayers", "/", [nearest.id()])
    project.writeEntry("WFSLayersPrecision", "/" + nearest.id(), 7)
    project.writeEntry("WFSTLayers", "Insert", [])
    project.writeEntry("WFSTLayers", "Update", [])
    project.writeEntry("WFSTLayers", "Delete", [])
    project.writeEntry("WFSUrl", "/", "")

    project.setFilePathStorage(Qgis.FilePathType.Relative)
    if not project.write(output):
        raise RuntimeError(f"Cannot save {output}")
    print(f"wrote {output}: " + ", ".join(
        f"{layer.shortName()}={layer.featureCount()}" for layer in (regions, profile, nearest)))
    project.clear()
    app.exitQgis()


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/out/mapa.qgz")

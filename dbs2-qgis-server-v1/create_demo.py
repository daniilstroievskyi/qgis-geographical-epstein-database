"""Build an independent three-point fixture, never the assessed C2 selection."""

from pathlib import Path

from qgis.core import (
    QgsApplication, QgsCoordinateReferenceSystem, QgsProject,
    QgsRectangle, QgsReferencedRectangle, QgsVectorLayer,
)


def publish(project, layer):
    layer.setShortName("demo_points")
    project.addMapLayer(layer)
    project.setCrs(QgsCoordinateReferenceSystem("EPSG:4326"))
    project.viewSettings().setDefaultViewExtent(
        QgsReferencedRectangle(QgsRectangle(-75, 39, -72, 42), project.crs())
    )
    project.writeEntry("WMSServiceCapabilities", "/", True)
    project.writeEntry("WMSServiceTitle", "/", "DBS2 synthetic demo")
    project.writeEntry("WMSUseLayerIDs", "/", False)
    project.writeEntry("WFSLayers", "/", [layer.id()])
    project.writeEntry("WFSTLayers", "Insert", [])
    project.writeEntry("WFSTLayers", "Update", [])
    project.writeEntry("WFSTLayers", "Delete", [])


def main():
    app = QgsApplication([], False)
    app.initQgis()
    folder = Path("/opt/dbs2/demo")
    source = folder / "points.geojson"
    source.write_text('''{"type":"FeatureCollection","features":[
      {"type":"Feature","properties":{"location_id":1},"geometry":{"type":"Point","coordinates":[-74.5,39.5]}},
      {"type":"Feature","properties":{"location_id":2},"geometry":{"type":"Point","coordinates":[-74,40]}},
      {"type":"Feature","properties":{"location_id":3},"geometry":{"type":"Point","coordinates":[-73.5,40.5]}}
    ]}''', encoding="utf-8")
    layer = QgsVectorLayer(str(source), "demo_points", "ogr")
    if not layer.isValid():
        raise RuntimeError("Cannot load synthetic fixture")
    project = QgsProject.instance()
    publish(project, layer)
    project.setFilePathStorage(Qgis.FilePathType.Absolute)
    if not project.write(str(folder / "demo.qgz")):
        raise RuntimeError("Cannot save demo project")
    project.clear()
    app.exitQgis()


if __name__ == "__main__":
    from qgis.core import Qgis
    main()

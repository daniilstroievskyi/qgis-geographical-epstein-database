"""Create the exercise 4 view/project inside the supplied QGIS container."""
import argparse
import os
from pathlib import Path

import psycopg2
from qgis.core import (
    Qgis, QgsApplication, QgsCoordinateReferenceSystem, QgsDataSourceUri,
    QgsMarkerSymbol, QgsProject, QgsRectangle, QgsReferencedRectangle,
    QgsVectorLayer,
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sql', type=Path, default=Path('/tmp/kontroly-a-dotazy.sql'))
    parser.add_argument('--reference-ids', type=Path, default=Path('/tmp/s0-post-hash-input-lf.txt'))
    parser.add_argument('--output', type=Path, default=Path('/tmp/mapa.qgz'))
    args = parser.parse_args()
    # Run only the publication section; the GiST experiment is not replayed here.
    sql = args.sql.read_text(encoding='utf-8-sig').split('-- Exercise 4: publication view.', 1)[1]
    with psycopg2.connect(service='dbs2_c2') as connection:
        with connection.cursor() as cursor:
            cursor.execute(sql.replace('BEGIN;', '').replace('COMMIT;', ''))
            cursor.execute('SELECT location_id FROM c2.locations_in_area ORDER BY location_id')
            ids = [row[0] for row in cursor.fetchall()]
            if len(ids) != len(set(ids)):
                raise RuntimeError('Duplicate SQL location_id')
            canonical = ''.join(f'{len(str(i).encode("utf-8"))}:{i}\n' for i in ids).encode('utf-8')
            if canonical != args.reference_ids.read_bytes():
                raise RuntimeError('The current view differs from the saved S0 SQL identities')

    app = QgsApplication([], False)
    app.initQgis()
    project = QgsProject.instance()
    uri = QgsDataSourceUri()
    uri.setConnection('dbs2_c2', '', os.environ.get('PGUSER', ''), '')
    uri.setDataSource('c2', 'locations_in_area', 'geom', '', 'location_id')
    uri.setSrid('4326')
    uri.setWkbType(Qgis.WkbType.Point)
    layer = QgsVectorLayer(uri.uri(False), 'locations_in_area', 'postgres')
    if not layer.isValid() or layer.featureCount() != len(ids):
        raise RuntimeError('QGIS cannot read all objects from the view')
    layer.setShortName('locations_in_area')
    layer.setTitle('C2 precise S0 selection')
    layer.renderer().setSymbol(QgsMarkerSymbol.createSimple({
        'name': 'circle', 'color': '35,106,180,255',
        'outline_color': '255,255,255,255', 'outline_width': '0.3', 'size': '3.2',
    }))
    project.addMapLayer(layer)
    project.setTitle('C2: locations in the study area (S0)')
    project.setCrs(QgsCoordinateReferenceSystem('EPSG:4326'))
    project.viewSettings().setDefaultViewExtent(
        QgsReferencedRectangle(QgsRectangle(-75, 39, -72, 42), project.crs())
    )
    project.setFilePathStorage(Qgis.FilePathType.Relative)
    project.writeEntry('WMSServiceCapabilities', '/', True)
    project.writeEntry('WMSServiceTitle', '/', 'C2 precise S0 selection')
    project.writeEntry('WMSUseLayerIDs', '/', False)
    project.writeEntry('WMSCrsList', '/', ['EPSG:4326', 'CRS:84'])
    project.writeEntry('WFSLayers', '/', [layer.id()])
    for operation in ('Insert', 'Update', 'Delete'):
        project.writeEntry('WFSTLayers', operation, [])
    if not project.write(str(args.output)):
        raise RuntimeError('Cannot save QGIS project')
    print(f'Saved password-free {args.output}; {len(ids)} SQL identities match the reference.')
    project.clear()
    del layer
    app.exitQgis()


if __name__ == '__main__':
    main()

"""Recreate part 4 responses, identity evidence, and WMS timings on the host."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile


def main():
    folder = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--base-url', default='http://localhost:8080/ows/')
    parser.add_argument('--output', type=Path, default=folder / 'vysledky')
    args = parser.parse_args()
    helper = runpy.run_path(str(folder.parent / 'dbs2-qgis-server-v1/check_server.py'))
    result_hash = helper['result_hash']
    with zipfile.ZipFile(folder / 'mapa.qgz') as archive:
        project = ET.fromstring(archive.read(next(n for n in archive.namelist() if n.endswith('.qgs'))))
        for source in project.findall('.//datasource'):
            if 'password=' in (source.text or '') or 'authcfg=' in (source.text or ''):
                raise RuntimeError('Project contains saved authentication information')

    reference = (folder / 'vysledky/s0-post-hash-input-lf.txt').read_bytes()
    sql_ids = []
    for line in reference.decode('utf-8').splitlines():
        length, value = line.split(':', 1)
        if int(length) != len(value.encode('utf-8')):
            raise RuntimeError('Invalid SQL reference encoding')
        sql_ids.append(int(value))
    sql_hash = result_hash(sql_ids)
    if reference != ''.join(f'{len(str(i).encode("utf-8"))}:{i}\n' for i in sorted(sql_ids)).encode('utf-8'):
        raise RuntimeError('SQL reference is not in canonical sorted UTF-8/LF form')

    urls = [line[4:] for line in (folder / 'requests.http').read_text(encoding='utf-8').splitlines()
            if line.startswith('GET ')]
    responses = {}
    for source_url in urls:
        query = urllib.parse.urlsplit(source_url).query
        params = urllib.parse.parse_qs(query)
        key = (params['SERVICE'][0], params['REQUEST'][0])
        if key in responses:
            raise RuntimeError('Duplicate request in requests.http')
        url = args.base_url + '?' + query
        with urllib.request.urlopen(url, timeout=30) as response:
            responses[key] = (url, response.read())
    expected_keys = {('WMS', 'GetCapabilities'), ('WFS', 'GetCapabilities'),
                     ('WMS', 'GetMap'), ('WFS', 'GetFeature')}
    if set(responses) != expected_keys:
        raise RuntimeError('requests.http must contain the four required requests')
    for service in ('WMS', 'WFS'):
        body = responses[(service, 'GetCapabilities')][1]
        if ET.fromstring(body).tag.rsplit('}', 1)[-1] != service + '_Capabilities':
            raise RuntimeError(f'{service} returned an exception instead of capabilities')
    map_url, map_body = responses[('WMS', 'GetMap')]
    if not map_body.startswith(b'\x89PNG\r\n\x1a\n'):
        raise RuntimeError('GetMap did not return a PNG')
    features = responses[('WFS', 'GetFeature')][1]
    collection = json.loads(features)
    if collection.get('type') != 'FeatureCollection':
        raise RuntimeError('GetFeature did not return a FeatureCollection')
    ids = [int(f['properties']['location_id']) for f in collection['features']]
    wfs_hash = result_hash(ids)  # Rejects duplicates rather than hiding them.
    canonical = ''.join(f'{len(str(i).encode("utf-8"))}:{i}\n' for i in sorted(ids)).encode('utf-8')
    if canonical != reference:
        raise RuntimeError('WFS identities differ from the saved SQL selection')

    runs = []
    for attempt in (1, 2):
        started = time.perf_counter()
        with urllib.request.urlopen(map_url, timeout=30) as response:
            body = response.read()
            elapsed = time.perf_counter() - started
            status, headers = response.status, dict(response.headers)
        if status != 200 or not body.startswith(b'\x89PNG\r\n\x1a\n'):
            raise RuntimeError('Repeated WMS request failed')
        runs.append({'request_number': attempt, 'elapsed_seconds': elapsed,
                     'status': status, 'bytes': len(body), 'headers': headers})

    output = args.output
    output.mkdir(parents=True, exist_ok=True)
    for service in ('WMS', 'WFS'):
        (output / f'{service.lower()}-capabilities.xml').write_bytes(responses[(service, 'GetCapabilities')][1])
    (output / 'map.png').write_bytes(map_body)
    (output / 'features.geojson').write_bytes(features)
    (output / 'wfs-hash-input-lf.txt').write_bytes(canonical)
    def save_json(name, data):
        (output / name).write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')
    save_json('identity-check.json', {
        'sql_count': len(sql_ids), 'wfs_count': len(ids), 'duplicate_ids': 0,
        'sql_sha256': sql_hash, 'wfs_sha256': wfs_hash, 'same_ids_as_exercise_3': True,
        'pagination': f'All {len(sql_ids)} SQL identities returned in one response; no missing pages.',
    })
    save_json('wms-times-and-headers.json', {
        'url': map_url, 'measurement': 'Python urllib on the Windows host; includes response download',
        'earlier_wms_requests': 'This script requested the map before the two measured repetitions.',
        'runs': runs,
        'interpretation': 'Two timings cannot identify a cache layer. HTTP no-store does not disable database or OS caches.',
    })
    print(f'Saved part 4 evidence: {len(ids)} unique objects; SQL/WFS SHA-256 {wfs_hash}.')
    print('Repeated WMS times (seconds):', [round(run['elapsed_seconds'], 3) for run in runs])


if __name__ == '__main__':
    main()

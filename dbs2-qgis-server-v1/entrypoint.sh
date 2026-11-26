#!/bin/bash
set -euo pipefail

children=()
cleanup() {
    trap - TERM INT
    if ((${#children[@]})); then
        kill "${children[@]}" 2>/dev/null || true
        wait "${children[@]}" 2>/dev/null || true
    fi
}
trap 'cleanup; exit 0' TERM INT
trap cleanup EXIT

/usr/bin/python3 /opt/dbs2/configure_pg_service.py

# Track child PIDs directly: pidof cannot reliably match emulated x86 processes.
/usr/bin/Xvfb :99 -ac -screen 0 1280x1024x16 +extension GLX +render -noreset &
children+=("$!")
for attempt in {1..100}; do
    [[ -S /tmp/.X11-unix/X99 ]] && break
    kill -0 "${children[0]}" 2>/dev/null || exit 1
    sleep 0.1
done
[[ -S /tmp/.X11-unix/X99 ]] || exit 1

spawn-fcgi -n -u www-data -g www-data -d /var/lib/qgis -p 9993 -- \
    /usr/lib/cgi-bin/qgis_mapserv.fcgi &
children+=("$!")
nginx -g 'daemon off;' &
children+=("$!")

wait -n "${children[@]}"
# Any unexpected service exit must stop the container rather than leave half a server.
exit 1

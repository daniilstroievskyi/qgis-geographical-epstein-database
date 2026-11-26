ARG QGIS_BASE=qgis/qgis-server@sha256:fe17f02a5ae1c42e1890504afbc4996b834fb66f375d62d31679e35e03bdf3f4
FROM ${QGIS_BASE}

LABEL org.opencontainers.image.title="DBS2 local QGIS Server" \
      org.opencontainers.image.description="Local WMS/WFS server for DBS2 C2 and Z2" \
      org.opencontainers.image.version="1.0"

COPY nginx.conf /etc/nginx/nginx.conf
COPY fastcgi-dbs2.conf /etc/nginx/fastcgi-dbs2.conf
COPY create_demo.py /opt/dbs2/create_demo.py
COPY check_server.py /opt/dbs2/check_server.py
COPY configure_pg_service.py /opt/dbs2/configure_pg_service.py
COPY entrypoint.sh /opt/dbs2/entrypoint.sh
RUN mkdir -p /opt/dbs2/demo /projects /data && \
    QT_QPA_PLATFORM=offscreen /usr/bin/python3 /opt/dbs2/create_demo.py && \
    chmod -R a+rX /opt/dbs2

ENV QGIS_SERVER_LOG_STDERR=1 \
    QGIS_SERVER_LOG_LEVEL=0 \
    QGIS_SERVER_FORCE_READONLY_LAYERS=1 \
    QGIS_SERVER_IGNORE_BAD_LAYERS=0 \
    QGIS_SERVER_PARALLEL_RENDERING=0 \
    QGIS_SERVER_MAX_THREADS=2 \
    PGSERVICEFILE=/config/pg_service.conf

HEALTHCHECK --interval=15s --timeout=10s --start-period=30s --retries=3 \
    CMD /usr/bin/python3 /opt/dbs2/check_server.py --base-url http://127.0.0.1/demo/ --capabilities-only

ENTRYPOINT ["/bin/bash", "/opt/dbs2/entrypoint.sh"]
CMD []

FROM python:3.11-slim-trixie AS builder

ENV LC_HOME=/opt/local_converters \
    VIRTUAL_ENV=/opt/local_converters/venv \
    PATH=/opt/local_converters/venv/bin:$PATH \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY src/requirements.txt /requirements.txt

RUN python -m venv "$VIRTUAL_ENV" && \
    "$VIRTUAL_ENV/bin/python" -m pip install --upgrade pip setuptools wheel && \
    "$VIRTUAL_ENV/bin/python" -m pip install -r /requirements.txt && \
    # the packaging tools are not needed to run the converters
    "$VIRTUAL_ENV/bin/python" -m pip uninstall -y pip setuptools wheel


FROM python:3.11-slim-trixie AS runtime

ENV LC_HOME=/opt/local_converters \
    VIRTUAL_ENV=/opt/local_converters/venv \
    PATH=/opt/local_converters/venv/bin:$PATH \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PORT=5000 \
    WORKERS=2 \
    TIMEOUT=300

RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get upgrade -y && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates \
    default-jre-headless \
    gawk \
    gdal-bin \
    graphviz \
    netcat-openbsd \
    p7zip-full \
    poppler-utils \
    unzip \
    unar \
    xsltproc \
    && rm -rf /var/lib/apt/lists/* && \
    # the converters run from the venv: the packaging tools of the base
    # python are not needed
    python -m pip uninstall -y pip setuptools wheel && \
    rm -f /usr/local/lib/python3.11/ensurepip/_bundled/*.whl

COPY --from=builder "$VIRTUAL_ENV" "$VIRTUAL_ENV"
COPY src/docker-setup.sh /docker-setup.sh

RUN groupadd -g 1000 zope-www && \
    useradd -g 1000 -u 1000 -m -s /bin/bash zope-www && \
    mkdir -p "$LC_HOME/var" && \
    chmod +x /docker-setup.sh && \
    chown -R 1000:1000 "$LC_HOME"

WORKDIR /opt/local_converters/venv/lib/python3.11/site-packages/Products/reportek.converters

USER zope-www

HEALTHCHECK --interval=3m --timeout=5s --start-period=30s \
    CMD nc -z -w5 127.0.0.1 ${PORT} || exit 1

EXPOSE 5000
VOLUME $LC_HOME/var/

ENTRYPOINT ["/docker-setup.sh"]
CMD []

FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app

COPY requirements.txt /tmp/requirements.txt
RUN python -m pip install --no-cache-dir pip==26.3 \
    && python -m pip install --no-cache-dir -r /tmp/requirements.txt
COPY *.py /app/BackendNext/
COPY vault_web /app/BackendNext/vault_web/
COPY privacy_web /app/BackendNext/privacy_web/
COPY doctor_osm_india.json doctor_published_sources.json pharmacy_osm_india.json /app/BackendNext/
RUN install -d -m 0700 -o 65532 -g 65532 /var/lib/mediroutine-vault
ENV MEDIROUTINE_VAULT_DIR=/var/lib/mediroutine-vault
VOLUME /var/lib/mediroutine-vault

USER 65532:65532
EXPOSE 8100
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8100/health', timeout=3).close()"]
CMD ["uvicorn", "BackendNext.app:create_app", "--factory", "--host", "0.0.0.0", "--port", "8100", "--no-access-log", "--ws-max-size", "65536", "--ws-max-queue", "16"]

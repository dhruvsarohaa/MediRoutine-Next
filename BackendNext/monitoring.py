"""Record service health and API volume using fixed labels and status codes."""

import json
from datetime import datetime, timezone
from logging import LogRecord
from logging.handlers import RotatingFileHandler
from pathlib import Path
import time

import httpx


AI_PATHS = frozenset({'/ai/agent', '/ai/chat', '/ai/prescription', '/ai/transcribe'})
PROVIDERS = {
    'api.anthropic.com': 'anthropic',
    'generativelanguage.googleapis.com': 'gemini',
    'places.googleapis.com': 'google_places',
}


class Journal:
    def __init__(self, path: Path):
        self._handler = RotatingFileHandler(
            path, maxBytes=2 * 1024 * 1024, backupCount=6, encoding='utf-8', delay=True,
        )

    def write(self, **fields):
        fields['at'] = datetime.now(timezone.utc).isoformat(timespec='seconds')
        line = json.dumps(fields, separators=(',', ':'))
        self._handler.handle(LogRecord('mediroutine.monitoring', 20, '', 0, line, (), None))

    def close(self):
        self._handler.close()

    async def provider_attempt(self, request: httpx.Request):
        if provider := PROVIDERS.get(request.url.host):
            self.write(kind='provider_attempt', name=provider)

    async def provider_result(self, response: httpx.Response):
        if provider := PROVIDERS.get(response.request.url.host):
            self.write(kind='provider_result', name=provider, status=response.status_code)


async def probe_readiness(journal, client, name, base_url):
    start = time.monotonic()
    status = 0
    ready = False
    try:
        response = await client.get(f'{base_url.rstrip("/")}/ready', params={'probe': time.time_ns()},
                                    headers={'Cache-Control': 'no-cache'})
        status = response.status_code
        ready = status == 200 and response.json().get('status') == 'ready'
    except (httpx.RequestError, ValueError, AttributeError):
        pass
    journal.write(kind='readiness', name=name, status=status, ok=ready,
                  ms=round((time.monotonic() - start) * 1000))
    return ready

from collections import deque
from math import asin, cos, radians, sin, sqrt
from time import monotonic

import httpx
from pydantic import BaseModel, Field

from .errors import ServiceError


EARTH_RADIUS_KM = 6371


def distance_km(a, b, c, d):
    x, y, u, v = map(radians, (a, b, c, d))
    h = sin((u - x) / 2) ** 2 + cos(x) * cos(u) * sin((v - y) / 2) ** 2
    return 2 * EARTH_RADIUS_KM * asin(sqrt(min(1, max(0, h))))


class Coordinates(BaseModel):
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)


class DirectoryRateLimit:
    def __init__(self, *, per_actor=12, message='Please wait a minute before searching again.'):
        self._requests = deque()
        self._per_actor = per_actor
        self._message = message

    def throttle(self, actor):
        now = monotonic()
        while self._requests and self._requests[0][0] <= now - 60:
            self._requests.popleft()
        if len(self._requests) >= 100 or sum(1 for _, owner in self._requests if owner == actor) >= self._per_actor:
            raise ServiceError(429, self._message, retry_after=60)
        self._requests.append((now, actor))


class PlacesClient(DirectoryRateLimit):
    def __init__(self, client: httpx.AsyncClient, key: str | None, directory: str):
        super().__init__()
        self._client = client
        self._key = key
        self._directory = directory

    async def request(self, method, path, fields, *, timeout=12, **args):
        if not self._key:
            raise ServiceError(503, f'The live {self._directory} is not configured. You can open nearby results in Maps.')
        try:
            reply = await self._client.request(
                method, 'https://places.googleapis.com/v1/places' + path, timeout=timeout,
                headers={'X-Goog-Api-Key': self._key, 'X-Goog-FieldMask': fields}, **args,
            )
            if reply.status_code == 404:
                raise ServiceError(404, 'This listing is no longer available.')
            if reply.status_code in {401, 403, 429}:
                raise ServiceError(503, 'Google Maps is temporarily unavailable. Try again later.')
            reply.raise_for_status()
            result = reply.json()
            if not isinstance(result, dict):
                raise ValueError('Wrong response format')
            return result
        except (httpx.HTTPError, ValueError) as error:
            raise ServiceError(502, f'Could not reach the live {self._directory}.') from error

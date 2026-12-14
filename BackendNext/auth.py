import asyncio
import re
import time

import httpx
from google.auth import exceptions, jwt

from .errors import ServiceError


FIREBASE_CERTS_URL = "https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com"


class FirebaseAuth:
    def __init__(self, client: httpx.AsyncClient, project: str | None):
        self._client = client
        self._project = project
        self._certs: dict[str, str] = {}
        self._expires_at = 0.0
        self._refresh = asyncio.Lock()

    async def _certificates(self) -> dict[str, str]:
        async with self._refresh:
            if time.monotonic() < self._expires_at:
                return self._certs
            try:
                async with asyncio.timeout(5):
                    response = await self._client.get(FIREBASE_CERTS_URL)
                response.raise_for_status()
                certs = response.json()
                if not isinstance(certs, dict) or not certs or not all(
                    isinstance(cert, str) and cert.startswith("-----BEGIN CERTIFICATE-----")
                    for cert in certs.values()
                ):
                    raise ValueError("Invalid certificate response")
            except (TimeoutError, httpx.HTTPError, ValueError) as error:
                raise ServiceError(503, "Sign-in verification is temporarily unavailable.") from error

            max_age = re.search(r"(?:^|,)\s*max-age=(\d+)", response.headers.get("Cache-Control", ""), re.I)
            age = response.headers.get("Age", "0")
            ttl = int(max_age[1]) if max_age else 0
            self._expires_at = time.monotonic() + max(0, ttl - int(age if age.isdecimal() else "0"))
            self._certs = certs
            return certs

    async def require(self, authorization: str) -> str:
        if not self._project:
            raise ServiceError(503, "Firebase sign-in is not configured.")
        scheme, _, token = authorization.partition(" ")
        if scheme.lower() != "bearer" or len(token) > 8192 or not re.fullmatch(
            r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", token
        ):
            raise ServiceError(401, "Sign-in required.")

        try:
            header = jwt.decode_header(token)
            if header.get("alg") != "RS256" or not isinstance(header.get("kid"), str):
                raise ValueError("Invalid token header")
            claims = jwt.decode(token, certs=await self._certificates(), audience=self._project)
            subject = claims.get("sub")
            if (
                claims.get("iss") != f"https://securetoken.google.com/{self._project}"
                or not isinstance(subject, str)
                or not 0 < len(subject) <= 128
            ):
                raise ValueError("Invalid identity claims")
        except (exceptions.GoogleAuthError, ValueError, TypeError, AttributeError) as error:
            raise ServiceError(401, "Sign-in not accepted.") from error
        return subject

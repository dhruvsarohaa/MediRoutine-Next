"""Gemini HTTP transport with bounded, quota-aware key failover."""

from __future__ import annotations

import asyncio
import math
import time
from typing import Any
from urllib.parse import quote

import httpx

from .errors import ServiceError

_API = "https://generativelanguage.googleapis.com/v1beta"
_ATTEMPT_TIMEOUT = 15.0
_REQUEST_DEADLINE = 40.0
_DEFAULT_COOLDOWN = 600
_KEY_FAILURES = {401, 403, 429}
_UNAVAILABLE = "Gemini is temporarily unavailable. Please try again."


def _cooldown(seconds: str | None) -> int:
    try:
        return max(1, min(int(seconds or ""), _DEFAULT_COOLDOWN))
    except ValueError:
        return _DEFAULT_COOLDOWN


def _key_rejected(response: httpx.Response) -> bool:
    if response.status_code in _KEY_FAILURES:
        return True
    if response.status_code != 400:
        return False
    try:
        error = response.json()["error"]
        return any(
            item.get("reason") == "API_KEY_INVALID"
            for item in error.get("details") or []
            if isinstance(item, dict)
        )
    except (ValueError, KeyError, TypeError, AttributeError):
        return False


class GeminiClient:
    """Use the same credentials and HTTP connection pool for all voice routes."""

    def __init__(self, client: httpx.AsyncClient, *, keys: tuple[str, ...], model: str):
        self._client = client
        self._keys = tuple(dict.fromkeys(keys))
        self._model = model.removeprefix("models/")
        self._blocked_until: dict[int, float] = {}

    async def generate(self, payload: dict[str, Any]) -> str:
        model = quote(self._model, safe="")
        data = await self._post(f"/models/{model}:generateContent", payload)
        try:
            parts = data["candidates"][0]["content"]["parts"]
        except (IndexError, KeyError, TypeError):
            raise ServiceError(502, "Gemini returned an invalid response.") from None
        if not isinstance(parts, list):
            raise ServiceError(502, "Gemini returned an invalid response.")
        text = "".join(
            part["text"]
            for part in parts
            if isinstance(part, dict)
            and not part.get("thought")
            and isinstance(part.get("text"), str)
        ).strip()
        if not text:
            raise ServiceError(502, "Gemini returned an empty response.")
        return text

    async def complete(self, payload: dict[str, Any]) -> dict[str, Any]:
        data = await self._post(
            "/openai/chat/completions", {**payload, "model": self._model}, openai=True
        )
        try:
            message = data["choices"][0]["message"]
        except (IndexError, KeyError, TypeError):
            raise ServiceError(502, "Gemini returned an invalid response.") from None
        if not isinstance(message, dict):
            raise ServiceError(502, "Gemini returned an invalid response.")
        return message

    async def _post(
        self, path: str, payload: dict[str, Any], *, openai: bool = False
    ) -> dict[str, Any]:
        if not self._keys:
            raise ServiceError(503, "No Gemini API key is configured.")
        try:
            async with asyncio.timeout(_REQUEST_DEADLINE):
                for index, key in enumerate(self._keys):
                    if self._blocked_until.get(index, 0) > time.monotonic():
                        continue
                    headers = (
                        {"Authorization": f"Bearer {key}"}
                        if openai
                        else {"x-goog-api-key": key}
                    )
                    response = await self._client.post(
                        _API + path, headers=headers, json=payload, timeout=_ATTEMPT_TIMEOUT
                    )
                    if response.is_success:
                        return self._object(response)
                    if not _key_rejected(response):
                        raise ServiceError(502, _UNAVAILABLE)
                    self._blocked_until[index] = time.monotonic() + _cooldown(
                        response.headers.get("Retry-After")
                    )
        except (TimeoutError, httpx.TimeoutException):
            raise ServiceError(504, "Gemini took too long to respond. Please try again.") from None
        except httpx.RequestError:
            raise ServiceError(502, _UNAVAILABLE) from None
        wait = max(1, math.ceil(min(self._blocked_until.values()) - time.monotonic()))
        raise ServiceError(503, _UNAVAILABLE, retry_after=wait)

    @staticmethod
    def _object(response: httpx.Response) -> dict[str, Any]:
        try:
            data = response.json()
        except ValueError:
            raise ServiceError(502, "Gemini returned an invalid response.") from None
        if not isinstance(data, dict):
            raise ServiceError(502, "Gemini returned an invalid response.")
        return data

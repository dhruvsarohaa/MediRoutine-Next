"""Claude transport for the existing Ask Voice agent contract."""

from itertools import groupby
import json
from typing import Any

import httpx

from .errors import ServiceError


def _messages(history: list[dict[str, Any]]) -> list[dict[str, Any]]:
    messages = []
    for role, group in groupby(history, key=lambda message: message["role"]):
        if role == "tool":
            results = []
            for message in group:
                if not message.get("tool_call_id"):
                    raise ServiceError(422, "The app did not identify the completed voice tool call.")
                results.append({
                    "type": "tool_result",
                    "tool_use_id": message["tool_call_id"],
                    "content": message.get("content") or "",
                })
            messages.append({"role": "user", "content": results})
            continue
        for message in group:
            parts = []
            if text := message.get("content"):
                parts.append({"type": "text", "text": text})
            for call in message.get("tool_calls") or []:
                function = call.get("function")
                if not isinstance(function, dict) or not call.get("id") or not function.get("name"):
                    raise ServiceError(422, "The app did not return a complete voice tool call.")
                arguments = function.get("arguments", "{}")
                if isinstance(arguments, str):
                    try:
                        arguments = json.loads(arguments)
                    except ValueError:
                        arguments = None
                if not isinstance(arguments, dict):
                    raise ServiceError(422, "The app did not return valid voice tool arguments.")
                parts.append({
                    "type": "tool_use", "id": call["id"],
                    "name": function["name"], "input": arguments,
                })
            if parts:
                messages.append({"role": role, "content": parts})
    return messages


class ClaudeVoiceAgent:
    def __init__(self, client: httpx.AsyncClient, *, api_key: str):
        self._client = client
        self._api_key = api_key

    async def complete(
        self, system: str, history: list[dict[str, Any]], tools: list[dict[str, Any]],
    ) -> dict[str, Any]:
        try:
            response = await self._client.post(
                "https://api.anthropic.com/v1/messages",
                headers={"x-api-key": self._api_key, "anthropic-version": "2023-06-01"},
                json={
                    "model": "claude-haiku-5-5",
                    "max_tokens": 1024,
                    "output_config": {"effort": "low"},
                    "thinking": {"type": "disabled"},
                    "system": system,
                    "messages": _messages(history),
                    "tools": [{
                        "name": tool["function"]["name"],
                        "description": tool["function"]["description"],
                        "input_schema": tool["function"]["parameters"],
                    } for tool in tools],
                },
                timeout=12,
            )
        except httpx.TimeoutException:
            raise ServiceError(504, "Claude took too long to respond. Please try again.") from None
        except httpx.RequestError:
            raise ServiceError(502, "Could not reach Claude. Please try again.") from None
        if not response.is_success:
            raise ServiceError(502, "Claude is temporarily unavailable. Please try again.")
        try:
            body = response.json()
            parts = body["content"]
            if body.get("stop_reason") not in {"end_turn", "tool_use"} or not isinstance(parts, list):
                raise ValueError
            return {
                "content": " ".join(part["text"] for part in parts if part.get("type") == "text"),
                "tool_calls": [{
                    "id": part["id"],
                    "type": "function",
                    "function": {"name": part["name"], "arguments": part["input"]},
                } for part in parts if part.get("type") == "tool_use"],
            }
        except (AttributeError, KeyError, TypeError, ValueError):
            raise ServiceError(502, "Claude returned an incomplete voice response.") from None

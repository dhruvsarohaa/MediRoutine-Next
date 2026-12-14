"""Relay one authenticated microphone recording to Gemini Live transcription."""

import asyncio
import base64
import json
import time
import unicodedata

from fastapi import WebSocket, WebSocketDisconnect
from websockets.asyncio.client import connect
from websockets.exceptions import WebSocketException


_URL = (
    "wss://generativelanguage.googleapis.com/ws/"
    "google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
)
_MODEL = "models/gemini-3.5-transcribe-live"
_MAX_AUDIO = 46 * 32_000  # 16 kHz, mono, signed 16-bit PCM
_MAX_CHUNK = 32_000


async def _send(upstream, **payload):
    await upstream.send(json.dumps(payload, separators=(",", ":")))


async def _forward_audio(websocket, upstream, ended):
    await _send(upstream, realtimeInput={"activityStart": {}})
    size = 0
    while True:
        packet = await websocket.receive()
        if packet["type"] == "websocket.disconnect":
            raise WebSocketDisconnect(packet.get("code", 1000))
        if packet.get("text") == "end" and size:
            ended.set()
            await _send(upstream, realtimeInput={"activityEnd": {}})
            return
        chunk = packet.get("bytes")
        if not chunk or len(chunk) > _MAX_CHUNK or len(chunk) % 2:
            raise ValueError("Invalid audio chunk")
        size += len(chunk)
        if size > _MAX_AUDIO:
            raise ValueError("Recording exceeded the audio limit")
        await _send(upstream, realtimeInput={"audio": {
            "mimeType": "audio/pcm;rate=16000",
            "data": base64.b64encode(chunk).decode("ascii"),
        }})


async def _final_text(upstream, ended):
    segments = []
    interim = ""
    async for event in upstream:
        content = json.loads(event).get("serverContent") or {}
        partial = (content.get("interimInputTranscription") or {}).get("text")
        if partial:
            interim = partial
        segment = (content.get("inputTranscription") or {}).get("text")
        if segment:
            # Certain inputs have returned a generated answer as the final
            # transcript. Require literal agreement with the speech hypothesis
            # before treating the final text as a user command.
            if not interim or _spoken_characters(segment) != _spoken_characters(interim):
                return ""
            segments.append(segment)
            interim = ""
        if ended.is_set() and (content.get("generationComplete") or content.get("turnComplete")):
            return " ".join(part.strip() for part in segments if part.strip())
    return ""


def _spoken_characters(text):
    return "".join(
        char for char in unicodedata.normalize("NFKC", text).casefold()
        if unicodedata.category(char)[0] in "LMN"
    )


async def transcribe_socket(websocket: WebSocket, *, keys, journal):
    if not keys:
        await websocket.close(code=1013)
        return
    await websocket.accept()
    started = time.monotonic()
    status = 502
    try:
        async with asyncio.timeout(52), connect(
            _URL, additional_headers={"x-goog-api-key": keys[0]}, proxy=None,
            open_timeout=4, close_timeout=0.5, max_size=128 * 1024,
        ) as upstream:
            await _send(upstream, setup={
                "model": _MODEL,
                "generationConfig": {"responseModalities": ["TEXT"]},
                "inputAudioTranscription": {"languageCodes": [], "mode": "VERBATIM"},
                "realtimeInputConfig": {"automaticActivityDetection": {"disabled": True}},
            })
            ready = json.loads(await asyncio.wait_for(upstream.recv(), timeout=4))
            if "setupComplete" not in ready:
                raise ValueError("Live transcription setup incomplete")
            ended = asyncio.Event()
            send = asyncio.create_task(_forward_audio(websocket, upstream, ended))
            receive = asyncio.create_task(_final_text(upstream, ended))
            try:
                await asyncio.wait((send, receive), return_when=asyncio.FIRST_COMPLETED)
                if receive.done() and not ended.is_set():
                    raise ValueError("Transcription ended before the recording")
                await send
                text = await asyncio.wait_for(receive, timeout=2)
            finally:
                for task in (send, receive):
                    if not task.done():
                        task.cancel()
                await asyncio.gather(send, receive, return_exceptions=True)
            if not text or len(text) > 12_000:
                raise ValueError("No usable final transcript")
            await websocket.send_json({"text": text})
            status = 200
            await websocket.close()
    except WebSocketDisconnect:
        status = 499
    except (TimeoutError, OSError, ValueError, WebSocketException):
        try:
            await websocket.close(code=1013)
        except (RuntimeError, WebSocketDisconnect):
            pass
    finally:
        if journal:
            journal.write(
                kind="api", name="/ai/transcribe/live", status=status,
                ms=round((time.monotonic() - started) * 1000),
            )

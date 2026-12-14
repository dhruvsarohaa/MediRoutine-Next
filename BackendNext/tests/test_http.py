import base64
import json
from datetime import datetime, timedelta, timezone
from io import BytesIO
from random import Random
import time
import wave

import httpx
import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import NameOID
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect
from google.auth import crypt, jwt
from PIL import Image

from BackendNext.app import create_app
from BackendNext.settings import Settings


PROJECT = "mediroutine-http-test"
KEY_ID = "synthetic-jwt-signing-key"
CERTS_URL = "https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com"
GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent"
AGENT_URL = "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
CLAUDE_URL = "https://api.anthropic.com/v1/messages"
GEMINI_KEY = "synthetic-gemini-test-key"
CLAUDE_KEY = "synthetic-claude-test-key"
QUESTION = "Describe this synthetic fixture."
AI_PATHS = ("/ai/chat", "/ai/agent", "/ai/transcribe", "/ai/prescription")


@pytest.fixture(scope="module")
def firebase_identity():
    key = rsa.generate_private_key(public_exponent=65_537, key_size=2048)
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "MediRoutine HTTP test")])
    now = datetime.now(timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(name)
        .issuer_name(name)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - timedelta(minutes=1))
        .not_valid_after(now + timedelta(minutes=10))
        .sign(key, hashes.SHA256())
    )
    signer = crypt.RSASigner.from_string(
        key.private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption(),
        ),
        key_id=KEY_ID,
    )

    def token(**claim_overrides):
        timestamp = int(time.time())
        claims = {
            "iss": f"https://securetoken.google.com/{PROJECT}",
            "aud": PROJECT,
            "sub": "synthetic-user",
            "iat": timestamp,
            "exp": timestamp + 300,
            **claim_overrides,
        }
        return jwt.encode(signer, claims).decode("ascii")

    return cert.public_bytes(serialization.Encoding.PEM).decode("ascii"), token


@pytest.fixture(scope="module")
def payloads():
    audio = BytesIO()
    with wave.open(audio, "wb") as wav:
        wav.setparams((1, 2, 16_000, 0, "NONE", "not compressed"))
        wav.writeframes(b"\x00\x00" * 1_600)

    image = BytesIO()
    picture = Image.frombytes("RGB", (32, 32), Random(7).randbytes(32 * 32 * 3))
    picture.save(image, format="PNG")
    return {
        "/ai/chat": {"question": QUESTION, "history": [], "language_code": "en-IN"},
        "/ai/agent": {"messages": [{"role": "user", "content": QUESTION}], "language_code": "en-IN"},
        "/ai/transcribe": {"audio_base64": base64.b64encode(audio.getvalue()).decode("ascii"), "mime_type": "audio/wav"},
        "/ai/prescription": {"image_base64": base64.b64encode(image.getvalue()).decode("ascii"), "mime_type": "image/png"},
    }


def unexpected_upstream(request):
    raise AssertionError(f"Unexpected upstream call: {request.method} {request.url.host}{request.url.path}")


def client(settings, handler=unexpected_upstream):
    return TestClient(create_app(settings, transport=httpx.MockTransport(handler)))


def signed_headers(token):
    return {"Authorization": f"Bearer {token}"}


def test_live_transcription_rejects_an_unsigned_connection(monkeypatch):
    from BackendNext import live_transcription

    monkeypatch.setattr(live_transcription, "connect", lambda *a, **kw: pytest.fail("Provider opened"))
    with client(Settings(firebase_project=PROJECT, gemini_api_keys=(GEMINI_KEY,))) as api:
        with pytest.raises(WebSocketDisconnect) as error, api.websocket_connect("/ai/transcribe/live"):
            pass
    assert error.value.code == 1008


@pytest.mark.parametrize("final", ["Final transcript.", "Generated reply."])
def test_live_transcription_relays_pcm_and_requires_literal_transcripts(firebase_identity, monkeypatch, final):
    import asyncio
    from BackendNext import live_transcription

    audio = b"\x00\x18" * 160
    frames = []

    class FakeProvider:
        def __init__(self):
            self.ended = asyncio.Event()

        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            pass

        async def recv(self):
            return json.dumps({"setupComplete": {}})

        async def send(self, value):
            packet = json.loads(value)
            frames.append(packet)
            if packet.get("realtimeInput") == {"activityEnd": {}}:
                self.ended.set()

        async def __aiter__(self):
            yield json.dumps({"serverContent": {"interimInputTranscription": {"text": "final transcript"}}})
            await self.ended.wait()
            yield json.dumps({"serverContent": {"inputTranscription": {"text": final}}})
            yield json.dumps({"serverContent": {"generationComplete": True}})

    monkeypatch.setattr(live_transcription, "connect", lambda *a, **kw: FakeProvider())
    headers = signed_headers(firebase_identity[1]())
    settings = Settings(firebase_project=PROJECT, gemini_api_keys=(GEMINI_KEY,))
    with client(settings, firebase_transport(firebase_identity)) as api:
        with api.websocket_connect("/ai/transcribe/live", headers=headers) as socket:
            socket.send_bytes(audio)
            socket.send_text("end")
            if final == "Final transcript.":
                assert socket.receive_json() == {"text": final}
            else:
                with pytest.raises(WebSocketDisconnect) as error:
                    socket.receive_json()
                assert error.value.code == 1013
    assert frames[0]["setup"]["inputAudioTranscription"] == {"languageCodes": [], "mode": "VERBATIM"}
    assert frames[1] == {"realtimeInput": {"activityStart": {}}}
    assert frames[2] == {"realtimeInput": {"audio": {
        "mimeType": "audio/pcm;rate=16000", "data": base64.b64encode(audio).decode(),
    }}}
    assert frames[3] == {"realtimeInput": {"activityEnd": {}}}


def firebase_transport(identity, provider=unexpected_upstream):
    certificate, _ = identity

    def handler(request):
        if str(request.url) == CERTS_URL:
            assert request.method == "GET"
            assert "Authorization" not in request.headers
            return httpx.Response(200, json={KEY_ID: certificate}, headers={"Cache-Control": "max-age=120"})
        return provider(request)

    return handler


@pytest.mark.parametrize(
    ("settings", "capabilities", "status"),
    [
        (Settings(), {"firebase": False, "voice": False, "prescription": False}, 503),
        (
            Settings(firebase_project=PROJECT, gemini_api_keys=(GEMINI_KEY,)),
            {"firebase": True, "voice": True, "prescription": False},
            503,
        ),
        (
            Settings(firebase_project=PROJECT, gemini_api_keys=(GEMINI_KEY,), anthropic_api_key=CLAUDE_KEY),
            {"firebase": True, "voice": True, "prescription": True},
            200,
        ),
    ],
)
def test_public_health_and_readiness_make_no_vendor_calls(settings, capabilities, status):
    with client(settings) as api:
        health = api.get("/health")
        ready = api.get("/ready")
    assert health.status_code == 200
    assert health.json() == {
        "status": "ok",
        "graph_db": "disabled",
        "llm_model": settings.gemini_voice_model,
    }
    assert ready.status_code == status
    assert ready.json()["capabilities"] == capabilities
    assert GEMINI_KEY not in ready.text
    assert CLAUDE_KEY not in ready.text


@pytest.mark.parametrize("path", AI_PATHS)
def test_ai_fails_closed_when_firebase_is_unconfigured(path, payloads):
    with client(Settings(anthropic_api_key=CLAUDE_KEY, gemini_api_keys=(GEMINI_KEY,))) as api:
        response = api.post(path, json=payloads[path])
    assert response.status_code == 503
    assert response.json() == {"detail": "Firebase sign-in is not configured."}


@pytest.mark.parametrize("path", AI_PATHS)
def test_missing_bearer_is_rejected_before_providers(path, payloads):
    with client(Settings(firebase_project=PROJECT)) as api:
        response = api.post(path, json=payloads[path])
    assert response.status_code == 401
    assert response.headers["www-authenticate"] == "Bearer"


@pytest.mark.parametrize(
    "claims",
    [
        {"aud": "other-project"},
        {"iss": "https://securetoken.google.com/other-project"},
        {"sub": ""},
        {"iat": 1, "exp": 2},
    ],
)
def test_wrong_firebase_claims_are_rejected(firebase_identity, claims, payloads):
    _, token = firebase_identity
    with client(Settings(firebase_project=PROJECT), firebase_transport(firebase_identity)) as api:
        response = api.post("/ai/chat", json=payloads["/ai/chat"], headers=signed_headers(token(**claims)))
    assert response.status_code == 401
    assert response.json() == {"detail": "Sign-in not accepted."}


def test_invalid_signature_is_rejected(firebase_identity, payloads):
    _, token = firebase_identity
    header, claims, signature = token().split(".")
    invalid = f"{header}.{claims}.{'A' * len(signature)}"
    with client(Settings(firebase_project=PROJECT), firebase_transport(firebase_identity)) as api:
        response = api.post("/ai/chat", json=payloads["/ai/chat"], headers=signed_headers(invalid))
    assert response.status_code == 401


@pytest.mark.parametrize("path", AI_PATHS)
def test_signed_routes_report_unconfigured_providers(path, firebase_identity, payloads):
    _, token = firebase_identity
    with client(Settings(firebase_project=PROJECT), firebase_transport(firebase_identity)) as api:
        response = api.post(path, json=payloads[path], headers=signed_headers(token()))
    assert response.status_code == 503
    assert isinstance(response.json()["detail"], str)


def test_local_browser_can_read_preflight_and_auth_error(payloads):
    origin = "http://localhost:5173"
    with client(Settings(firebase_project=PROJECT)) as api:
        preflight = api.options("/ai/chat", headers={
            "Origin": origin,
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "Authorization, Content-Type",
        })
        unauthorized = api.post("/ai/chat", json=payloads["/ai/chat"], headers={"Origin": origin})
    assert preflight.status_code == 200
    assert preflight.headers["access-control-allow-origin"] == origin
    assert unauthorized.status_code == 401
    assert unauthorized.headers["access-control-allow-origin"] == origin


def test_signed_flutter_requests_use_the_expected_providers(firebase_identity, payloads):
    _, token = firebase_identity
    reply = {"answer": "Synthetic test answer.", "category": "General Health", "is_emergency": False}
    reading = {
        "is_prescription": True, "legibility": "clear", "doctor_name": "", "clinic": "",
        "date": "", "patient_name": "", "diagnosis": "", "vitals": "", "advice": "",
        "transcript": "Synthetic prescription fixture", "medicines": [], "warnings": [],
    }

    def provider(request):
        endpoint = str(request.url)
        body = json.loads(request.content)
        assert request.method == "POST"
        if endpoint == GEMINI_URL:
            assert request.headers["x-goog-api-key"] == GEMINI_KEY
            parts = body["contents"][-1]["parts"]
            text = json.dumps(reply) if parts[-1].get("text") == QUESTION else "Synthetic transcript."
            return httpx.Response(200, json={"candidates": [{"content": {"parts": [{"text": text}]}}]})
        if endpoint == AGENT_URL:
            assert request.headers["Authorization"] == f"Bearer {GEMINI_KEY}"
            assert body["messages"][-1]["content"] == QUESTION
            return httpx.Response(200, json={"choices": [{"message": {"content": reply["answer"]}}]})
        if endpoint == CLAUDE_URL:
            assert request.headers["x-api-key"] == CLAUDE_KEY
            assert body["messages"][-1]["content"][0]["type"] == "image"
            return httpx.Response(200, json={
                "stop_reason": "end_turn",
                "content": [{"type": "text", "text": json.dumps(reading)}],
            })
        return unexpected_upstream(request)

    settings = Settings(firebase_project=PROJECT, gemini_api_keys=(GEMINI_KEY,), anthropic_api_key=CLAUDE_KEY)
    bearer = signed_headers(token())
    with client(settings, firebase_transport(firebase_identity, provider)) as api:
        responses = {route: api.post(route, json=payloads[route], headers=bearer) for route in AI_PATHS}
    assert all(response.status_code == 200 for response in responses.values())
    assert all(response.headers["cache-control"] == "private, no-store" for response in responses.values())
    assert responses["/ai/chat"].json()["answer"] == reply["answer"]
    assert responses["/ai/agent"].json()["answer"] == reply["answer"]
    assert responses["/ai/transcribe"].json() == {"text": "Synthetic transcript."}
    assert responses["/ai/prescription"].json() == {**reading, "method": "claude"}


def test_validation_and_provider_errors_do_not_disclose_private_inputs(firebase_identity, payloads):
    _, token = firebase_identity
    marker = "synthetic-request-body-that-must-stay-private"

    def provider(request):
        if str(request.url) != CLAUDE_URL:
            return unexpected_upstream(request)
        return httpx.Response(429, headers={"Retry-After": "7"}, json={
            "error": {"message": f"Provider echoed {CLAUDE_KEY}, {marker}, {payloads['/ai/prescription']['image_base64']}"},
        })

    settings = Settings(firebase_project=PROJECT, anthropic_api_key=CLAUDE_KEY)
    bearer = signed_headers(token())
    with client(settings, firebase_transport(firebase_identity, provider)) as api:
        invalid = api.post("/ai/agent", json={"messages": marker}, headers=bearer)
        limited = api.post("/ai/prescription", json=payloads["/ai/prescription"], headers=bearer)
    assert invalid.status_code == 422
    assert all({"loc", "msg", "type"} == detail.keys() for detail in invalid.json()["detail"])
    assert limited.status_code == 429
    assert limited.headers["retry-after"] == "7"
    assert CLAUDE_KEY not in limited.text and marker not in limited.text
    assert payloads["/ai/prescription"]["image_base64"] not in limited.text
    assert marker not in invalid.text


def test_authenticated_requests_have_a_body_limit(firebase_identity):
    _, token = firebase_identity
    settings = Settings(firebase_project=PROJECT)
    headers = {**signed_headers(token()), "Content-Type": "application/json"}
    with client(settings, firebase_transport(firebase_identity, unexpected_upstream)) as api:
        response = api.post("/ai/chat", content=b" " * (512 * 1024 + 1), headers=headers)
    assert response.status_code == 413
    assert response.headers["cache-control"] == "private, no-store"
    assert response.json() == {"detail": "This request is too large."}


def test_prescription_rate_limit_is_per_signed_user(firebase_identity, payloads):
    _, token = firebase_identity
    settings = Settings(firebase_project=PROJECT)
    with client(settings, firebase_transport(firebase_identity, unexpected_upstream)) as api:
        first_user = signed_headers(token())
        path = "/ai/prescription"
        for _ in range(6):
            assert api.post(path, json=payloads[path], headers=first_user).status_code == 503
        limited = api.post(path, json=payloads[path], headers=first_user)
        other_user = api.post(path, json=payloads[path], headers=signed_headers(token(sub="other-synthetic-user")))
    assert limited.status_code == 429
    assert limited.headers["retry-after"] == "60"
    assert other_user.status_code == 503

import asyncio
from contextlib import asynccontextmanager
import logging
import os
from pathlib import Path
import time

import httpx
from fastapi import FastAPI, HTTPException, Request, Response, WebSocket
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from starlette.types import ASGIApp, Receive, Scope, Send

from .auth import FirebaseAuth
from .camps import CampDirectory, router as camps_router
from .claude_voice import ClaudeVoiceAgent
from .doctors import DoctorDirectory, router as doctors_router
from .errors import ServiceError
from .family_invite import FamilyInvites, router as family_invite_router
from .live_transcription import transcribe_socket
from .monitoring import AI_PATHS, Journal
from .pharmacies import PharmacyDirectory, router as pharmacies_router
from .pharmacy_stock import PharmacyStock
from .places import DirectoryRateLimit
from .privacy import router as privacy_router
from .prescription import PrescriptionRequest, PrescriptionResponse, PrescriptionScanner
from .settings import Settings
from .vault import router as vault_router
from .vault_store import VaultStore
from .voice import (
    AgentRequest,
    AgentResponse,
    ChatRequest,
    ChatResponse,
    GeminiVoice,
    TranscribeRequest,
    TranscribeResponse,
)


class RequestBodyLimit:
    """Cap streamed JSON before FastAPI buffers it for validation."""

    _limits = {
        "/ai/agent": 2 * 1024 * 1024,
        "/ai/prescription": 14_500_000,
        "/ai/transcribe": 14_500_000,
    }
    _vault_uploads = frozenset({"/vault/family/save", "/vault/share/upload"})

    def __init__(self, app: ASGIApp):
        self._app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send):
        if scope["type"] != "http" or scope["method"] != "POST":
            await self._app(scope, receive, send)
            return
        path = scope["path"].rstrip("/")
        if path in self._vault_uploads:
            # Vault authenticates first and bounds these attachment streams itself.
            await self._app(scope, receive, send)
            return
        limit = 1024 if path.startswith('/family/invite/') else self._limits.get(path, 512 * 1024)
        size = 0

        async def limited_receive():
            nonlocal size
            message = await receive()
            if message["type"] == "http.request":
                size += len(message.get("body", b""))
                if size > limit:
                    raise HTTPException(
                        413, "This request is too large.", headers={"Cache-Control": "private, no-store"},
                    )
            return message

        await self._app(scope, limited_receive, send)


def _service_error(error: ServiceError) -> JSONResponse:
    headers = {"Cache-Control": "private, no-store"}
    if error.status_code == 401:
        headers["WWW-Authenticate"] = "Bearer"
    if error.retry_after is not None:
        headers["Retry-After"] = str(error.retry_after)
    return JSONResponse({"detail": error.detail}, status_code=error.status_code, headers=headers)


def create_app(
    settings: Settings | None = None, *, transport: httpx.AsyncBaseTransport | None = None,
    vault_directory: Path | None = None, usage_log: Path | None = None,
) -> FastAPI:
    if settings is None and vault_directory is None:
        vault_directory = Path(os.environ.get('MEDIROUTINE_VAULT_DIR') or (Path.home() / '.mediroutine-next-vault'))
    settings = settings if settings is not None else Settings.from_env()
    usage_log = usage_log or os.environ.get('MEDIROUTINE_USAGE_LOG')

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        journal = Journal(Path(usage_log)) if usage_log else None
        app.state.usage = journal
        event_hooks = {'request': [journal.provider_attempt], 'response': [journal.provider_result]} if journal else None
        async with _close_journal(journal), httpx.AsyncClient(
            timeout=httpx.Timeout(20, connect=5),
            limits=httpx.Limits(keepalive_expiry=60),
            transport=transport,
            trust_env=False,
            event_hooks=event_hooks,
        ) as client:
            app.state.auth = FirebaseAuth(client, settings.firebase_project)
            app.state.firebase_project = settings.firebase_project
            app.state.http = client
            app.state.family_invites = FamilyInvites()
            app.state.doctors = DoctorDirectory(client, settings.google_places_api_key, settings.doctor_evidence_file)
            app.state.pharmacies = PharmacyDirectory(client, settings.google_places_api_key)
            app.state.pharmacy_stock = PharmacyStock(client, settings.evitalrx_pharmacies_file)
            app.state.camps = CampDirectory(client, settings.google_places_api_key)
            app.state.vault = await asyncio.to_thread(VaultStore, vault_directory) if vault_directory else None
            app.state.scanner = PrescriptionScanner(
                client, api_key=settings.anthropic_api_key, model=settings.claude_scan_model
            )
            app.state.voice = GeminiVoice(
                client, keys=settings.gemini_api_keys, model=settings.gemini_voice_model,
                claude_agent=ClaudeVoiceAgent(client, api_key=settings.anthropic_api_key)
                if settings.claude_voice_enabled and settings.anthropic_api_key else None,
            )
            app.state.ai_limits = {
                path: DirectoryRateLimit(
                    per_actor=6 if path == "/ai/prescription" else 24,
                    message="Please wait a minute before making another AI request.",
                )
                for path in AI_PATHS | {"/ai/transcribe/live"}
            }
            async with asyncio.TaskGroup() as tasks:
                cleanup = tasks.create_task(_expire_vault_beams(app.state.vault)) if app.state.vault else None
                try:
                    yield
                finally:
                    if cleanup is not None:
                        cleanup.cancel()

    app = FastAPI(
        title="MediRoutine API", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None
    )
    app.include_router(vault_router)
    app.include_router(family_invite_router)
    app.include_router(doctors_router)
    app.include_router(pharmacies_router)
    app.include_router(camps_router)
    app.include_router(privacy_router)

    @app.exception_handler(ServiceError)
    async def service_error(request: Request, error: ServiceError):
        return _service_error(error)

    @app.exception_handler(RequestValidationError)
    async def validation_error(request: Request, error: RequestValidationError):
        details = [{key: issue[key] for key in ("loc", "msg", "type")} for issue in error.errors()]
        return JSONResponse({"detail": details}, status_code=422, headers={"Cache-Control": "private, no-store"})

    app.add_middleware(RequestBodyLimit)

    @app.middleware("http")
    async def protect_ai(request: Request, call_next):
        if request.url.path.startswith(('/vault/', '/doctors/')):
            response = await call_next(request)
            response.headers['Cache-Control'] = 'private, no-store'
            return response
        if not request.url.path.startswith("/ai/") or request.method == "OPTIONS":
            return await call_next(request)
        journal = getattr(request.app.state, 'usage', None)
        path = request.url.path
        start = time.monotonic()
        status = 500
        try:
            try:
                actor = await request.app.state.auth.require(request.headers.get("Authorization", ""))
                if request.method == "POST" and path in AI_PATHS:
                    request.app.state.ai_limits[path].throttle(actor)
            except ServiceError as error:
                status = error.status_code
                return _service_error(error)
            response = await call_next(request)
            response.headers["Cache-Control"] = "private, no-store"
            status = response.status_code
            return response
        finally:
            if journal and path in AI_PATHS and request.method == 'POST':
                journal.write(kind='api', name=path, status=status, ms=round((time.monotonic() - start) * 1000))

    app.add_middleware(
        CORSMiddleware,
        allow_origins=list(settings.cors_origins),
        allow_origin_regex=r"^https?://(?:localhost|127\.0\.0\.1)(?::\d+)?$",
        allow_methods=["GET", "POST"],
        allow_headers=["Authorization", "Content-Type"],
    )

    @app.get("/health")
    async def health():
        return {"status": "ok", "graph_db": "disabled", "llm_model": settings.gemini_voice_model}

    @app.get("/ready")
    async def ready(response: Response):
        capabilities = {
            "firebase": bool(settings.firebase_project),
            "voice": bool(settings.gemini_api_keys),
            "prescription": bool(settings.anthropic_api_key),
        }
        configured = all(capabilities.values())
        response.status_code = 200 if configured else 503
        return {"status": "ready" if configured else "unconfigured", "capabilities": capabilities}

    @app.post("/ai/chat", response_model=ChatResponse)
    async def chat(body: ChatRequest, request: Request):
        return await request.app.state.voice.chat(body)

    @app.post("/ai/agent", response_model=AgentResponse)
    async def agent(body: AgentRequest, request: Request):
        return await request.app.state.voice.agent(body)

    @app.post("/ai/transcribe", response_model=TranscribeResponse, response_model_exclude_none=True)
    async def transcribe(body: TranscribeRequest, request: Request):
        return await request.app.state.voice.transcribe(body)

    @app.websocket("/ai/transcribe/live")
    async def live_transcription(websocket: WebSocket):
        state = websocket.app.state
        try:
            actor = await state.auth.require(websocket.headers.get("Authorization", ""))
            state.ai_limits["/ai/transcribe/live"].throttle(actor)
        except ServiceError:
            await websocket.close(code=1008)
            return
        await transcribe_socket(websocket, keys=settings.gemini_api_keys, journal=state.usage)

    @app.post("/ai/prescription", response_model=PrescriptionResponse)
    async def prescription(body: PrescriptionRequest, request: Request):
        return await request.app.state.scanner.scan(body)

    return app


@asynccontextmanager
async def _close_journal(journal):
    try:
        yield
    finally:
        if journal:
            journal.close()


async def _expire_vault_beams(vault):
    while True:
        try:
            await asyncio.to_thread(vault.cleanup)
        except Exception:
            logging.getLogger(__name__).error('Vault cleanup could not run')
        await asyncio.sleep(300)

import base64
from binascii import Error as Base64Error
from pathlib import Path
from typing import Annotated
from urllib.parse import quote

import httpx
from fastapi import APIRouter, Request, Response
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field, StringConstraints, ValidationError

from .errors import ServiceError
from .vault_store import MAX_RECORDS


router = APIRouter(prefix='/vault', include_in_schema=False)
FileLimit = 16 * 1024 * 1024
EncodedLimit = 4 * ((FileLimit + 2) // 3)
RecordId = Annotated[str, StringConstraints(pattern=r'^[A-Za-z0-9_-]{1,128}$')]
FamilyCode = Annotated[str, StringConstraints(pattern=r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$')]
BeamCode = Annotated[str, StringConstraints(pattern=r'^[A-Za-z0-9_-]{32}$')]
_WEB = Path(__file__).with_name('vault_web')
_HEADERS = {
    'Cache-Control': 'private, no-store',
    'Referrer-Policy': 'no-referrer',
    'X-Content-Type-Options': 'nosniff',
    'X-Robots-Tag': 'noindex, nofollow, noarchive',
}


class Document(BaseModel):
    id: RecordId
    patientId: RecordId | None = None
    title: str = Field(min_length=1, max_length=1024)
    category: str = Field(max_length=40)
    date: str = Field(max_length=40)
    patientName: str = Field(max_length=440)
    doctorOrLabName: str = Field(max_length=440)
    summary: str = Field(max_length=15000)
    tags: list[str] = Field(max_length=160)
    isFlaggedForDoctorShift: bool
    keyMetrics: dict[str, str] = Field(max_length=80)
    rawClinicalReportText: str = Field(max_length=50000)
    fileName: str | None = Field(default=None, max_length=440)
    fileSizeString: str = Field(default='', max_length=40)
    hasAttachment: bool = False


class FamilyScope(BaseModel):
    family: FamilyCode


class DocUpload(BaseModel):
    document: Document
    attachment: str | None = Field(default=None, max_length=EncodedLimit)


class FamilyUpload(FamilyScope, DocUpload):
    pass


class FamilyFile(FamilyScope):
    id: RecordId


class BeginBeam(BaseModel):
    family: FamilyCode | None = None
    patient: RecordId | None = None
    expected: int = Field(ge=0, le=MAX_RECORDS)


class BeamAccess(BaseModel):
    code: BeamCode


class BeamUpload(BeamAccess, DocUpload):
    pass


class BeamFile(BeamAccess):
    id: RecordId


def _vault(request):
    vault = request.app.state.vault
    if vault is None:
        raise ServiceError(503, 'Vault sharing is unavailable on this server.')
    return vault


async def _actor(request):
    return await request.app.state.auth.require(request.headers.get('Authorization', ''))


async def _body(request, model, *, file=False):
    limit = (EncodedLimit if file else 0) + 384 * 1024
    data = bytearray()
    async for chunk in request.stream():
        if len(data) + len(chunk) > limit:
            raise ServiceError(413, 'This Vault file is too large.')
        data.extend(chunk)
    try:
        return model.model_validate_json(data)
    except ValidationError as error:
        raise ServiceError(422, 'Invalid Vault request.') from error


def _attachment(upload):
    if upload.attachment is None and not upload.document.hasAttachment:
        return None
    if not upload.attachment or not upload.document.hasAttachment or not upload.document.fileName:
        raise ServiceError(422, 'The original file is missing.')
    try:
        content = base64.b64decode(upload.attachment, validate=True)
    except (Base64Error, ValueError) as error:
        raise ServiceError(422, 'Invalid Vault file.') from error
    if not content or len(content) > FileLimit:
        raise ServiceError(413, 'This Vault file must be 16 MB or smaller.')
    return content


async def require_family_membership(request, actor, code, patient=None):
    project = request.app.state.firebase_project
    client = request.app.state.http
    base = f'https://firestore.googleapis.com/v1/projects/{project}/databases/(default)/documents/families/{code}'
    headers = {'Authorization': request.headers['Authorization']}
    try:
        response = await client.get(base, headers=headers, timeout=6)
        if response.status_code in (401, 403, 404):
            raise ServiceError(403, 'This phone is outside that family.')
        response.raise_for_status()
        members = response.json()['fields']['members']['arrayValue'].get('values', [])
        if not any(actor == member.get('stringValue') for member in members):
            raise ServiceError(403, 'This phone is outside that family.')
        if patient is not None:
            response = await client.get(f'{base}/family/{patient}', headers=headers, timeout=6)
            if response.status_code in (401, 403, 404):
                raise ServiceError(403, 'This profile is unavailable in that family.')
            response.raise_for_status()
    except (httpx.HTTPError, KeyError, TypeError, ValueError) as error:
        raise ServiceError(503, 'Family Sync could not be verified. Try again when online.') from error


@router.post('/family/list')
async def family_list(body: FamilyScope, request: Request):
    actor = await _actor(request)
    await require_family_membership(request, actor, body.family)
    docs = await run_in_threadpool(_vault(request).list_family, body.family, actor)
    return {'records': docs}


@router.post('/family/save')
async def family_save(request: Request):
    actor = await _actor(request)
    body = await _body(request, FamilyUpload, file=True)
    if not body.document.patientId:
        raise ServiceError(422, 'Choose a family profile for the record.')
    await require_family_membership(request, actor, body.family, body.document.patientId)
    await run_in_threadpool(_vault(request).save_family, body.family, actor,
                            body.document.model_dump(), _attachment(body))
    return {'saved': True}


@router.post('/family/file')
async def family_file(body: FamilyFile, request: Request):
    actor = await _actor(request)
    await require_family_membership(request, actor, body.family)
    name, data = await run_in_threadpool(_vault(request).family_file, body.family, body.id)
    return {'name': name, 'attachment': base64.b64encode(data).decode()}


@router.post('/family/unshare')
async def family_unshare(body: FamilyFile, request: Request):
    actor = await _actor(request)
    await require_family_membership(request, actor, body.family)
    await run_in_threadpool(_vault(request).unshare_family, body.family, actor, body.id)
    return {'removed': True}


@router.post('/share/begin')
async def begin_share(body: BeginBeam, request: Request):
    actor = await _actor(request)
    if body.family:
        if body.patient is None:
            raise ServiceError(422, 'Choose a family profile.')
        await require_family_membership(request, actor, body.family, body.patient)
    return await run_in_threadpool(_vault(request).begin_beam, actor, body.expected, body.family, body.patient)


@router.post('/share/upload')
async def upload_share(request: Request):
    actor = await _actor(request)
    body = await _body(request, BeamUpload, file=True)
    await run_in_threadpool(_vault(request).upload_beam_document, body.code, actor,
                            body.document.model_dump(), _attachment(body))
    return {'saved': True}


@router.post('/share/publish')
async def publish_share(body: BeamAccess, request: Request):
    actor = await _actor(request)
    return await run_in_threadpool(_vault(request).publish_beam, body.code, actor)


@router.post('/share/revoke')
async def revoke_share(body: BeamAccess, request: Request):
    actor = await _actor(request)
    await run_in_threadpool(_vault(request).revoke_beam, body.code, actor)
    return {'revoked': True}


@router.get('/beam')
async def beam_page():
    return FileResponse(_WEB / 'beam.html', headers={**_HEADERS,
        'Content-Security-Policy': "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; "
                                   "connect-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
    })


@router.get('/beam.js')
async def beam_script():
    return FileResponse(_WEB / 'beam.js', media_type='text/javascript', headers=_HEADERS)


@router.post('/beam/read')
async def read_beam(body: BeamAccess, request: Request):
    documents = await run_in_threadpool(_vault(request).read_beam, body.code)
    return {'documents': documents}


@router.post('/beam/file')
async def beam_file(body: BeamFile, request: Request):
    name, data = await run_in_threadpool(_vault(request).beam_file, body.code, body.id)
    return Response(data, media_type='application/octet-stream', headers={**_HEADERS,
        'Content-Disposition': f"attachment; filename*=UTF-8''{quote(name, safe='')}",
    })

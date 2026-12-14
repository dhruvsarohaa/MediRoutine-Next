"""Public privacy pages and an authenticated code for verified deletion requests."""

import argparse
from getpass import getpass
import json
from pathlib import Path
import re

from fastapi import APIRouter, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel

from .errors import ServiceError
from .settings import Settings
from .vault import FamilyCode, RecordId, _body
from .vault_store import VaultStore


router = APIRouter(prefix='/privacy', include_in_schema=False)
WEB = Path(__file__).with_name('privacy_web')
HEADERS = {
    'Cache-Control': 'no-transform',
    'Content-Security-Policy': "default-src 'none'; style-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
    'Referrer-Policy': 'no-referrer',
    'X-Content-Type-Options': 'nosniff',
}


@router.api_route('', methods=['GET', 'HEAD'])
async def policy():
    return FileResponse(WEB / 'policy.html', headers=HEADERS)


@router.api_route('/delete-account', methods=['GET', 'HEAD'])
async def delete_account():
    return FileResponse(WEB / 'delete-account.html', headers=HEADERS)


@router.api_route('/style.css', methods=['GET', 'HEAD'])
async def stylesheet():
    return FileResponse(WEB / 'style.css', media_type='text/css', headers=HEADERS)


class DeletionRequest(BaseModel):
    family: FamilyCode | None = None
    profile: RecordId | None = None


@router.post('/deletion-code')
async def issue_deletion_code(request: Request):
    state = request.app.state
    actor = await state.auth.require(request.headers.get('Authorization', ''))
    if state.vault is None or not state.firebase_project:
        raise ServiceError(503, 'Deletion codes are temporarily unavailable. You can still email a request.')
    body = await _body(request, DeletionRequest)
    code = await run_in_threadpool(
        state.vault.deletion_code, actor, state.firebase_project, body.family, body.profile if body.family else None,
    )
    return JSONResponse({'code': code}, headers={'Cache-Control': 'private, no-store'})


def main():
    parser = argparse.ArgumentParser(description='Review a MediRoutine deletion code for a verified request.')
    parser.add_argument('vault_directory', type=Path)
    parser.add_argument('--purge-vault', action='store_true', help='Remove only the authenticated account’s Vault data.')
    parser.add_argument('--verified-uid', help='Use only after verifying an emailed request without a code.')
    args = parser.parse_args()
    project = Settings.from_env().firebase_project
    if not project or not all((args.vault_directory / name).is_file() for name in ('vault.sqlite3', 'vault.key')):
        parser.error('The active Firebase project and existing Vault database and key are required.')
    store = VaultStore(args.vault_directory)
    if args.verified_uid:
        if not re.fullmatch(r'[A-Za-z0-9_-]{1,128}', args.verified_uid):
            parser.error('Invalid Firebase account ID.')
        request = {'actor': args.verified_uid, 'family': None, 'profile': None}
    else:
        try:
            request = store.deletion_identity(getpass('MediRoutine deletion code: '), project)
        except ValueError as error:
            parser.error(str(error))
    print(json.dumps({
        'firebase_uid': request['actor'],
        'family_hint': request['family'],
        'profile_hint': request['profile'],
    }, indent=2))
    if args.purge_vault:
        if input('Type DELETE to remove this verified account’s server Vault records and QR shares: ') != 'DELETE':
            parser.error('No records were deleted.')
        records, shares = store.purge_owned_vault_data(request['actor'])
        print(f'Removed {records} Vault records and {shares} QR shares.')


if __name__ == '__main__':
    main()

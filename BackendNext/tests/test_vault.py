import base64
from pathlib import Path

from fastapi.testclient import TestClient
import httpx
import pytest

from BackendNext import vault_store
from BackendNext.app import create_app
from BackendNext.auth import FirebaseAuth
from BackendNext.errors import ServiceError
from BackendNext.settings import Settings


FAMILY = 'ABCD2345'
SAMPLE_PDF = b'%PDF-1.4\nsynthetic sample, no patient data\n%%EOF'


def document(identifier, patient='first', *, attachment=False):
    return {
        'id': identifier, 'patientId': patient, 'patientName': 'Sample Person',
        'title': f'Synthetic {identifier}', 'category': 'Lab Reports',
        'date': '2026-12-06T00:00:00', 'doctorOrLabName': 'Example clinic',
        'summary': 'Synthetic details', 'tags': [], 'keyMetrics': {},
        'isFlaggedForDoctorShift': True, 'rawClinicalReportText': 'Synthetic report only',
        'hasAttachment': attachment, 'fileName': 'test-report.pdf' if attachment else None,
    }


def actor(name):
    return {'Authorization': f'Bearer {name}'}


@pytest.fixture
def vault(tmp_path, monkeypatch):
    membership = {'phone_one', 'phone_two'}

    async def auth(_self, header):
        scheme, _, name = header.partition(' ')
        if scheme != 'Bearer' or name not in {'phone_one', 'phone_two', 'outsider'}:
            raise ServiceError(401, 'Sign-in required.')
        return name

    def firestore(request):
        assert request.url.host == 'firestore.googleapis.com'
        path = request.url.path.split('/documents/', 1)[1]
        if path == f'families/{FAMILY}':
            return httpx.Response(200, json={
                'fields': {'members': {'arrayValue': {'values': [{'stringValue': uid} for uid in membership]}}},
            })
        name = request.headers['Authorization'].split()[-1]
        if name in membership and path in {f'families/{FAMILY}/family/{p}' for p in ('first', 'second')}:
            return httpx.Response(200, json={'fields': {'name': {'stringValue': 'Same name'}}})
        return httpx.Response(404)

    monkeypatch.setattr(FirebaseAuth, 'require', auth)
    app = create_app(Settings(firebase_project='vault-test'), transport=httpx.MockTransport(firestore),
                     vault_directory=tmp_path)
    with TestClient(app) as client:
        yield client, membership


def test_family_records_are_separate_and_only_available_to_current_members(vault):
    client, membership = vault
    record = document('lab', attachment=True)
    payload = {'family': FAMILY, 'document': record, 'attachment': base64.b64encode(SAMPLE_PDF).decode()}
    save = '/vault/family/save'
    fetch = '/vault/family/list'
    assert client.post(save, json=payload).status_code == 401
    assert client.post(save, json=payload, headers=actor('outsider')).status_code == 403
    assert client.post(save, json=payload, headers=actor('phone_one')).status_code == 200
    assert client.post(save, json=payload, headers=actor('phone_two')).status_code == 403
    other = {'family': FAMILY, 'document': document('rx', 'second')}
    assert client.post(save, json=other, headers=actor('phone_two')).status_code == 200
    assert client.post(fetch, json={'family': FAMILY}, headers=actor('outsider')).status_code == 403
    res = client.post(fetch, json={'family': FAMILY}, headers=actor('phone_two'))
    assert res.headers['Cache-Control'] == 'private, no-store'
    entries = {row['document']['patientId']: row for row in res.json()['records']}
    assert entries['first']['document']['id'] == 'lab'
    assert not entries['first']['canUnshare']
    assert entries['second']['document']['id'] == 'rx'
    assert entries['second']['canUnshare']
    file = {'family': FAMILY, 'id': 'lab'}
    reply = client.post('/vault/family/file', json=file, headers=actor('phone_two'))
    assert base64.b64decode(reply.json()['attachment']) == SAMPLE_PDF
    membership.remove('phone_two')
    assert client.post('/vault/family/file', json=file, headers=actor('phone_two')).status_code == 403


def test_numeric_family_invite_requires_member_approval(vault):
    client, membership = vault
    path = '/family/invite/'
    owner, claimant, other = map(actor, ('phone_one', 'outsider', 'phone_two'))
    family = {'family': FAMILY}
    assert client.post(path + 'create', json=family).status_code == 401
    assert client.post(path + 'create', json=family, headers=claimant).status_code == 403
    issued = client.post(path + 'create', json=family, headers=owner)
    payload = issued.json()
    assert issued.headers['Cache-Control'] == 'private, no-store'
    assert len(payload['code']) == 6 and payload['code'].isdigit()
    assert client.post(path + 'request', json=payload, headers=owner).status_code == 404
    requested = client.post(path + 'request', json=payload, headers=claimant).json()
    assert requested['state'] == 'requested'
    assert 'familyCode' not in requested
    assert client.post(path + 'status', json=payload, headers=owner).json() == requested
    assert client.post(path + 'status', json=payload, headers=other).status_code == 404
    assert client.post(path + 'request', json=payload, headers=other).status_code == 404
    assert 'familyCode' not in client.post(path + 'status', json=payload, headers=claimant).json()
    approval = {**payload, 'check': requested['check']}
    assert client.post(path + 'approve', json=approval, headers=claimant).status_code == 404
    membership.remove('phone_one')
    assert client.post(path + 'approve', json=approval, headers=owner).status_code == 403
    membership.add('phone_one')
    assert client.post(path + 'approve', json=approval, headers=owner).json() == {'state': 'approved'}
    assert client.post(path + 'status', json=payload, headers=owner).json() == {'state': 'approved'}
    assert client.post(path + 'status', json=payload, headers=claimant).json() == {
        'state': 'approved', 'familyCode': FAMILY,
    }
    assert client.post(path + 'status', json=payload, headers=other).status_code == 404


def test_numeric_family_invite_expires_and_limits_guesses(vault):
    client, _ = vault
    path = '/family/invite/'
    owner, claimant = map(actor, ('phone_one', 'outsider'))
    invites = client.app.state.family_invites
    now = [0]
    invites._clock = lambda: now[0]
    issued = client.post(path + 'create', json={'family': FAMILY}, headers=owner).json()
    now[0] = 300
    for _ in range(6):
        assert client.post(path + 'request', json=issued, headers=claimant).status_code == 404
    assert client.post(path + 'request', json=issued, headers=claimant).status_code == 429


def test_qr_publishes_every_chosen_record_and_original_file_then_revokes(vault, tmp_path):
    client, _ = vault
    phone = actor('phone_one')
    for entry in (document('shared'), document('other-patient', 'second')):
        reply = client.post('/vault/family/save', json={'family': FAMILY, 'document': entry}, headers=phone)
        assert reply.status_code == 200
    response = client.post('/vault/share/begin', json={'family': FAMILY, 'patient': 'first', 'expected': 2}, headers=phone)
    assert response.status_code == 200
    code = {'code': response.json()['code']}
    assert client.post('/vault/beam/read', json=code).status_code == 404
    assert client.post('/vault/share/publish', json=code, headers=phone).status_code == 409
    upload = '/vault/share/upload'
    first = {**code, 'document': document('photo', attachment=True), 'attachment': base64.b64encode(SAMPLE_PDF).decode()}
    assert client.post(upload, json=first, headers=actor('phone_two')).status_code == 404
    assert client.post(upload, json=first, headers=phone).status_code == 200
    assert client.post(upload, json={**code, 'document': document('shared')}, headers=phone).status_code == 200
    assert client.post('/vault/share/publish', json=code, headers=phone).json()['count'] == 2
    results = client.post('/vault/beam/read', json=code).json()['documents']
    assert {entry['id'] for entry in results} == {'photo', 'shared'}
    response = client.post('/vault/beam/file', json={**code, 'id': 'photo'})
    assert response.content == SAMPLE_PDF
    assert response.headers['Content-Type'] == 'application/octet-stream'
    assert response.headers['Content-Disposition'].startswith('attachment;')
    assert client.post('/vault/beam/file', json={**code, 'id': 'other-patient'}).status_code == 404
    db = (Path(tmp_path) / 'vault.sqlite3').read_bytes()
    assert SAMPLE_PDF not in db and b'Synthetic details' not in db and code['code'].encode() not in db
    client.post('/vault/share/revoke', json=code, headers=actor('phone_two'))
    assert client.post('/vault/beam/read', json=code).status_code == 200
    client.post('/vault/share/revoke', json=code, headers=phone)
    assert client.post('/vault/beam/read', json=code).status_code == 404


def test_qr_expiry_and_profile_validation(vault, monkeypatch):
    client, _ = vault
    phone = actor('phone_two')
    assert client.post('/vault/share/begin', json={'family': FAMILY, 'patient': 'missing', 'expected': 0}, headers=phone).status_code == 403
    response = client.post('/vault/share/begin', json={'expected': 1}, headers=phone)
    code = {'code': response.json()['code']}
    assert client.post('/vault/share/upload', json={**code, 'document': document('record')}, headers=phone).status_code == 200
    expiry = client.post('/vault/share/publish', json=code, headers=phone).json()['expiresAt']
    assert client.get('/vault/beam').headers['Content-Security-Policy']
    assert client.post('/vault/beam/read', json=code).status_code == 200
    monkeypatch.setattr(vault_store.time, 'time', lambda: expiry)
    assert client.post('/vault/beam/read', json=code).status_code == 404

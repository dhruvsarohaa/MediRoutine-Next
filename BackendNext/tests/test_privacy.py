import time

from fastapi.testclient import TestClient
import pytest

from BackendNext.app import create_app
from BackendNext.errors import ServiceError
from BackendNext.settings import Settings
from BackendNext.vault_store import DELETION_CODE_SECONDS, VaultStore


def test_public_privacy_and_deletion_pages_are_available_without_sign_in(tmp_path):
    with TestClient(create_app(Settings(), vault_directory=tmp_path)) as client:
        policy = client.get('/privacy')
        deletion = client.get('/privacy/delete-account')
        css = client.get('/privacy/style.css')
        for path in ('/privacy', '/privacy/delete-account', '/privacy/style.css'):
            head = client.head(path)
            assert head.status_code == 200 and not head.content
    assert policy.status_code == deletion.status_code == css.status_code == 200
    assert policy.headers['content-type'].startswith('text/html')
    assert policy.headers['content-security-policy'].startswith("default-src 'none'")
    assert 'no-transform' in deletion.headers['cache-control']
    assert 'Privacy Policy' in policy.text and 'Dhruv Saroha' in policy.text
    assert 'Google Gemini' in policy.text and 'Anthropic Claude' in policy.text
    assert '/privacy/delete-account' in policy.text
    assert 'MediRoutine' in deletion.text and 'mailto:dsaroha334@gmail.com' in deletion.text
    assert 'after uninstalling' in deletion.text


def test_code_uses_authenticated_account_and_never_publicly_deletes(tmp_path, monkeypatch):
    async def auth(_self, header):
        if header != 'Bearer synthetic-token':
            raise ServiceError(401, 'Sign-in required.')
        return 'synthetic-owner'

    monkeypatch.setattr('BackendNext.auth.FirebaseAuth.require', auth)
    app = create_app(Settings(firebase_project='synthetic-project'), vault_directory=tmp_path)
    with TestClient(app) as client:
        fields = {'family': 'ABCDEF23', 'profile': 'profile-2', 'actor': 'other-user'}
        assert client.post('/privacy/deletion-code', json=fields).status_code == 401
        reply = client.post('/privacy/deletion-code', json=fields, headers={'Authorization': 'Bearer synthetic-token'})
        assert reply.status_code == 200
        assert 'no-store' in reply.headers['cache-control']
        code = reply.json()['code']
        assert 'synthetic-owner' not in code and 'profile-2' not in code
        assert app.state.vault.deletion_identity(code, 'synthetic-project') == {
            'type': 'deletion-v1', 'actor': 'synthetic-owner', 'project': 'synthetic-project',
            'family': 'ABCDEF23', 'profile': 'profile-2',
        }
        changed = 'x' if code[10] != 'x' else 'y'
        with pytest.raises(ValueError, match='expired'):
            app.state.vault.deletion_identity(code[:10] + changed + code[11:], 'synthetic-project')
        with pytest.raises(ValueError, match='expired'):
            app.state.vault.deletion_identity(code, 'other-project')
        assert client.delete('/privacy/delete-account').status_code == 405


def test_expired_deletion_code_cannot_be_used(tmp_path):
    vault = VaultStore(tmp_path)
    now = int(time.time())
    valid = vault.deletion_code('synthetic-owner', 'project', None, None)
    payload = vault._crypto.decrypt(valid.encode())
    expired = vault._crypto.encrypt_at_time(payload, now - DELETION_CODE_SECONDS - 1).decode()
    with pytest.raises(ValueError, match='expired'):
        vault.deletion_identity(expired, 'project')


def test_purge_revokes_matching_shares_and_preserves_other_users_records(tmp_path):
    vault = VaultStore(tmp_path)
    original = {'id': 'same-id', 'patientId': 'profile', 'fileName': 'synthetic.pdf'}
    vault.save_family('family-one', 'owner', original, b'synthetic original')
    vault.save_family('family-two', 'other', original, b'other original')
    vault.save_family('family-one', 'other', {**original, 'id': 'unrelated'}, b'other record')
    by_owner = vault.begin_beam('owner', 0, 'family-one', 'profile')['code']
    copying_owner = vault.begin_beam('other', 0, 'family-one', 'profile')['code']
    other_only = vault.begin_beam('other', 0, 'family-two', 'profile')['code']
    for code, actor in ((by_owner, 'owner'), (copying_owner, 'other'), (other_only, 'other')):
        vault.publish_beam(code, actor)

    assert vault.purge_owned_vault_data('owner') == (1, 2)
    assert vault.purge_owned_vault_data('owner') == (0, 0)
    assert vault.family_file('family-two', 'same-id')[1] == b'other original'
    assert vault.family_file('family-one', 'unrelated')[1] == b'other record'
    assert vault.beam_file(other_only, 'same-id')[1] == b'other original'
    for code in (by_owner, copying_owner):
        with pytest.raises(ServiceError) as revoked:
            vault.read_beam(code)
        assert revoked.value.status_code == 404

from datetime import datetime, timezone
import json

from cryptography.exceptions import InvalidTag
from fastapi.testclient import TestClient
import httpx
import pytest

from BackendNext.app import create_app
from BackendNext.errors import ServiceError
from BackendNext.monitoring import Journal, probe_readiness
from BackendNext.run_ops import report
from BackendNext.settings import Settings
from BackendNext.vault_backup import create_backup, initialize_key, restore_backup
from BackendNext.vault_store import VaultStore


def test_vault_backup_restores_family_files_and_owner_without_reopening_qr(tmp_path):
    source = tmp_path / 'live'
    vault = VaultStore(source)
    original = b'%PDF-1.4 synthetic backup test\x00'
    one = {'id': 'one', 'patientId': 'first', 'patientName': 'Same Name', 'fileName': 'report.pdf'}
    two = {'id': 'two', 'patientId': 'second', 'patientName': 'Same Name', 'fileName': None}
    vault.save_family('family', 'first-phone', one, original)
    vault.save_family('family', 'second-phone', two, None)
    code = vault.begin_beam('first-phone', 0, 'family', 'first')['code']
    vault.publish_beam(code, 'first-phone')
    key = tmp_path / 'recovery.key'
    archive = tmp_path / 'vault.mrbackup'
    initialize_key(key)
    create_backup(source, archive, key)

    assert vault.read_beam(code) == [one]
    assert b'SQLite format 3' not in archive.read_bytes()
    assert original not in archive.read_bytes()
    assert (source / 'vault.key').read_bytes() not in archive.read_bytes()
    with pytest.raises(FileExistsError):
        create_backup(source, archive, key)
    with pytest.raises(FileExistsError):
        restore_backup(archive, source, key)

    destination = tmp_path / 'restored'
    assert restore_backup(archive, destination, key) == 2
    restored = VaultStore(destination)
    assert {item['document']['id']: item for item in restored.list_family('family', 'first-phone')} == {
        'one': {'document': one, 'canUnshare': True},
        'two': {'document': two, 'canUnshare': False},
    }
    assert restored.family_file('family', 'one') == ('report.pdf', original)
    assert restored.list_family('other-family', 'first-phone') == []
    with pytest.raises(ServiceError) as expired:
        restored.read_beam(code)
    assert expired.value.status_code == 404


def test_deletion_revokes_qr_containing_an_older_revision(tmp_path):
    vault = VaultStore(tmp_path / 'live')
    original = {'id': 'test-doc', 'patientId': 'first', 'fileName': None}
    other = {'id': 'test-doc', 'patientId': 'second', 'fileName': None}
    vault.save_family('family-one', 'first-phone', original, None)
    vault.save_family('family-two', 'second-phone', other, None)
    shared = vault.begin_beam('other-phone', 0, 'family-one', 'first')['code']
    independent = vault.begin_beam('other-phone', 0, 'family-two', 'second')['code']
    for code in (shared, independent):
        vault.publish_beam(code, 'other-phone')
    vault.save_family('family-one', 'first-phone', {**original, 'title': 'Updated record'}, None)
    assert vault.read_beam(shared) == [original]

    assert vault.purge_owned_vault_data('first-phone') == (1, 1)
    with pytest.raises(ServiceError) as revoked:
        vault.read_beam(shared)
    assert revoked.value.status_code == 404
    assert vault.read_beam(independent) == [other]


def test_corrupt_backup_or_wrong_key_cannot_publish_a_restore(tmp_path):
    live = tmp_path / 'live'
    VaultStore(live)
    key = tmp_path / 'key'
    wrong_key = tmp_path / 'wrong-key'
    initialize_key(key)
    initialize_key(wrong_key)
    snapshot = tmp_path / 'backup'
    restore_dir = tmp_path / 'restore'
    create_backup(live, snapshot, key)
    with pytest.raises(InvalidTag):
        restore_backup(snapshot, restore_dir, wrong_key)
    data = snapshot.read_bytes()
    snapshot.write_bytes(data[:50] + bytes([data[50] ^ 1]) + data[51:])
    with pytest.raises(InvalidTag):
        restore_backup(snapshot, restore_dir, key)
    assert not restore_dir.exists()


def test_ai_usage_counts_do_not_record_request_or_provider_credentials(tmp_path, monkeypatch):
    async def authenticate(_auth, header):
        if header != 'Bearer fixture-id-token':
            raise ServiceError(401, 'Sign in required.')
        return 'synthetic-user'

    def vendor(request):
        assert request.url.host == 'generativelanguage.googleapis.com'
        content = json.dumps({'answer': 'Hello.', 'classification': 'general', 'urgency': 'low', 'action': ''})
        return httpx.Response(200, json={'candidates': [{'content': {'parts': [{'text': content}]}}]})

    monkeypatch.setattr('BackendNext.auth.FirebaseAuth.require', authenticate)
    log = tmp_path / 'usage.jsonl'
    app = create_app(Settings(gemini_api_keys=('fixture-vendor-key',)),
                     transport=httpx.MockTransport(vendor), usage_log=log)
    body = {'question': 'fixture-private-content', 'language': 'en-IN'}
    with TestClient(app) as client:
        assert client.post('/ai/chat', json=body).status_code == 401
        response = client.post('/ai/chat', json=body, headers={'Authorization': 'Bearer fixture-id-token'})
        assert response.status_code == 200, response.text
    contents = log.read_text()
    events = [json.loads(line) for line in contents.splitlines()]
    assert [(e['kind'], e['name'], e.get('status')) for e in events] == [
        ('api', '/ai/chat', 401),
        ('provider_attempt', 'gemini', None),
        ('provider_result', 'gemini', 200),
        ('api', '/ai/chat', 200),
    ]
    assert 'fixture-' not in contents and 'synthetic-user' not in contents


def test_probe_distinguishes_outage_from_ready_and_report_marks_stale(tmp_path, capsys):
    import asyncio

    health = tmp_path / 'readiness.jsonl'
    journal = Journal(health)

    def transport(request):
        if request.url.host == 'origin.test':
            return httpx.Response(200, json={'status': 'ready'})
        return httpx.Response(200, html='Gateway holding page')

    async def run():
        async with httpx.AsyncClient(transport=httpx.MockTransport(transport)) as client:
            assert await probe_readiness(journal, client, 'origin', 'https://origin.test')
            assert not await probe_readiness(journal, client, 'public', 'https://edge.test')

    asyncio.run(run())
    journal.close()
    report(health, tmp_path / 'usage.jsonl', 24)
    data = json.loads(capsys.readouterr().out)
    assert data['readiness']['origin']['passed'] == 1
    assert data['readiness']['public']['failed'] == 1
    assert not data['readiness']['public']['stale']
    assert datetime.fromisoformat(data['readiness']['origin']['latest']['at']).tzinfo == timezone.utc

from contextlib import closing, contextmanager
import hashlib
import json
import os
from pathlib import Path
import secrets
import sqlite3
import time

from cryptography.fernet import Fernet, InvalidToken

from .errors import ServiceError


MAX_RECORDS = 300
MAX_FAMILY_BYTES = 2 * 1024**3
BEAM_SECONDS = 15 * 60
DELETION_CODE_SECONDS = 30 * 24 * 60 * 60


class VaultStore:
    def __init__(self, directory: Path):
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        key_path = directory / 'vault.key'
        self._path = directory / 'vault.sqlite3'
        if not key_path.exists():
            if self._path.exists():
                raise RuntimeError('Vault key is missing')
            with open(key_path, 'xb', opener=lambda path, flags: os.open(path, flags, 0o600)) as key:
                key.write(Fernet.generate_key())
        self._crypto = Fernet(key_path.read_bytes())
        with self._connect() as db:
            db.executescript('''
                CREATE TABLE IF NOT EXISTS family_documents (
                    family TEXT NOT NULL, id TEXT NOT NULL, patient TEXT NOT NULL,
                    owner TEXT NOT NULL, details BLOB NOT NULL, attachment BLOB,
                    PRIMARY KEY (family, id)
                );
                CREATE INDEX IF NOT EXISTS family_patient ON family_documents (family, patient);
                CREATE TABLE IF NOT EXISTS beams (
                    id TEXT PRIMARY KEY, owner TEXT NOT NULL, expires INTEGER NOT NULL,
                    expected INTEGER NOT NULL, published INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS beam_documents (
                    beam TEXT NOT NULL REFERENCES beams(id) ON DELETE CASCADE,
                    id TEXT NOT NULL, local INTEGER NOT NULL, details BLOB NOT NULL, attachment BLOB,
                    PRIMARY KEY (beam, id)
                );
                CREATE TABLE IF NOT EXISTS beam_sources (
                    beam TEXT NOT NULL, id TEXT NOT NULL, owner TEXT NOT NULL,
                    PRIMARY KEY (beam, id),
                    FOREIGN KEY (beam, id) REFERENCES beam_documents(beam, id) ON DELETE CASCADE
                );
                CREATE INDEX IF NOT EXISTS beam_source_owner ON beam_sources (owner);
            ''')

    @contextmanager
    def _connect(self, *, write=False):
        with closing(sqlite3.connect(self._path, timeout=15)) as db, db:
            db.execute('PRAGMA foreign_keys = ON')
            db.execute('PRAGMA secure_delete = ON')
            if write:
                db.execute('BEGIN IMMEDIATE')
            yield db

    def _encode(self, details, attachment):
        return (
            self._crypto.encrypt(json.dumps(details, ensure_ascii=False).encode()),
            self._crypto.encrypt(attachment) if attachment is not None else None,
        )

    def _details(self, details):
        return json.loads(self._crypto.decrypt(details))

    def _file(self, row):
        if row is None or row[1] is None:
            raise ServiceError(404, 'The original file is unavailable.')
        return self._details(row[0])['fileName'], self._crypto.decrypt(row[1])

    def list_family(self, family, actor):
        with self._connect() as db:
            return [
                {'document': self._details(details), 'canUnshare': owner == actor}
                for details, owner in db.execute(
                    'SELECT details, owner FROM family_documents WHERE family = ?', (family,)
                )
            ]

    def save_family(self, family, actor, details, attachment):
        document_id = details['id']
        encrypted, encrypted_file = self._encode(details, attachment)
        with self._connect(write=True) as db:
            existing = db.execute(
                'SELECT owner FROM family_documents WHERE family = ? AND id = ?', (family, document_id)
            ).fetchone()
            if existing is not None and existing[0] != actor:
                raise ServiceError(403, 'Only the phone that shared this record can update it.')
            count, size = db.execute(
                'SELECT COUNT(*), COALESCE(SUM(LENGTH(details) + COALESCE(LENGTH(attachment), 0)), 0) '
                'FROM family_documents WHERE family = ? AND id <> ?', (family, document_id)
            ).fetchone()
            if count >= MAX_RECORDS or size + len(encrypted) + len(encrypted_file or b'') > MAX_FAMILY_BYTES:
                raise ServiceError(413, 'The family Vault has reached its storage limit.')
            db.execute(
                'INSERT INTO family_documents (family, id, patient, owner, details, attachment) VALUES (?, ?, ?, ?, ?, ?) '
                'ON CONFLICT (family, id) DO UPDATE SET patient = excluded.patient, details = excluded.details, '
                'attachment = excluded.attachment',
                (family, document_id, details['patientId'], actor, encrypted, encrypted_file),
            )

    def family_file(self, family, document_id):
        with self._connect() as db:
            return self._file(db.execute(
                'SELECT details, attachment FROM family_documents WHERE family = ? AND id = ?', (family, document_id)
            ).fetchone())

    def unshare_family(self, family, actor, document_id):
        with self._connect(write=True) as db:
            db.execute('DELETE FROM family_documents WHERE family = ? AND owner = ? AND id = ?',
                       (family, actor, document_id))

    def deletion_code(self, actor, project, family, profile):
        request = {'type': 'deletion-v1', 'actor': actor, 'project': project, 'family': family, 'profile': profile}
        return self._crypto.encrypt(json.dumps(request, separators=(',', ':')).encode()).decode()

    def deletion_identity(self, code, project):
        try:
            request = json.loads(self._crypto.decrypt(code.strip().encode(), ttl=DELETION_CODE_SECONDS))
            if not isinstance(request, dict) or request.get('type') != 'deletion-v1' or request.get('project') != project:
                raise ValueError
            if not isinstance(request.get('actor'), str) or not request['actor']:
                raise ValueError
        except (InvalidToken, ValueError):
            raise ValueError('Invalid or expired MediRoutine deletion code.') from None
        return request

    def purge_owned_vault_data(self, actor):
        """Remove this account's Vault records and revoke QR shares that contain their copies."""
        with self._connect(write=True) as db:
            shares = db.execute('''DELETE FROM beams WHERE owner = ? OR id IN (
                SELECT beam FROM beam_sources WHERE owner = ?
                UNION
                SELECT copy.beam FROM beam_documents AS copy JOIN family_documents AS source
                ON source.id = copy.id AND source.details = copy.details
                WHERE source.owner = ? AND copy.local = 0
            )''', (actor, actor, actor)).rowcount
            records = db.execute('DELETE FROM family_documents WHERE owner = ?', (actor,)).rowcount
        return records, shares

    @staticmethod
    def _digest(code):
        return hashlib.sha256(code.encode()).hexdigest()

    @staticmethod
    def _cleanup(db):
        db.execute('DELETE FROM beams WHERE expires <= ?', (int(time.time()),))

    def cleanup(self):
        with self._connect(write=True) as db:
            self._cleanup(db)

    def begin_beam(self, owner, expected, family, patient):
        code = secrets.token_urlsafe(24)
        key = self._digest(code)
        expires = int(time.time()) + BEAM_SECONDS
        with self._connect(write=True) as db:
            self._cleanup(db)
            count = db.execute('SELECT COUNT(*) FROM beams WHERE owner = ?', (owner,)).fetchone()[0]
            if count >= 5:
                raise ServiceError(429, 'Please revoke an existing QR or wait for it to expire.')
            db.execute('INSERT INTO beams (id, owner, expires, expected) VALUES (?, ?, ?, ?)',
                       (key, owner, expires, expected))
            if family is not None:
                db.execute(
                    'INSERT INTO beam_documents (beam, id, local, details, attachment) '
                    'SELECT ?, id, 0, details, attachment FROM family_documents WHERE family = ? AND patient = ?',
                    (key, family, patient),
                )
                db.execute(
                    'INSERT INTO beam_sources (beam, id, owner) '
                    'SELECT ?, id, owner FROM family_documents WHERE family = ? AND patient = ?',
                    (key, family, patient),
                )
        return {'code': code, 'expiresAt': expires}

    @staticmethod
    def _draft(db, key, owner):
        draft = db.execute('SELECT expected FROM beams WHERE id = ? AND owner = ? AND published = 0 AND expires > ?',
                           (key, owner, int(time.time()))).fetchone()
        if draft is None:
            raise ServiceError(404, 'This QR draft is unavailable.')
        return draft[0]

    def upload_beam_document(self, code, owner, details, attachment):
        key = self._digest(code)
        encrypted, encrypted_file = self._encode(details, attachment)
        with self._connect(write=True) as db:
            expected = self._draft(db, key, owner)
            count, size = db.execute(
                'SELECT COALESCE(SUM(local), 0), COALESCE(SUM(LENGTH(details) + COALESCE(LENGTH(attachment), 0)), 0) '
                'FROM beam_documents WHERE beam = ? AND id <> ?', (key, details['id'])
            ).fetchone()
            if count >= expected or size + len(encrypted) + len(encrypted_file or b'') > MAX_FAMILY_BYTES:
                raise ServiceError(413, 'The documents exceed the QR sharing limit.')
            db.execute('INSERT OR REPLACE INTO beam_documents (beam, id, local, details, attachment) VALUES (?, ?, 1, ?, ?)',
                       (key, details['id'], encrypted, encrypted_file))

    def publish_beam(self, code, owner):
        key = self._digest(code)
        with self._connect(write=True) as db:
            expected = self._draft(db, key, owner)
            count, supplied = db.execute('SELECT COUNT(*), COALESCE(SUM(local), 0) FROM beam_documents WHERE beam = ?',
                                         (key,)).fetchone()
            if supplied != expected or count == 0:
                raise ServiceError(409, 'The QR does not have all its documents.')
            expires = int(time.time()) + BEAM_SECONDS
            db.execute('UPDATE beams SET published = 1, expires = ? WHERE id = ?', (expires, key))
        return {'count': count, 'expiresAt': expires}

    def revoke_beam(self, code, owner):
        with self._connect(write=True) as db:
            db.execute('DELETE FROM beams WHERE id = ? AND owner = ?', (self._digest(code), owner))

    @staticmethod
    def _published(db, key):
        if db.execute('SELECT 1 FROM beams WHERE id = ? AND published = 1 AND expires > ?',
                      (key, int(time.time()))).fetchone() is None:
            raise ServiceError(404, 'This QR has expired or been revoked.')

    def read_beam(self, code):
        key = self._digest(code)
        with self._connect() as db:
            self._published(db, key)
            return [self._details(details) for (details,) in db.execute(
                'SELECT details FROM beam_documents WHERE beam = ?', (key,)
            )]

    def beam_file(self, code, document_id):
        key = self._digest(code)
        with self._connect() as db:
            self._published(db, key)
            return self._file(db.execute('SELECT details, attachment FROM beam_documents WHERE beam = ? AND id = ?',
                                         (key, document_id)).fetchone())

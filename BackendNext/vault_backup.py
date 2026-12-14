"""Offline recovery for family Vault records, excluding short-lived QR shares."""

from contextlib import closing
import os
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory
import time

from cryptography.fernet import Fernet, InvalidToken
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes


DATABASE = 'vault.sqlite3'
VAULT_KEY = 'vault.key'
MAGIC = b'MRVAULT1'
NONCE_SIZE = 12
TAG_SIZE = 16
VAULT_KEY_SIZE = 44
CHUNK_SIZE = 1024 * 1024


def _reader(path):
    return closing(sqlite3.connect(f'{path.resolve().as_uri()}?mode=ro', uri=True, timeout=15))


def _key(path):
    with path.open('rb') as source:
        key = source.read(33)
    if len(key) != 32:
        raise ValueError('Invalid backup recovery key.')
    return key


def _copy_db(source, target):
    deadline = time.monotonic() + 120

    def progress(_status, _remaining, _total):
        if time.monotonic() > deadline:
            raise TimeoutError('The Vault snapshot did not finish within two minutes.')

    with _reader(source) as live, closing(sqlite3.connect(target)) as copy:
        live.backup(copy, pages=256, progress=progress)
        copy.execute('PRAGMA foreign_keys = ON')
        copy.execute('PRAGMA secure_delete = ON')
        with copy:
            copy.execute('DELETE FROM beams')
        copy.execute('VACUUM')
        _verify_db(copy)


def _verify_db(db):
    if db.execute('PRAGMA quick_check').fetchall() != [('ok',)]:
        raise ValueError('Vault database integrity check failed.')


def create_backup(vault_directory: Path, archive: Path, recovery_key: Path):
    key = _key(recovery_key)
    primary_key = (vault_directory / VAULT_KEY).read_bytes().strip()
    if len(primary_key) != VAULT_KEY_SIZE:
        raise ValueError('Invalid Vault key.')
    Fernet(primary_key)
    header = MAGIC + os.urandom(NONCE_SIZE)
    encrypt = Cipher(algorithms.AES(key), modes.GCM(header[len(MAGIC):])).encryptor()
    encrypt.authenticate_additional_data(header)

    # Stage under the protected archive directory, then publish atomically without overwriting.
    with TemporaryDirectory(dir=archive.parent) as work:
        db_path = Path(work) / DATABASE
        pending = Path(work) / 'complete.backup'
        _copy_db(vault_directory / DATABASE, db_path)
        with db_path.open('rb') as snapshot, pending.open('xb') as output:
            output.write(header)
            output.write(encrypt.update(primary_key))
            while data := snapshot.read(CHUNK_SIZE):
                output.write(encrypt.update(data))
            output.write(encrypt.finalize())
            output.write(encrypt.tag)
            output.flush()
            os.fsync(output.fileno())
        os.link(pending, archive)


def restore_backup(archive: Path, destination: Path, recovery_key: Path) -> int:
    if destination.exists():
        raise FileExistsError('Restore requires a new directory.')
    with TemporaryDirectory(dir=destination.parent) as work, archive.open('rb') as source:
        restored = Path(work) / 'vault'
        restored.mkdir(mode=0o700)
        db_path = restored / DATABASE
        header = source.read(len(MAGIC) + NONCE_SIZE)
        if len(header) != len(MAGIC) + NONCE_SIZE or not header.startswith(MAGIC):
            raise ValueError('Unrecognized Vault backup.')
        payload_end = source.seek(-TAG_SIZE, os.SEEK_END)
        if payload_end <= len(header) + VAULT_KEY_SIZE:
            raise ValueError('The Vault backup is incomplete.')
        decrypt = Cipher(
            algorithms.AES(_key(recovery_key)), modes.GCM(header[len(MAGIC):], source.read(TAG_SIZE)),
        ).decryptor()
        decrypt.authenticate_additional_data(header)
        source.seek(len(header))
        primary_key = decrypt.update(source.read(VAULT_KEY_SIZE))
        remaining = payload_end - source.tell()
        with db_path.open('xb') as output:
            while remaining:
                data = source.read(min(CHUNK_SIZE, remaining))
                if not data:
                    raise ValueError('The Vault backup is incomplete.')
                output.write(decrypt.update(data))
                remaining -= len(data)
            output.write(decrypt.finalize())
        cipher = Fernet(primary_key)
        with _reader(db_path) as db:
            _verify_db(db)
            if db.execute('SELECT COUNT(*) FROM beams').fetchone()[0] or db.execute(
                'SELECT COUNT(*) FROM beam_documents',
            ).fetchone()[0]:
                raise ValueError('The backup contains temporary shares.')
            count = 0
            try:
                for details, attachment in db.execute('SELECT details, attachment FROM family_documents'):
                    cipher.decrypt(details)
                    if attachment is not None:
                        cipher.decrypt(attachment)
                    count += 1
            except InvalidToken:
                raise ValueError('The Vault key could not decrypt the restored records.') from None
        # Publish only after integrity, authenticity and decryption checks have all passed.
        with open(restored / VAULT_KEY, 'xb', opener=_private_file) as key_file:
            key_file.write(primary_key)
        if destination.exists():
            raise FileExistsError('Restore requires a new directory.')
        restored.rename(destination)
        return count


def _private_file(path, flags):
    return os.open(path, flags, 0o600)


def initialize_key(path: Path):
    with open(path, 'xb', opener=_private_file) as output:
        output.write(os.urandom(32))
        output.flush()
        os.fsync(output.fileno())

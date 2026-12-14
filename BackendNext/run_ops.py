"""Run BackendNext's internal maintenance commands from the deployment root."""

import argparse
import asyncio
from collections import Counter
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import sqlite3
import sys

from cryptography.exceptions import InvalidTag
import httpx

from .monitoring import Journal, probe_readiness
from .vault_backup import create_backup, initialize_key, restore_backup


async def probe(log, origin, public):
    journal = Journal(log)
    try:
        async with httpx.AsyncClient(timeout=8, trust_env=False) as client:
            return all(await asyncio.gather(
                probe_readiness(journal, client, 'origin', origin),
                probe_readiness(journal, client, 'public', public),
            ))
    finally:
        journal.close()


def _records(log, since):
    for index in range(6, -1, -1):
        path = log.with_name(f'{log.name}.{index}') if index else log
        if not path.is_file():
            continue
        with path.open(encoding='utf-8') as handle:
            for line in handle:
                try:
                    event = json.loads(line)
                except json.JSONDecodeError:
                    continue  # A writer may be appending the last line.
                if event['at'] >= since:
                    yield event


def report(health_log, usage_log, hours):
    now = datetime.now(timezone.utc)
    since = (now - timedelta(hours=hours)).isoformat(timespec='seconds')
    probes = {name: {'passed': 0, 'failed': 0, 'latest': None} for name in ('origin', 'public')}
    for event in _records(health_log, since):
        probe = probes[event['name']]
        probe['passed' if event['ok'] else 'failed'] += 1
        probe['latest'] = event
    for summary in probes.values():
        latest = summary['latest']
        summary['stale'] = latest is None or now - datetime.fromisoformat(latest['at']) > timedelta(minutes=3)
    usage = Counter()
    for event in _records(usage_log, since):
        kind, name = event['kind'], event['name']
        status = str(event['status']) if 'status' in event else 'started'
        usage[f'{kind} {name} {status}'] += 1
    print(json.dumps({'window_hours': hours, 'readiness': probes, 'usage': dict(sorted(usage.items()))}, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    key = commands.add_parser('init-key')
    key.add_argument('recovery_key', type=Path)
    backup = commands.add_parser('backup')
    backup.add_argument('vault_directory', type=Path)
    backup.add_argument('archive', type=Path)
    backup.add_argument('recovery_key', type=Path)
    restore = commands.add_parser('restore')
    restore.add_argument('archive', type=Path)
    restore.add_argument('destination', type=Path)
    restore.add_argument('recovery_key', type=Path)
    status = commands.add_parser('probe')
    status.add_argument('log', type=Path)
    status.add_argument('origin')
    status.add_argument('public')
    stats = commands.add_parser('report')
    stats.add_argument('health_log', type=Path)
    stats.add_argument('usage_log', type=Path)
    stats.add_argument('--hours', type=int, default=24)

    args = parser.parse_args()
    try:
        match args.command:
            case 'init-key':
                initialize_key(args.recovery_key)
            case 'backup':
                create_backup(args.vault_directory, args.archive, args.recovery_key)
                print('Vault snapshot saved.')
            case 'restore':
                count = restore_backup(args.archive, args.destination, args.recovery_key)
                print(f'Vault restored and verified. Family records: {count}.')
            case 'probe':
                return 0 if asyncio.run(probe(args.log, args.origin, args.public)) else 1
            case 'report':
                report(args.health_log, args.usage_log, args.hours)
    except (InvalidTag, ValueError, OSError, sqlite3.Error) as error:
        print(f'{args.command} failed ({type(error).__name__}).', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())

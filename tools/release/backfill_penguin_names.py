#!/usr/bin/env python3
"""Safely back up and backfill Penguin-<HEX> guest names in live D1."""

import argparse
import datetime
import json
import os
from pathlib import Path
import re
import sys
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
ACCOUNT = '592217b354c4f0813d17c0818429ef93'
DATABASE_ID = '2be032bd-7d5b-4958-a310-7f48607fa2d7'
HEX_NAME_RE = re.compile(r'^Penguin-[0-9A-F]{12}$')

PENGUIN_ADJECTIVES = [
    'Chilly', 'Slippery', 'Frosty', 'Wobbly', 'Fluffy', 'Breezy', 'Sneaky', 'Jolly',
    'Zippy', 'Peppy', 'Plump', 'Crispy', 'Salty', 'Snowy', 'Glacial', 'Bouncy',
    'Cozy', 'Dapper', 'Goofy', 'Spicy', 'Chunky', 'Nifty', 'Zesty', 'Mighty',
    'Swift', 'Bubbly', 'Turbo', 'Lucky', 'Sir', 'Captain', 'Royal', 'Tiny',
    'Mega', 'Chill', 'Slick', 'Perky', 'Sparky', 'Toasty', 'Swanky', 'Puffy',
    'Arctic', 'Polar', 'Fuzzy', 'Snappy', 'Snuggly', 'Dizzy', 'Fizzy', 'Cheery',
    'Bumpy', 'Squishy', 'Crumbly', 'Swirly', 'Twirly', 'Sparkly', 'Nimble', 'Brisk',
    'Plucky', 'Feisty', 'Spiffy', 'Groovy', 'Sunny', 'Cosmic', 'Hyper', 'Super',
]

PENGUIN_NOUNS = [
    'Waddles', 'Nugget', 'Tux', 'Beak', 'Flipper', 'Pebble', 'Sardine', 'Krill',
    'Igloo', 'Belly', 'Slide', 'Noodle', 'Comet', 'Bandit', 'Scout', 'Wizard',
    'Muffin', 'Toast', 'Bean', 'Torpedo', 'Pudding', 'Waffle', 'Popsicle', 'Snowball',
    'Drift', 'Glider', 'Truffle', 'Biscuit', 'Pancake', 'Pickles', 'Sprinkles', 'Socks',
    'Mittens', 'Scarf', 'Goggles', 'Chomp', 'Squawk', 'Splash', 'Rocket', 'Puffin',
    'Blizzard', 'Flurry', 'Icicle', 'Slushy', 'Tuxedo', 'Sprout', 'Pretzel', 'Snowcone',
    'Toboggan', 'Iceberg', 'Snorkel', 'Dumpling', 'Cupcake', 'Anchovy', 'Narwhal', 'Sledder',
    'Snowshoe', 'Skater', 'Flapjack', 'Bloop', 'Boop', 'Honk', 'Zoomer', 'Dash',
]

sys.path.insert(0, str(ROOT / 'tools/analytics'))
from collect_live import cloudflare_token


def generate_penguin_name(guest_id: str, attempt: int = 0) -> str:
    raw_hex = re.sub(r'[^0-9a-fA-F]', '', re.sub(r'^guest_', '', str(guest_id or '')))
    padded = raw_hex.ljust(16, '0')
    a0 = int(padded[0:8], 16) & 0xFFFFFFFF
    b0 = int(padded[8:16], 16) & 0xFFFFFFFF
    adj_count = len(PENGUIN_ADJECTIVES)
    noun_count = len(PENGUIN_NOUNS)
    base_pair = (a0 % adj_count) * noun_count + (b0 % noun_count)
    if attempt < 32:
        pair_index = (base_pair + attempt * 97) % (adj_count * noun_count)
        adj = PENGUIN_ADJECTIVES[pair_index // noun_count]
        noun = PENGUIN_NOUNS[pair_index % noun_count]
        return f'{adj}{noun}'
    suffix = 10 + ((attempt - 32) % 90)
    adj = PENGUIN_ADJECTIVES[a0 % adj_count]
    noun = PENGUIN_NOUNS[b0 % noun_count]
    return f'{adj}{noun}{suffix}'


def d1_query(token: str, sql: str, params=None):
    url = f'https://api.cloudflare.com/client/v4/accounts/{ACCOUNT}/d1/database/{DATABASE_ID}/query'
    body = {'sql': sql}
    if params is not None:
        body['params'] = list(params)
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode('utf-8'),
        method='POST',
        headers={
            'Authorization': f'Bearer {token}',
            'Content-Type': 'application/json',
            'User-Agent': 'Mozilla/5.0',
        },
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        parsed = json.loads(resp.read())
    if not parsed.get('success'):
        raise RuntimeError(f'D1 query failed: {parsed}')
    results = parsed['result']
    if not results or not results[0].get('success'):
        raise RuntimeError(f'D1 statement failed: {results}')
    return results[0]


def write_json(path: Path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('w') as f:
        json.dump(obj, f, indent=2)
        f.write('\n')
        f.flush()
        os.fsync(f.fileno())


def stamp():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def snapshot_tables(token: str):
    guests = d1_query(
        token,
        'SELECT guest_id, name, created_at FROM leaderboard_guests ORDER BY created_at ASC, guest_id ASC',
    )['results']
    scores = d1_query(
        token,
        'SELECT user_id, name, mode, course, value, created_at FROM scores ORDER BY mode ASC, course ASC, value DESC, created_at ASC, user_id ASC',
    )['results']
    return guests, scores


def plan_backfill(guests, scores):
    used_names = set()
    for row in guests:
        if not HEX_NAME_RE.match(row['name']):
            used_names.add(row['name'])
    for row in scores:
        if not HEX_NAME_RE.match(row['name']):
            used_names.add(row['name'])

    guest_by_id = {row['guest_id']: row for row in guests}
    mappings = []
    mapped_guest_ids = set()

    for row in guests:
        if not HEX_NAME_RE.match(row['name']):
            continue
        gid = row['guest_id']
        chosen = None
        for attempt in range(122):
            candidate = generate_penguin_name(gid, attempt)
            if candidate not in used_names:
                chosen = candidate
                break
        if not chosen:
            raise RuntimeError(f'Exhausted unique names for {gid}')
        used_names.add(chosen)
        mapped_guest_ids.add(gid)
        mappings.append({
            'guest_id': gid,
            'user_id': f'guest:{gid}',
            'old_name': row['name'],
            'new_name': chosen,
            'in_leaderboard_guests': True,
            'score_rows': sum(1 for s in scores if s['user_id'] == f'guest:{gid}' and HEX_NAME_RE.match(s['name'])),
        })

    for s in scores:
        if not HEX_NAME_RE.match(s['name']):
            continue
        uid = s['user_id']
        if not uid.startswith('guest:'):
            raise RuntimeError(f'Unexpected non-guest hex name score row: {s}')
        gid = uid[len('guest:'):]
        if gid not in mapped_guest_ids:
            if gid in guest_by_id:
                raise RuntimeError(f'Guest {gid} has non-hex guest row but hex score row: {s}')
            chosen = None
            for attempt in range(122):
                candidate = generate_penguin_name(gid, attempt)
                if candidate not in used_names:
                    chosen = candidate
                    break
            if not chosen:
                raise RuntimeError(f'Exhausted unique names for orphan score guest {gid}')
            used_names.add(chosen)
            mapped_guest_ids.add(gid)
            mappings.append({
                'guest_id': gid,
                'user_id': uid,
                'old_name': s['name'],
                'new_name': chosen,
                'in_leaderboard_guests': False,
                'score_rows': 1,
            })

    return mappings


def check_live_leaderboard():
    base = 'https://waddle-wars-leaderboard.ninjaconsultingllc.workers.dev'
    hdrs = {'User-Agent': 'Mozilla/5.0', 'Origin': 'https://play.waddlewars.io'}
    with urllib.request.urlopen(urllib.request.Request(base + '/api/health', headers=hdrs), timeout=15) as r:
        health_status = r.status
        health_body = json.loads(r.read())
    with urllib.request.urlopen(urllib.request.Request(base + '/api/leaderboard?mode=runner&course=runner&limit=50', headers=hdrs), timeout=15) as r:
        board_status = r.status
        board_body = json.loads(r.read())
    entries = board_body.get('entries', [])
    remaining_hex = [e for e in entries if HEX_NAME_RE.match(e['name'])]
    return {
        'health_status': health_status,
        'health_ok': health_body.get('ok') is True,
        'board_status': board_status,
        'entry_count': len(entries),
        'remaining_hex_count': len(remaining_hex),
        'entries': entries,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--backup', type=Path, required=True, help='Path to pre-backfill backup JSON')
    parser.add_argument('--receipt', type=Path, help='Path to backfill receipt JSON (required for --apply/--verify-only)')
    parser.add_argument('--apply', action='store_true', help='Apply targeted D1 updates after backup')
    parser.add_argument('--verify-only', action='store_true', help='Verify live D1 and API against existing backup and write receipt')
    args = parser.parse_args()
    if args.apply and args.verify_only:
        raise RuntimeError('Choose at most one of --apply or --verify-only')

    token = cloudflare_token()
    if args.verify_only:
        if not args.receipt:
            raise RuntimeError('--receipt is required when --verify-only is set')
        backup = json.loads(args.backup.read_text())
        guests_before = backup['leaderboard_guests']
        scores_before = backup['scores']
        mappings = plan_backfill(guests_before, scores_before)
        guests_after, scores_after = snapshot_tables(token)
        guest_after_by_id = {g['guest_id']: g['name'] for g in guests_after}
        score_after_by_uid = {s['user_id']: s['name'] for s in scores_after}
        applied = [
            {
                **item,
                'guest_changes': 1 if (item['in_leaderboard_guests'] and guest_after_by_id.get(item['guest_id']) == item['new_name']) else 0,
                'score_changes': item['score_rows'] if score_after_by_uid.get(item['user_id']) == item['new_name'] else 0,
            }
            for item in mappings
        ]
    else:
        guests_before, scores_before = snapshot_tables(token)
        backup = {
            'captured_utc': stamp(),
            'database_id': DATABASE_ID,
            'guest_count': len(guests_before),
            'score_count': len(scores_before),
            'hex_guest_count': sum(1 for g in guests_before if HEX_NAME_RE.match(g['name'])),
            'hex_score_count': sum(1 for s in scores_before if HEX_NAME_RE.match(s['name'])),
            'leaderboard_guests': guests_before,
            'scores': scores_before,
        }
        write_json(args.backup, backup)

        mappings = plan_backfill(guests_before, scores_before)
        if not args.apply:
            print(json.dumps({
                'mode': 'dry_run',
                'backup': str(args.backup),
                'guest_count': len(guests_before),
                'score_count': len(scores_before),
                'planned_updates': len(mappings),
                'sample': mappings[:5],
            }, indent=2))
            return

        if not args.receipt:
            raise RuntimeError('--receipt is required when --apply is set')

        applied = []
        for item in mappings:
            guest_changes = 0
            if item['in_leaderboard_guests']:
                res = d1_query(
                    token,
                    'UPDATE leaderboard_guests SET name = ?1 WHERE guest_id = ?2 AND name = ?3',
                    [item['new_name'], item['guest_id'], item['old_name']],
                )
                guest_changes = res['meta']['changes']
                if guest_changes != 1:
                    raise RuntimeError(f'Expected 1 leaderboard_guests change for {item["guest_id"]}, got {guest_changes}')
            score_res = d1_query(
                token,
                'UPDATE scores SET name = ?1 WHERE user_id = ?2 AND name = ?3',
                [item['new_name'], item['user_id'], item['old_name']],
            )
            score_changes = score_res['meta']['changes']
            if score_changes != item['score_rows']:
                raise RuntimeError(f'Expected {item["score_rows"]} score changes for {item["user_id"]}, got {score_changes}')
            applied.append({**item, 'guest_changes': guest_changes, 'score_changes': score_changes})

        guests_after, scores_after = snapshot_tables(token)

    remaining_hex_guests = [g for g in guests_after if HEX_NAME_RE.match(g['name'])]
    remaining_hex_scores = [s for s in scores_after if HEX_NAME_RE.match(s['name'])]
    if remaining_hex_guests or remaining_hex_scores:
        raise RuntimeError(f'Remaining hex names after backfill: guests={len(remaining_hex_guests)}, scores={len(remaining_hex_scores)}')

    custom_before = [s for s in scores_before if not HEX_NAME_RE.match(s['name'])]
    custom_keys = {(s['user_id'], s['mode'], s['course']) for s in custom_before}
    custom_after = [s for s in scores_after if (s['user_id'], s['mode'], s['course']) in custom_keys]
    if custom_before != custom_after:
        raise RuntimeError('Custom user handles or scores changed during backfill!')

    keys_before = [(s['user_id'], s['mode'], s['course'], s['value'], s['created_at']) for s in scores_before]
    keys_after = [(s['user_id'], s['mode'], s['course'], s['value'], s['created_at']) for s in scores_after]
    if keys_before != keys_after:
        raise RuntimeError('Score values, timestamps, or row keys changed during backfill!')

    live = None
    for wait_s in (0, 15, 20):
        if wait_s:
            time.sleep(wait_s)
        live = check_live_leaderboard()
        if live['remaining_hex_count'] == 0 and live['health_ok']:
            break

    if live['remaining_hex_count'] != 0 or not live['health_ok']:
        raise RuntimeError(f'Live leaderboard verification failed: {live}')

    expected_board = [
        {'rank': i + 1, 'name': s['name'], 'value': s['value']}
        for i, s in enumerate([s for s in scores_after if s['mode'] == 'runner' and s['course'] == 'runner'])
    ]
    # Recompute competition tie ranks to compare exactly
    prev_val = None
    prev_rank = 0
    for i, row in enumerate(expected_board):
        rank = prev_rank if (i > 0 and row['value'] == prev_val) else i + 1
        prev_val = row['value']
        prev_rank = rank
        row['rank'] = rank
    live_stripped = [{'rank': e['rank'], 'name': e['name'], 'value': e['value']} for e in live['entries']]
    if live_stripped != expected_board:
        raise RuntimeError('Live leaderboard entries do not match D1 post-backfill state!')

    redacted_mappings = [
        {
            'guest_id_prefix': item['guest_id'][:14] + '...',
            'old_name': item['old_name'],
            'new_name': item['new_name'],
            'in_leaderboard_guests': item['in_leaderboard_guests'],
            'score_rows': item['score_rows'],
            'guest_changes': item['guest_changes'],
            'score_changes': item['score_changes'],
        }
        for item in applied
    ]
    receipt = {
        'status': 'backfill_verified',
        'applied_utc': stamp(),
        'database_id': DATABASE_ID,
        'backup_file': str(args.backup.resolve().relative_to(ROOT)),
        'counts': {
            'total_guests': len(guests_after),
            'total_scores': len(scores_after),
            'backfilled_guests': len(applied),
            'remaining_hex_guests': len(remaining_hex_guests),
            'remaining_hex_scores': len(remaining_hex_scores),
            'preserved_custom_scores': len(custom_after),
        },
        'preserved_custom_names': sorted({s['name'] for s in custom_after}),
        'mappings': redacted_mappings,
        'live_verification': {
            'health_status': live['health_status'],
            'health_ok': live['health_ok'],
            'board_status': live['board_status'],
            'entry_count': live['entry_count'],
            'remaining_hex_count': live['remaining_hex_count'],
            'matches_d1_ranks_and_scores_verbatim': True,
        },
    }
    write_json(args.receipt, receipt)
    print(json.dumps({
        'status': receipt['status'],
        'counts': receipt['counts'],
        'preserved_custom_names': receipt['preserved_custom_names'],
        'sample_mappings': redacted_mappings[:6],
        'live_verification': receipt['live_verification'],
    }, indent=2))


if __name__ == '__main__':
    main()

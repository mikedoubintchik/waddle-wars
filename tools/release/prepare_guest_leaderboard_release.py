#!/usr/bin/env python3
"""Add guest leaderboard access to the pinned LIVE native-auth Worker only.

No credentials, deployment, database migration, or broad development bundle.
Outputs the inspectable source, cached-esbuild bundle, additive migration and
preservation receipt. Existing candidate directories are never overwritten.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

from prepare_leaderboard_release import function, replace_once

ROOT = Path(__file__).resolve().parents[2]
BASELINE_SHA256 = '4ea5ee7ca8393925be631683313d12d688509fe8b2e91a269440207eea923569'
BASELINE_VERSION = '245c2505-dd75-43a5-9568-7ae2303dc321'
CACHED_ESBUILD = '/Users/ninja/.npm/_npx/32026684e21afda6/node_modules/esbuild'
DEPLOYED_GUEST_BUNDLE_SHA256 = '53fd614bd566fc7f8673ffa8b3cc8cffb5379f9d1c2641322a24cbcbe9bd9750'
DEPLOYED_GUEST_VERSION = 'f223c17c-4ac1-442c-9bcd-f2e2cdc0bc41'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def prepare(baseline, output, esbuild=CACHED_ESBUILD):
    raw = baseline.read_bytes()
    if digest(raw) != BASELINE_SHA256:
        raise ValueError('Live baseline hash mismatch; reconcile deployment before preparing')
    if output.exists():
        raise ValueError('Candidate output already exists; preserve it')
    original = raw.decode()
    current_path = ROOT / 'leaderboard/src/worker.js'
    guest_path = ROOT / 'leaderboard/src/guest_leaderboard.mjs'
    current = current_path.read_text()
    guest = guest_path.read_text()
    import_line = "import { CommerceError, sha256 } from './commerce_providers.mjs';"
    guest_body = replace_once(guest, import_line, '')
    if re.search(r'^import\b', guest_body, re.M):
        raise ValueError('Guest module gained unreviewed dependencies')
    names = ['registerGuest', 'guestScoreIdentity', 'deleteGuest']
    if re.findall(r'^export async function (\w+)', guest_body, re.M) != names:
        raise ValueError('Unexpected guest module exports')
    if any(re.search(r'\b(?:function|var|const|let)\s+' + name + r'\b', original) for name in names):
        raise ValueError('Guest export collides with live Worker')
    guest_body = guest_body.replace('export async function ', 'async function ')
    # Existing live CommerceError and SHA256 are reused, not copied from the
    # development commerce graph. IIFE isolates all guest-private constants.
    addition = ('const { registerGuest, guestScoreIdentity, deleteGuest } = (() => {\n'
                + guest_body + '\nreturn { registerGuest, guestScoreIdentity, deleteGuest };\n})();\n')
    candidate = addition + original
    replacements = []
    transferred = {}
    for name in ['handleLeaderboard', 'handleSubmit']:
        old = function(original, name).group()
        new = function(current, name).group()
        candidate = replace_once(candidate, old, new)
        replacements.append((old, new))
        transferred[name] = digest(new.encode())
    health = '      if (url.pathname === "/api/health") return json({ ok: true });'
    routes = '''
      if (url.pathname === "/api/guests" && request.method === "POST") {
        const response = json(await registerGuest(env, request), 201);
        response.headers.set("Cache-Control", "no-store");
        return response;
      }
      if (url.pathname === "/api/guests/me" && request.method === "DELETE") {
        return json(await deleteGuest(env, request));
      }'''
    changes = [(health, health + routes),
        ('"Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS"',
         '"Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS"'),
        ('    } catch (e) {\n      return json({ error: "internal" }, 500);\n    }\n  }\n};',
         '    } catch (e) {\n      if (e instanceof CommerceError && e.code.startsWith("guest_"))\n'
         '        return json({ error: e.code }, e.status);\n'
         '      return json({ error: "internal" }, 500);\n    }\n  }\n};')]
    for old, new in changes:
        candidate = replace_once(candidate, old, new)
        replacements.append((old, new))
    # Full byte-for-byte inverse proves no incidental live edit outside the
    # named additions, two handlers, DELETE preflight and guest-only error map.
    restored = candidate.removeprefix(addition)
    for old, new in reversed(replacements):
        restored = replace_once(restored, new, old)
    if restored != original:
        raise ValueError('Unapproved change outside guest-only patch')
    preserved = {}
    for name in re.findall(r'^(?:async )?function (\w+)\(', original, re.M):
        if name in transferred:
            continue
        text = function(original, name).group()
        if function(candidate, name).group() != text:
            raise ValueError('Live function changed: ' + name)
        preserved[name] = digest(text.encode())
    scheduled = original[original.index('  async scheduled('):original.index('  async fetch(request, env) {')]
    if candidate.count(scheduled) != 1:
        raise ValueError('Live scheduled handler changed')
    for forbidden in ['handleCommerce', '/stripe/', 'COMMERCE_APPLE_SALES_ENABLED', 'reconcileRevenueCat']:
        if forbidden not in original and forbidden in candidate:
            raise ValueError('Unreleased commerce implementation leaked into candidate')
    output.mkdir(parents=True)
    source_path = output / 'worker-source.mjs'
    source_path.write_text(candidate)
    bundle_path = output / 'worker.mjs'
    result = subprocess.run(['node', '-e', '''
const esbuild = require(process.argv[1]);
const result = esbuild.buildSync({entryPoints:[process.argv[2]],outfile:process.argv[3],
  bundle:true,format:'esm',platform:'neutral',target:'es2022',logLevel:'silent',metafile:true});
console.log(JSON.stringify({inputs:Object.keys(result.metafile.inputs)}));
''', str(esbuild), str(source_path.resolve()), str(bundle_path.resolve())],
        cwd=ROOT, capture_output=True, text=True, check=True)
    bundled_inputs = json.loads(result.stdout)['inputs']
    if [Path(p).resolve() for p in bundled_inputs] != [source_path.resolve()]:
        raise ValueError('Unexpected additional module in scoped bundle')
    migration = (ROOT / 'leaderboard/migrations/0010_guest_leaderboard.sql').read_bytes()
    (output / '0010_guest_leaderboard.sql').write_bytes(migration)
    receipt = {'assignment': 'WW-GUEST-BACKEND r3', 'status': 'prepared_not_deployed',
        'baseline_path': str(baseline.resolve()), 'baseline_sha256': BASELINE_SHA256,
        'baseline_version': BASELINE_VERSION, 'preserved_functions': preserved,
        'scheduled_handler_sha256': digest(scheduled.encode()),
        'full_inverse_patch_matches_baseline': True,
        'transferred_functions': transferred,
        'guest_source_sha256': digest(guest.encode()), 'development_worker_sha256': digest(current.encode()),
        'reused_live_dependencies': ['CommerceError', 'sha256'],
        'source_sha256': digest(source_path.read_bytes()), 'bundle_sha256': digest(bundle_path.read_bytes()),
        'migration_sha256': digest(migration), 'bundled_inputs': bundled_inputs,
        'allowed_changes': ['guest module closure', 'handleLeaderboard', 'handleSubmit',
            'POST /api/guests', 'DELETE /api/guests/me', 'DELETE CORS', 'guest-only error mapping'],
        'required_new_binding': 'GUEST_RATE_LIMITER',
        'configuration_owner': 'Coordinator; preserve live bindings/vars/secrets/routes/cron; separate staging DB',
        'production_mutations': 0, 'runtime_validation': 'pending separate scoped-candidate receipt'}
    (output / 'preparation.json').write_text(json.dumps(receipt, indent=2) + '\n')
    return receipt


def prepare_staging_v2(deployed_bundle, output, esbuild=CACHED_ESBUILD, deployment_receipt=None):
    """Wrap the exact deployed guest Worker; never bundle development commerce.

    The new staging-v2 service shares staging D1 but has a distinct Worker name
    and a mandatory test-access header. Legacy staging and production bytes are
    not changed by this preparation step.
    """
    base = deployed_bundle.read_bytes()
    if digest(base) != DEPLOYED_GUEST_BUNDLE_SHA256:
        raise ValueError('Deployed guest Worker bundle hash mismatch')
    deployment_path = (deployment_receipt or ROOT / 'docs/review/guest-leaderboard-20261024/'
                       'production-backend-deployment.json')
    deployment = json.loads(deployment_path.read_text())
    if (deployment.get('state') != 'deployed_read_verified' or
            deployment.get('version_id') != DEPLOYED_GUEST_VERSION or
            deployment.get('candidate_sha256') != digest(base)):
        raise ValueError('Live deployment receipt does not match bundled base')
    if output.exists():
        raise ValueError('Candidate output already exists; preserve it')
    access = (ROOT / 'leaderboard/src/staging_access.mjs').read_bytes()
    output.mkdir(parents=True)
    (output / 'base-worker.mjs').write_bytes(base)
    (output / 'staging_access.mjs').write_bytes(access)
    entry = ("import base from './base-worker.mjs';\n"
             "import { createStagingWorker } from './staging_access.mjs';\n"
             "export default createStagingWorker(base);\n")
    (output / 'entry.mjs').write_text(entry)
    bundle = output / 'worker.mjs'
    result = subprocess.run(['node', '-e', '''
const esbuild = require(process.argv[1]);
const result = esbuild.buildSync({entryPoints:[process.argv[2]],outfile:process.argv[3],
  bundle:true,format:'esm',platform:'neutral',target:'es2022',logLevel:'silent',metafile:true});
console.log(JSON.stringify({inputs:Object.keys(result.metafile.inputs)}));
''', str(esbuild), str((output / 'entry.mjs').resolve()), str(bundle.resolve())],
        cwd=ROOT, capture_output=True, text=True, check=True)
    inputs = {str(Path(path).resolve()) for path in json.loads(result.stdout)['inputs']}
    expected = {str((output / name).resolve()) for name in
                ('entry.mjs', 'base-worker.mjs', 'staging_access.mjs')}
    if inputs != expected:
        raise ValueError('Unexpected source included in staging-v2 bundle')
    receipt = {
        'assignment': 'WW51-SERVER-r1', 'status': 'prepared_not_deployed',
        'source_version': DEPLOYED_GUEST_VERSION,
        'deployed_guest_bundle_sha256': digest(base),
        'test_access_source_sha256': digest(access),
        'entry_sha256': digest(entry.encode()), 'bundle_sha256': digest(bundle.read_bytes()),
        'bundled_inputs': sorted(inputs),
        'worker_name': 'waddle-wars-leaderboard-staging-v2',
        'database_id': 'e85dfb21-319f-4daf-be7a-a2e4b3deb159',
        'required_secret_name': 'STAGING_TEST_ACCESS_SECRET',
        'existing_staging_and_production_mutations': 0,
        'runtime_validation': 'pending',
    }
    (output / 'preparation.json').write_text(json.dumps(receipt, indent=2) + '\n')
    return receipt


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--esbuild', default=CACHED_ESBUILD)
    parser.add_argument('--staging-v2', action='store_true',
                        help='Wrap pinned deployed guest bundle for new guarded staging Worker')
    args = parser.parse_args()
    result = (prepare_staging_v2(args.baseline, args.output, args.esbuild) if args.staging_v2
              else prepare(args.baseline, args.output, args.esbuild))
    keys = ['status', 'bundle_sha256'] + (['deployed_guest_bundle_sha256'] if args.staging_v2
                                         else ['baseline_sha256', 'full_inverse_patch_matches_baseline'])
    print(json.dumps({key: result[key] for key in keys}))

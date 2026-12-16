#!/usr/bin/env python3
"""Stage a verified immutable Web build; promote only with browser/gallery receipts."""
from pathlib import Path, PurePosixPath
from urllib.parse import quote
import argparse, concurrent.futures, datetime, hashlib, json, mimetypes, os, re, subprocess
import native_release as release_channels
ROOT=Path(__file__).resolve().parents[2]
WRANGLER=ROOT/'leaderboard/node_modules/.bin/wrangler'
CONFIG=ROOT/'web-host/wrangler.toml'

def sha(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()

def run(args, log):
    log.parent.mkdir(parents=True, exist_ok=True)
    p=subprocess.run([str(x) for x in args],cwd=ROOT,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    log.write_bytes(p.stdout)
    if p.returncode:raise RuntimeError(f'Command failed; inspect {log}')

def wrangler_executable():
    override = os.environ.get('WW_WRANGLER')
    if override is None:
        return WRANGLER
    path = Path(override)
    if not path.is_absolute() or not path.is_file() or not os.access(path, os.X_OK):
        raise ValueError('WW_WRANGLER must name an absolute executable file')
    return path

def validate_manifest(build, manifest):
    """Check the complete tree before any remote write, including nested files."""
    build_id = manifest['build_id']
    if not re.fullmatch(r'[A-Za-z0-9._-]{1,64}', build_id) or build_id in ('.', '..'):
        raise ValueError('Invalid build identifier')
    prefix = f'releases/{build_id}/'
    if manifest['prefix'] != prefix:
        raise ValueError('Release prefix does not match build identity')
    files = manifest['files']
    for name, row in files.items():
        relative = PurePosixPath(name)
        if (not name or relative.is_absolute() or relative.as_posix() != name
                or any(part in ('.', '..') for part in relative.parts) or '\\' in name
                or row['key'] != prefix+name):
            raise ValueError(f'Unsafe release object path: {name}')
        path = build/name
        if (path.is_symlink() or not path.is_file()
                or not path.resolve().is_relative_to(build.resolve())):
            raise ValueError(f'Missing or unsafe release file: {name}')
        if path.stat().st_size != row['bytes'] or sha(path) != row['sha256']:
            raise ValueError(f'Release file changed: {name}')
    actual = set()
    for path in build.rglob('*'):
        if path.is_symlink():
            raise ValueError(f'Symlink in release artifacts: {path}')
        if path.is_file():
            actual.add(path.relative_to(build).as_posix())
    if actual != set(files):
        raise ValueError('Release inventory does not match complete artifact tree')
    uploads = manifest['upload_names']
    if len(uploads) != len(set(uploads)):
        raise ValueError('Upload inventory must not contain duplicates')
    split_pack = 'index.pck.parts.json' in files
    expected_uploads = set(files) - ({'index.pck'} if split_pack else set())
    if set(uploads) != expected_uploads:
        raise ValueError('Upload inventory must include every artifact' + (' except reassembled index.pck' if split_pack else ''))
    if not {'index.html', 'index.pck'} <= set(files):
        raise ValueError('Release entrypoint or pack manifest missing')
    if not split_pack and files['index.pck']['bytes'] > 100 * 1024 * 1024:
        raise ValueError('Single-object pack exceeds 100 MiB upload limit')

def validate_public_leaderboard_candidate(candidate, manifest):
    """Both immutable staging and root promotion publish production-hosted bytes.

    Historical manifests remain readable by validate_manifest, but cannot be
    silently classified or written through a new publication operation.
    """
    required = {*release_channels.leaderboard_release_fields('production'), 'project_release_sha256'}
    if not required.issubset(manifest):
        raise ValueError('Production Web publication requires a complete explicit leaderboard channel binding')
    release_channels.verify_leaderboard_distribution(manifest, 'public_release')
    project = candidate/'project'
    settings = project/'project.godot'
    if (settings.is_symlink() or not settings.is_file()
            or not settings.resolve().is_relative_to(candidate.resolve())
            or not isinstance(manifest['project_release_sha256'], str)
            or not re.fullmatch(r'[0-9a-f]{64}', manifest['project_release_sha256'])
            or sha(settings) != manifest['project_release_sha256']):
        raise ValueError('Prepared production project differs from channel-bound candidate manifest')
    release_channels.verify_leaderboard_environment_binding(project, manifest, expected='production')

def verify_existing_release_object(row):
    """Return True only for a byte-identical existing object; 404 permits creation.

    Preflight every key before uploading any. This uses streamed readback rather
    than assuming an ETag is a content hash (multipart ETags need not be). The
    outer serialized publication batch remains required: Wrangler has no atomic
    put-if-absent option, so concurrent independent publishers are not supported.
    """
    url = 'https://play.waddlewars.io/' + quote(row['key'], safe='/')
    common = ['curl', '--silent', '--proto', '=https', '--max-redirs', '0',
              '--connect-timeout', '10', '-H', 'Accept-Encoding: identity',
              '-H', 'Cache-Control: no-cache']
    # No -L: redirects are not evidence that this release object is absent.
    head = subprocess.run(common + ['--head', '--max-time', '30', '--output', os.devnull,
                          '--write-out', '%{http_code}', url],
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=35)
    if head.returncode != 0:
        raise RuntimeError('Release preflight transport failed')
    if head.stdout == b'404':
        return False
    if head.stdout != b'200':
        raise RuntimeError('Unexpected release preflight response')
    hasher = hashlib.sha256()
    size = 0
    # curl writes only status to stderr; bytes stream into the hash, never a
    # duplicate local package. Bound both transfer duration and consumed bytes.
    process = subprocess.Popen(common + ['--fail', '--max-time', '120', '--max-filesize',
                               str(row['bytes']), '--write-out', '%{stderr}%{http_code}', url],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        while chunk := process.stdout.read(min(1024 * 1024, row['bytes'] + 1 - size)):
            size += len(chunk)
            if size > row['bytes']:
                raise ValueError('Immutable release object differs: ' + row['key'])
            hasher.update(chunk)
        code = process.wait(timeout=5)
        status = process.stderr.read(4)
        if code != 0 or status != b'200':
            raise RuntimeError('Release readback transport or HTTP response failed')
    finally:
        if process.poll() is None:
            process.kill()
            process.wait(timeout=5)
        process.stdout.close()
        process.stderr.close()
    if size != row['bytes'] or hasher.hexdigest() != row['sha256']:
        raise ValueError('Immutable release object differs: ' + row['key'])
    return True


def publish(candidate, mode, browser_receipt=None, gallery=None, expected_root=None):
    manifest_path=candidate/'candidate-artifacts.json'
    manifest_sha256=sha(manifest_path)
    manifest=json.loads(manifest_path.read_text())
    validate_public_leaderboard_candidate(candidate,manifest)
    build=candidate/'build'; logs=candidate/'deployment'; logs.mkdir(exist_ok=True)
    assert manifest['normal_audio'] and not manifest['qa_bridge'] and manifest['pack_reassembly_verified']
    validate_manifest(build,manifest)
    r2=[wrangler_executable(),'r2','object']
    if mode=='stage':
        existing = {name: verify_existing_release_object(manifest['files'][name])
                    for name in manifest['files']}
        def upload(name):
            row=manifest['files'][name]
            mime=({'wasm':'application/wasm','js':'application/javascript','pck':'application/octet-stream'}.get(name.rsplit('.',1)[-1]) or mimetypes.guess_type(name)[0] or 'application/octet-stream')
            if not existing[name]:
                run(r2+['put','waddle-wars-web/'+row['key'],'--remote','--config',CONFIG,'--file',build/name,'--content-type',mime],logs/(name+'.upload.log'))
            else:
                reuse_log = logs/(name+'.upload.log')
                reuse_log.parent.mkdir(parents=True, exist_ok=True)
                reuse_log.write_text('Reused byte-verified immutable release object; no overwrite.\n')
            path=logs/(name+'.download')
            run(['curl','--fail','--silent','--show-error','https://play.waddlewars.io/'+quote(row['key'],safe='/'),'-o',path],logs/(name+'.verify.log'))
            assert sha(path)==row['sha256'],f'Remote mismatch: {name}'
            path.unlink()
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:list(pool.map(upload,manifest['upload_names']))
        pack=logs/'verified.pck'
        run(['curl','--fail','--silent','--show-error','https://play.waddlewars.io/'+manifest['prefix']+'index.pck','-o',pack],logs/'pack-verify.log')
        assert sha(pack)==manifest['files']['index.pck']['sha256']
        assert sha(manifest_path)==manifest_sha256,'Candidate manifest changed during staging'
        validate_public_leaderboard_candidate(candidate,manifest)
        receipt={'build_id':manifest['build_id'],'manifest_sha256':manifest_sha256,'pack_sha256':sha(pack),'all_assets_verified':True,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat()}
        (logs/'verified.json').write_text(json.dumps(receipt,indent=2)+'\n'); pack.unlink()
        print('Staged and verified: https://play.waddlewars.io/'+manifest['prefix']+'index.html?sound=off')
    else:
        assert browser_receipt and gallery and expected_root,'Promotion requires browser, gallery, and expected root receipts'
        verification=json.loads((logs/'verified.json').read_text())
        assert verification['build_id']==manifest['build_id'] and verification['all_assets_verified']
        assert verification.get('manifest_sha256')==manifest_sha256,'Candidate differs from staged manifest'
        assert verification['pack_sha256']==manifest['files']['index.pck']['sha256']
        browser=json.loads(browser_receipt.read_text())
        assert browser['build_id']==manifest['build_id'] and browser['accepted']
        request=json.loads((gallery/'capture-request.json').read_text())
        assert request['end_fingerprint']==manifest['source_fingerprint'],'Candidate and gallery sources differ'
        # Revalidate gallery sources/captures immediately before live promotion.
        run(['/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3','tools/qa/gallery_iteration.py','delivery-delta','--dir',gallery],logs/'gallery-revalidation.log')
        before=logs/'root-before-switch.html'; after=logs/'root-after-switch.html'
        run(r2+['get','waddle-wars-web/index.html','--remote','--config',CONFIG,'--file',before],logs/'root-precheck.log')
        assert sha(before)==expected_root,'Production changed since precheck; inspect before replacing'
        assert sha(manifest_path)==manifest_sha256,'Candidate manifest changed before promotion'
        assert sha(build/'index.html')==manifest['files']['index.html']['sha256'],'Candidate entrypoint changed before promotion'
        validate_public_leaderboard_candidate(candidate,manifest)
        run(r2+['put','waddle-wars-web/index.html','--remote','--config',CONFIG,'--file',build/'index.html','--content-type','text/html; charset=utf-8'],logs/'root-promote.log')
        run(r2+['get','waddle-wars-web/index.html','--remote','--config',CONFIG,'--file',after],logs/'root-readback.log')
        assert sha(after)==manifest['files']['index.html']['sha256']
        (logs/'promoted.json').write_text(json.dumps({'build_id':manifest['build_id'],'manifest_sha256':manifest_sha256,'root_sha256':sha(after),'rollback_sha256':sha(before),'utc':datetime.datetime.now(datetime.timezone.utc).isoformat()},indent=2)+'\n')
        print('Production root switched and verified: '+manifest['build_id'])

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('mode',choices=['stage','promote']);p.add_argument('candidate',type=Path);p.add_argument('--browser-receipt',type=Path);p.add_argument('--gallery',type=Path);p.add_argument('--expected-root');a=p.parse_args();publish(a.candidate.resolve(),a.mode,a.browser_receipt,a.gallery,a.expected_root)

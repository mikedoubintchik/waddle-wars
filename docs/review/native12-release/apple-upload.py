from pathlib import Path
import os,json,hashlib,subprocess
import store_api as api
D=Path(__file__).parent
C=Path.home()/'Library/Application Support/WaddleWarsLaunchCandidates/ios-graphics12-b52/archive'
r=json.loads((C/'ipa-invocation.json').read_text())
assert r['state']=='ios_ipa_verified_offline'
a=r['artifact'];f=Path(a['path']);f=f if f.is_absolute() else C/f
assert hashlib.sha256(f.read_bytes()).hexdigest()==a['sha256']
existing=api.apple_api('/v1/builds?filter[app]=6818416048&filter[version]=52')
assert not existing['data'], 'Build52 already uploaded; reconcile'
c=json.loads((api.SECRETS/'apple-release.json').read_text());env=os.environ.copy();env['API_PRIVATE_KEYS_DIR']=str(Path(c['key_filepath']).parent)
with (D/'apple52-upload.log').open('w') as log:
 subprocess.run(['xcrun','altool','--upload-app','--type','ios','--file',str(f),'--apiKey',c['key_id'],'--apiIssuer',c['issuer_id']],env=env,stdout=log,stderr=subprocess.STDOUT,check=True)
(D/'apple52-upload.json').write_text(json.dumps({'status':'upload_command_succeeded_processing_pending','artifact':a},indent=2)+'\n')
print('Apple52 upload command succeeded; processing pending')

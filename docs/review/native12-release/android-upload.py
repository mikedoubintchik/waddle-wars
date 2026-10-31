from pathlib import Path
import json,hashlib
import store_api as api
D=Path(__file__).parent
C=Path('/Users/ninja/Library/Application Support/WaddleWarsLaunchCandidates/android-graphics12-production-b52')
r=json.loads((C/'receipt.json').read_text());f=C/r['artifact']['path']
assert r['state']=='android_upload_artifact_verified_offline' and r['version']=='1.2.0' and r['build_number']==52 and r['leaderboard_environment']=='production'
assert hashlib.sha256(f.read_bytes()).hexdigest()==r['artifact']['sha256']
base='/androidpublisher/v3/applications/'+api.PACKAGE
assert not (D/'google52-edit.json').exists()
e=api.google_api(base+'/edits','POST',{});(D/'google52-edit.json').write_text(json.dumps(e,indent=2)+'\n');eid=e['id']
old=api.google_api(base+'/edits/'+eid+'/bundles')
assert not any(x['versionCode']>=52 for x in old.get('bundles',[])), 'Build52 already exists; reconcile'
result=api.google_api('/upload'+base+'/edits/'+eid+'/bundles?uploadType=media','POST',f.read_bytes(),content_type='application/octet-stream',timeout=900)
assert result['versionCode']==52 and result['sha256']==r['artifact']['sha256']
(D/'android52-upload.json').write_text(json.dumps(result,indent=2)+'\n')
print('Android52 uploaded; exact SHA256 verified; edit uncommitted')

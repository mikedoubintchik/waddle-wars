from pathlib import Path
import hashlib,json
import store_api as api
D=Path(__file__).parent;M=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/native12-store-media');OLD=M.parent.parent/'store-media-20261024/upload'
e=json.loads((D/'google52-edit.json').read_text())['id'];base='/androidpublisher/v3/applications/'+api.PACKAGE+'/edits/'+e
assert json.loads((D/'android52-upload.json').read_text())['versionCode']==52
listing=api.google_api(base+'/listings/en-US');(D/'google-listing-before.json').write_text(json.dumps(listing,indent=2)+'\n')
files=[M/'google-phone-gameplay_0.png']+[OLD/('google-phone-'+n+'.png') for n in ['menu','customize','missions']]
assert all(p.is_file() for p in files)
api.google_api(base+'/listings/en-US/phoneScreenshots','DELETE')
images=[]
for p in files:
 r=api.google_api('/upload'+base+'/listings/en-US/phoneScreenshots?uploadType=media','POST',p.read_bytes(),content_type='image/png')
 assert r['image']['sha256']==hashlib.sha256(p.read_bytes()).hexdigest();images.append(r)
(D/'google52-images.json').write_text(json.dumps(images,indent=2)+'\n')
listing['video']='https://www.youtube.com/watch?v=Kle_26WcnsI'
api.google_api(base+'/listings/en-US','PUT',listing)
notes=json.loads((D/'store-preflight.json').read_text())['metadata_recommendation']['whats_new']
track={'track':'production','releases':[{'name':'1.2.0 (52)','versionCodes':['52'],'status':'completed','releaseNotes':[{'language':'en-US','text':notes}]}]}
api.google_api(base+'/tracks/production','PUT',track)
verified=api.google_api(base+'/tracks/production');assert verified['releases'][0]['versionCodes']==['52']
(D/'google52-track-before-commit.json').write_text(json.dumps(verified,indent=2)+'\n')
v=api.google_api(base+':validate','POST');(D/'google52-validated.json').write_text(json.dumps(v,indent=2)+'\n')
r=api.google_api(base+':commit?changesNotSentForReview=false','POST');(D/'google52-committed.json').write_text(json.dumps(r,indent=2)+'\n')
print('Google production52 commit accepted; submitted for review/processing')

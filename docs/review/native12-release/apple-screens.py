from pathlib import Path
import json,hashlib,subprocess,sys
D=Path(__file__).parent
M=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/native12-store-media')
helper='/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/docs/review/store-media-20261024/apple_media_upload.py'
sets=json.loads((D/'apple12-media-sets.json').read_text())['appScreenshotSets']
lookup={'APP_IPHONE_61':'phone','APP_IPHONE_DUO':'duo-inner','APP_IPAD_PRO_3GEN_129':'ipad'}
for item in sets:
 name=lookup[item['attributes']['screenshotDisplayType']];f=M/(name+'-gameplay_0.png')
 cmd=[sys.executable,helper,'--auth-helper',str(D/'store_api.py'),'upload','--kind','screenshot','--set-id',item['id'],'--file',str(f),'--sha256',hashlib.sha256(f.read_bytes()).hexdigest(),'--ledger',str(D/(name+'-upload-ledger.json')),'--execute']
 with (D/(name+'-upload.log')).open('w') as log:
  r=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT)
 assert r.returncode in (0,3),name+' upload failed; reconcile ledger'
 print(name,'uploaded or processing')

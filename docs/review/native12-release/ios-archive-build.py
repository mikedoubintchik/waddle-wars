import subprocess,json,hashlib
from pathlib import Path
D=Path('/Users/ninja/Fun/waddle-wars/docs/review/native12-release')
root=Path('/Users/ninja/Library/Application Support/WaddleWarsLaunchCandidates/ios-graphics12-b52')
(root/'archive').mkdir(mode=0o700,exist_ok=False)
recipe=json.loads((D/'native-recipe.json').read_text())
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
with (D/'ios-archive-build.log').open('w') as log:
 for entry in recipe['commands'][3:]:
  cmd=entry['argv'][:]
  cmd=[str(root/'candidate-r3') if x.endswith('/ios-graphics12-production-b52') else str(root/'archive') if x.endswith('/ios-graphics12-archive-b52') else x for x in cmd]
  if entry['stage']=='ios archive':
   receipt=root/'candidate-r3/receipt.json'
   data=json.loads(receipt.read_text())
   cmd=[sha(receipt) if x=='SHA256_OF_NEW_IOS_RECEIPT_AFTER_EXPORT' else data['source_sha256'] if x=='SOURCE_SHA256_FROM_NEW_IOS_RECEIPT' else x for x in cmd]
  if entry['stage']=='ios ipa':
   cmd=[sha(root/'archive/archive-verification-receipt.json') if x=='SHA256_OF_NEW_ARCHIVE_VERIFICATION_RECEIPT' else x for x in cmd]
  if entry['stage']=='ios export':
   subprocess.run(['/bin/cp','-cR',str(root/'candidate/project/.godot'),str(root/'candidate-r3/project/.godot')],check=True)
  log.write(entry['stage']+'\n');log.flush()
  subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,check=True)

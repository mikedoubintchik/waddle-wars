from pathlib import Path
import hashlib,json,os,re,subprocess
base=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/cache-v12')
roots=[base/x/'project' for x in ('failed-scope-check','staged-cache2-candidate')]
processes=subprocess.check_output(['ps','-axo','command='],text=True)
def free():
 s=os.statvfs(base);return s.f_bavail*s.f_frsize
before=free();removed=[];proof=[]
for root in roots:
 assert root.is_dir() and not root.is_symlink()
 assert not any(str(root) in line and ('Godot' in line or '--path' in line) for line in processes.splitlines())
 imported=root/'.godot/imported';eligible=set()
 for sidecar in root.rglob('*.import'):
  if '.godot' in sidecar.parts:continue
  source=Path(str(sidecar)[:-7])
  if not source.is_file() or source.is_symlink() or source.open('rb').read(100).startswith(b'version https://git-lfs'):continue
  refs=re.findall(r'"res://(\.godot/imported/[^"\n]+)"',sidecar.read_text())
  if not refs:continue
  proof.append({'source':str(source),'source_bytes':source.stat().st_size,'settings':str(sidecar),'settings_sha256':hashlib.sha256(sidecar.read_bytes()).hexdigest()})
  for ref in refs:
   dest=root/ref
   if dest.parent!=imported or dest.is_symlink():continue
   eligible.add(dest)
   eligible.add(dest.with_suffix('.md5'))
 for f in sorted(eligible):
  if f.is_file():
   removed.append({'path':str(f),'bytes':f.stat().st_size});f.unlink()
receipt={'status':'partial_cache_cleanup','removed_files':len(removed),'logical_bytes':sum(x['bytes'] for x in removed),'available_before':before,'available_after':free(),'remaining_whole_batches':[{'path':str(r.parent),'blocker':'Distinct failed/staged source, artifacts and receipts retained; whole-folder retirement awaits verified Drive preservation. No new backup created.'} for r in roots],'preserved':'All source/import settings, remaining unknown cache entries, current candidate and root warm cache, signed releases and previous production fallback.','proof':proof,'removed':removed}
receipt['actual_available_change_bytes']=receipt['available_after']-before
(base/'failed-import-cleanup.json').write_text(json.dumps(receipt,indent=2)+'\n')
print(json.dumps({k:receipt[k] for k in ['status','removed_files','logical_bytes','actual_available_change_bytes','available_after']}))

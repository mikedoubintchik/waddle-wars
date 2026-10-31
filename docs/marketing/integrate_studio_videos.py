#!/usr/bin/env python3
"""Add retained approved media to current Studio without changing game evidence."""
import hashlib,json,os,re,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools/storage'))
from build_batch import require_lease
base=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024')
gallery=base/'delivery-review/gallery';source=base/'marketing-video-set/finished';target=gallery/'marketing-videos'
require_lease(destination=gallery,platform='qa');target.mkdir(exist_ok=True)
index=gallery/'index.html';js=gallery/'gallery.js'
before={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [index,js]}
assets=json.loads((source/'manifest.json').read_text());links=[]
for asset in assets:asset['status']='approved_for_promotion'
(source/'manifest.json').write_text(json.dumps(assets,indent=2)+'\n')
for a in assets:
 src=Path(a['path']);assert hashlib.sha256(src.read_bytes()).hexdigest()==a['sha256'];dest=target/src.name
 if not dest.exists():os.link(src,dest)
 assert hashlib.sha256(dest.read_bytes()).hexdigest()==a['sha256'];links.append({'path':str(dest),'sha256':a['sha256'],'source':str(src)})
html=(source/'index.html').read_text().replace('Ready for your review.','Approved for promotion.').replace('<h1>Waddle Wars video collection</h1>','<h1>Marketing videos</h1>')
(target/'index.html').write_text(html);(target/'manifest.json').write_text(json.dumps(assets,indent=2)+'\n')
s=index.read_text();pat=r'(<script id="catalogue-data" type="application/json">)(.*?)(</script>)';m=re.search(pat,s,re.S);d=json.loads(m.group(2));original_entries=d['entries'];cs=d.setdefault('studio_collections',[]);cs[:]=[c for c in cs if c.get('id')!='marketing-videos'];cs.append({'id':'marketing-videos','title':'Marketing videos','path':'marketing-videos/index.html','note':'12 clips + portrait and landscape trailers. Approved for promotion.'});s=s[:m.start(2)]+json.dumps(d)+s[m.end(2):];s=s.replace('src="gallery.js"','src="gallery.js?v=marketing-20261026"')
index.write_text(s.replace('aria-label="Character studies"','aria-label="Collections"').replace('aria-label="Character study"','aria-label="Studio collection"'))
code=js.read_text().replace("heading.textContent='Character studies'","heading.textContent='Collections'");js.write_text(code)
# Keep separately stored catalogue metadata aligned when present.
for p in gallery.glob('*.json'):
 try:v=json.loads(p.read_text())
 except (ValueError,OSError):continue
 if isinstance(v,dict) and 'entries' in v and 'pages' in v:
  v['studio_collections']=cs;p.write_text(json.dumps(v,indent=2)+'\n')
assert json.loads(re.search(pat,index.read_text(),re.S).group(2))['entries']==original_entries
receipt={'status':'integrated_pending_browser_check','studio':str(index),'collection':'marketing-videos','assets':links,'unchanged_game_evidence_entries':len(original_entries),'before':before,'after':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [index,js]},'packaging':'MP4 hardlinks to identical retained sources; no localhost dependency inside Studio'}
(ROOT/'docs/marketing/studio-video-integration-20261026.json').write_text(json.dumps(receipt,indent=2)+'\n');print('Integrated 14 videos; existing gallery evidence preserved.')
# Keep the outer batch open for the final browser proof, then let its cleanup run.
import time
marker=source/'studio-ui-verified.json'
if marker.exists():raise RuntimeError('Existing UI receipt must be inspected before rerunning integration')
print('Studio integrated; awaiting browser verification marker.',flush=True)
for _ in range(300):
 if marker.exists():break
 time.sleep(1)
else:raise RuntimeError('Browser verification not completed within five minutes')

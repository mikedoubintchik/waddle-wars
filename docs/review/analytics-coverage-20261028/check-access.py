import sys,json,datetime as dt
from pathlib import Path
sys.path.insert(0,"/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/tools/analytics")
import collect_live as c
end=dt.datetime.now(dt.timezone.utc).date()
r={"observed_at":dt.datetime.now(dt.timezone.utc).isoformat()}
for name,fn in [("android_store",c.android_store),("ios_store",c.apple)]:
 try:r[name]={"status":"accessible",**fn(end-dt.timedelta(days=7),end)}
 except RuntimeError as e:r[name]={"status":"unavailable","error":str(e)}
p=Path("/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/analytics-reporting/store-access.json")
p.write_text(json.dumps(r,indent=2))
for k,v in r.items():
 if isinstance(v,dict):print(k,v.get("status"),v.get("error",v.get("coverage")))

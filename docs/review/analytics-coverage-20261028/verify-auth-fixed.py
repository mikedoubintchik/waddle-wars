import sys,unittest,datetime as dt,json
from pathlib import Path
sys.path.insert(0,"/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/tools/analytics")
import collect_live as c
import test_collect_live
r=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromModule(test_collect_live))
assert r.wasSuccessful()
end=dt.datetime.now(dt.timezone.utc).date()
result=c.android_store(end.replace(day=1),end)
assert len(result["files"])>=2, "Both monthly reports must be available"
assert any("/installs/" in f["name"] and f["rows"] for f in result["files"]), "Install rows must be downloaded"
assert any("/store_performance/" in f["name"] and f["rows"] for f in result["files"]), "Store performance rows must be downloaded"
Path("/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/analytics-reporting/android-verified.json").write_text(json.dumps({"observed_at":dt.datetime.now(dt.timezone.utc).isoformat(),**result},indent=2))
for f in result["files"]: print(f["name"],"rows",len(f["rows"]),"latest_date",f["latest_date"],"columns",list(f["rows"][0]))
print("Automatic authenticated Android install and store-performance download: PASS")

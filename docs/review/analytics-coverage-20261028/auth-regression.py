import sys,unittest
sys.path.insert(0,"/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/tools/analytics")
import test_collect_live
suite=unittest.TestSuite([test_collect_live.CoverageTests("test_google_install_overview_filters_dates_and_package")])
r=unittest.TextTestRunner(verbosity=2).run(suite)
assert len(r.failures)==1 and not r.errors, "Expected old credential-selection regression"
assert "google-play-reporting" in r.failures[0][1]
print("Expected regression reproduced: bulk report used denied release credential.")

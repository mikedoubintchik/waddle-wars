import importlib.util
import pathlib
import sqlite3
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("report", ROOT / "tools/analytics/report.py")
report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(report)


class ReportTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.db = pathlib.Path(self.temp.name) / "events.sqlite"
        self.con = sqlite3.connect(self.db)
        self.con.executescript((ROOT / "web-host/migrations/0001_analytics.sql").read_text())

    def tearDown(self):
        self.con.close()
        self.temp.cleanup()

    def event(self, id, date, event, install="alice", run=None, duration=None):
        self.con.execute("INSERT INTO analytics_events(event_id,received_at,event,session_id,install_id,consent,platform,build,environment,run_id,duration_ms) VALUES(?,?,?,?,?,'retention','web','test','production',?,?)",
                         (id, date + "T12:00:00.000Z", event, "s-" + date, install, run, duration))

    def test_retention_maturity_and_run_pairing(self):
        self.con.execute("INSERT INTO analytics_installations(platform,install_id,first_seen,last_seen) VALUES('web','alice','2026-10-01T12:00:00.000Z','2026-10-08T12:00:00.000Z')")
        self.con.execute("INSERT INTO analytics_installations(platform,install_id,first_seen,last_seen) VALUES('web','bob','2026-10-08T12:00:00.000Z','2026-10-08T12:00:00.000Z')")
        self.event("1", "2026-10-01", "session_start")
        self.event("2", "2026-10-02", "session_start")
        self.event("3", "2026-10-08", "run_start", run="r1")
        self.event("4", "2026-10-08", "run_end", run="r1", duration=10000)
        self.event("5", "2026-10-08", "run_end", run="orphan", duration=90000)
        self.event("6", "2026-10-08", "session_start", install="bob")
        self.con.commit()
        out = report.readout(self.db, "2026-10-01", "2026-10-09")
        web = out["platforms"]["web"]
        self.assertEqual(web["retention"]["day_7"], {"eligible": 1, "returned": 1, "rate": 1})
        self.assertEqual(web["retention"]["day_1"]["eligible"], 1)
        self.assertEqual(web["matched_run_ends"], 1)
        self.assertEqual(web["mean_ended_run_duration_ms"], 10000)
        self.assertEqual(out["stores"]["status"], "unavailable")
        later = report.readout(self.db, "2026-10-08", "2026-10-09")["platforms"]["web"]
        self.assertEqual(later["retention"]["day_7"]["eligible"], 1)
        self.assertEqual(later["retention"]["day_7"]["returned"], 1)

    def test_store_currency_and_duplicate_guard(self):
        path = pathlib.Path(self.temp.name) / "store.csv"
        header = "date,platform,metric,value,unit,source\n"
        path.write_text(header + "2026-10-01,ios,revenue,1.20,USD,App Store Connect\n2026-10-01,ios,revenue,2.30,EUR,App Store Connect\n")
        out = report.store_metrics(path, "2026-10-01", "2026-10-02")
        self.assertEqual(len(out["metrics"]), 2)
        path.write_text(header + "2026-10-01,ios,impressions,5,count,Apple\n" * 2)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            report.store_metrics(path, "2026-10-01", "2026-10-02")

    def test_homepage_clicks_do_not_inflate_game_sessions(self):
        self.event("cta", "2026-10-01", "cta_click")
        self.con.execute("UPDATE analytics_events SET source='reddit',medium='social',campaign='launch',destination='app_store',placement='hero' WHERE event_id='cta'")
        self.event("game", "2026-10-02", "app_open")
        self.event("start", "2026-10-02", "run_start", run="run")
        self.con.commit()
        web = report.readout(self.db, "2026-10-01", "2026-10-03")["platforms"]["web"]
        self.assertEqual(web["sessions"], 1)
        self.assertEqual(web["runs_per_observed_session"], 1)
        self.assertEqual(web["cta_clicks"][0]["campaign"], "launch")
        self.assertEqual(web["cta_clicks"][0]["destination"], "app_store")

    def test_missing_database_is_not_created(self):
        path = pathlib.Path(self.temp.name) / "missing.sqlite"
        with self.assertRaises(sqlite3.OperationalError):
            report.readout(path, "2026-10-01", "2026-10-02")
        self.assertFalse(path.exists())


if __name__ == "__main__":
    unittest.main()

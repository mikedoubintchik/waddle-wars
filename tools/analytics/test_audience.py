import datetime as dt
import sqlite3
import unittest
import audience

class AudienceTests(unittest.TestCase):
    def setUp(self):
        self.db=sqlite3.connect(':memory:');self.db.row_factory=sqlite3.Row
        self.db.executescript('CREATE TABLE analytics_events(platform TEXT,session_id TEXT,install_id TEXT,event TEXT,environment TEXT,received_at TEXT,build TEXT); CREATE TABLE analytics_installations(platform TEXT,install_id TEXT,first_seen TEXT,last_seen TEXT);')
        self.end=dt.datetime(2026,10,29,16,tzinfo=dt.timezone.utc)
    def tearDown(self): self.db.close()
    def add(self, identity, when, event='app_open', session='s', environment='production'):
        self.db.execute('INSERT INTO analytics_events VALUES(?,?,?,?,?,?,?)',('web',session,identity,event,environment,when,'live'))
    def query(self,sql,params): return [dict(r) for r in self.db.execute(sql,params)]
    def test_distinct_identity_not_events_sessions_or_anonymous(self):
        self.add('a','2026-10-29T15:00:00.000Z');self.add('a','2026-10-29T15:01:00.000Z',session='s2');self.add(None,'2026-10-29T15:02:00.000Z',session='anon')
        self.db.execute('INSERT INTO analytics_installations VALUES(?,?,?,?)',('web','a','2026-10-20T00:00:00.000Z','2026-10-29T15:01:00.000Z'))
        r=audience.readout(self.query,self.end)['platforms']['web_app']
        self.assertEqual(r['active_tracked_devices_24h'],1);self.assertEqual(r['new_tracked_devices_24h'],0);self.assertEqual(r['anonymous_sessions_24h'],1)
    def test_window_boundaries_qa_and_homepage_excluded(self):
        self.add('start','2026-10-28T16:00:00.000Z',session='start');self.add('end','2026-10-29T16:00:00.000Z',session='end');self.add('qa','2026-10-29T15:00:00.000Z',session='qa',environment='qa');self.add('site','2026-10-29T15:00:00.000Z',session='site',event='cta_click')
        self.db.execute('INSERT INTO analytics_installations VALUES(?,?,?,?)',('web','start','2026-10-28T16:00:00.000Z','2026-10-28T16:00:00.000Z'))
        r=audience.readout(self.query,self.end)
        self.assertEqual(r['platforms']['web_app']['active_tracked_devices_24h'],1)
        self.assertEqual(r['platforms']['web_app']['new_tracked_devices_24h'],1)
        self.assertIsNone(r['platforms']['website']['active_tracked_devices_24h'])
        self.assertIsNone(r['unique_people_total'])
    def test_missing_platform_not_zero_users(self):
        r=audience.readout(self.query,self.end)['platforms']['android']
        self.assertIsNone(r['active_tracked_devices_24h']);self.assertEqual(r['status'],'no_identity_evidence')
    def test_older_cohort_is_not_new_after_event_retention(self):
        self.add('a','2026-10-29T15:00:00.000Z')
        self.db.execute('INSERT INTO analytics_installations VALUES(?,?,?,?)',('web','a','2026-08-01T00:00:00.000Z','2026-10-29T15:00:00.000Z'))
        self.assertEqual(audience.readout(self.query,self.end)['platforms']['web_app']['new_tracked_devices_24h'],0)
    def test_same_identifier_on_two_platforms_not_deduplicated_people(self):
        self.add('a','2026-10-29T15:00:00.000Z')
        self.db.execute('INSERT INTO analytics_events VALUES(?,?,?,?,?,?,?)',('ios','ios-session','a','app_open','production','2026-10-29T15:00:00.000Z','native-test'))
        r=audience.readout(self.query,self.end)
        self.assertEqual(r['platforms']['web_app']['active_tracked_devices_24h'],1)
        self.assertEqual(r['platforms']['ios']['active_tracked_devices_24h'],1)
        self.assertIsNone(r['unique_people_total'])
    def test_dst_window_is_elapsed_24_hours(self):
        from zoneinfo import ZoneInfo
        r=audience.readout(self.query,dt.datetime(2026,11,1,12,tzinfo=ZoneInfo('America/New_York')))
        self.assertEqual(r['window']['start_inclusive'],'2026-10-31T17:00:00.000Z')
        self.assertEqual(r['window']['end_exclusive'],'2026-11-01T17:00:00.000Z')
    def migrate(self):
        from pathlib import Path
        self.db.executescript((Path(__file__).with_name('fixtures')/'analytics_surface_v2.sql').read_text())
    def test_surface_cohorts_separate_first_seen_and_legacy_web(self):
        self.add('legacy','2026-10-29T15:00:00.000Z')
        self.migrate()
        for surface,first in [('website','2026-10-29T14:00:00.000Z'),('web_app','2026-10-20T14:00:00.000Z')]:
            self.db.execute('INSERT INTO analytics_surface_installations VALUES(?,?,?,?)',(surface,'same-device',first,'2026-10-29T15:00:00.000Z'))
            self.db.execute('INSERT INTO analytics_events VALUES(?,?,?,?,?,?,?,?)',('web',surface,'same-device','website_visit' if surface=='website' else 'app_open','production','2026-10-29T15:00:00.000Z','live',surface))
        r=audience.readout(self.query,self.end)
        self.assertEqual(r['schema'],'surface_v2')
        self.assertEqual(r['platforms']['website']['new_tracked_devices_24h'],1)
        self.assertEqual(r['platforms']['web_app']['new_tracked_devices_24h'],0)
        self.assertEqual(r['platforms']['web_app']['active_tracked_devices_24h'],1)
        self.assertEqual(r['legacy_unclassified_web_events'],1)
    def test_retained_cohort_total_survives_event_expiry(self):
        self.migrate()
        self.db.execute('INSERT INTO analytics_surface_installations VALUES(?,?,?,?)',('ios','old','2026-08-01T00:00:00.000Z','2026-09-15T00:00:00.000Z'))
        r=audience.readout(self.query,self.end)['platforms']['ios']
        self.assertEqual(r['retained_tracked_devices_total'],1)
        self.assertEqual(r['active_tracked_devices_24h'],0)
        self.assertIsNone(r['total_users'])
    def test_aware_time_required(self):
        with self.assertRaises(ValueError):audience.readout(self.query,dt.datetime(2026,10,29))

if __name__=='__main__':unittest.main()

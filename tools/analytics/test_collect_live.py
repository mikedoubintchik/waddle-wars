import datetime as dt
import gzip
import hashlib
import json
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import collect_live as c

class CoverageTests(unittest.TestCase):
    def test_expired_cloudflare_oauth_is_refreshed_before_use(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            config=root/'Library/Preferences/.wrangler/config/default.toml'
            config.parent.mkdir(parents=True)
            config.write_text('oauth_token = "expired"\nexpiration_time = "2020-01-01T00:00:00Z"\n')

            def refresh(*args, **kwargs):
                config.write_text('oauth_token = "renewed"\nexpiration_time = "2099-01-01T00:00:00Z"\n')
                return subprocess.CompletedProcess(args[0], 0)

            with patch.dict(c.os.environ, {'CLOUDFLARE_API_TOKEN': ''}), \
                    patch.object(c.Path, 'home', return_value=root), \
                    patch('subprocess.run', side_effect=refresh) as command:
                self.assertEqual(c.cloudflare_token(), 'renewed')
            command.assert_called_once()

    def test_incomplete_and_invalid_windows_rejected(self):
        today=dt.datetime.now(dt.timezone.utc).date()
        for start,end in [(today,today),(today,today+dt.timedelta(days=1)),(today-dt.timedelta(days=32),today)]:
            with self.assertRaises(ValueError): c.collect(start,end)

    def test_failure_isolated_from_other_sources(self):
        with patch.object(c,'audience_snapshot',return_value={'platforms':{}}), patch.object(c,'website_traffic_24h',return_value={'marketing_edge_visits':0}),patch.object(c,'website_actions_24h',return_value={'tracked_site_visits':0}),patch.object(c,'website_to_game_24h',return_value={'tokenized_browser_clicks':0}),patch.object(c,'web_acquisition_24h',return_value={'by_page':[],'by_source':[],'by_country':[]}),patch.object(c,'website',side_effect=RuntimeError('HTTP 403')), patch.object(c,'gameplay',return_value={'rows':[]}),patch.object(c,'android',return_value={'rows':[]}),patch.object(c,'android_store',return_value={'files':[]}),patch.object(c,'apple',return_value={'rows':[]}):
            result=c.collect(dt.date(2026,10,25),dt.date(2026,10,26))
        self.assertEqual(result['sources']['website']['status'],'unavailable')
        self.assertEqual(result['sources']['website_to_game_24h']['status'],'accessible')
        self.assertEqual(result['sources']['web_acquisition_24h']['status'],'accessible')
        self.assertEqual(result['sources']['android_vitals']['status'],'accessible')

    def test_stale_google_data_is_not_queried_or_zero_filled(self):
        metadata={'freshnessInfo':{'freshnesses':[{'aggregationPeriod':'DAILY','latestEndTime':{'year':2026,'month':10,'day':19}}]}}
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'request',return_value=metadata) as request:
            result=c.android(dt.date(2026,10,25),dt.date(2026,10,28))
        self.assertEqual(request.call_count,2)
        self.assertEqual(result['crashRateMetricSet']['coverage'],'no_reportable_rows_not_zero_crashes')

    def test_google_rows_paginated_and_freshness_clamped(self):
        metadata={'freshnessInfo':{'freshnesses':[{'aggregationPeriod':'DAILY','latestEndTime':{'year':2026,'month':10,'day':27}}]}}
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'request',side_effect=[metadata,{'rows':[{'a':1}],'nextPageToken':'next'},{'rows':[{'a':2}]},metadata,{}]):
            result=c.android(dt.date(2026,10,25),dt.date(2026,10,28))
        self.assertEqual(len(result['crashRateMetricSet']['rows']),2)
        self.assertEqual(result['crashRateMetricSet']['queried_end_exclusive'],'2026-10-27')

    def test_graphql_errors_not_misrepresented_as_empty_traffic(self):
        with patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',return_value={'errors':[{}]}):
            result=c.website(dt.date(2026,10,25),dt.date(2026,10,26))
        self.assertEqual(result['status'],'unavailable')
        self.assertEqual(result['unavailable_dates'][0]['date'],'2026-10-25')

    def test_graphql_rate_budget_is_named_without_exposing_provider_body(self):
        reply={'errors':[{'message':'Query exceeded rate limit budget'}]}
        with patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',return_value=reply):
            with self.assertRaisesRegex(RuntimeError,'Cloudflare GraphQL rate limit'):
                c.website_day(dt.date(2026,11,8),dt.date(2026,11,9))

    def test_one_unavailable_website_chunk_preserves_other_days(self):
        with patch.object(c,'website_day',side_effect=[{'rows':[{'day':'2026-10-27'}]},RuntimeError('expired range')]):
            result=c.website(dt.date(2026,10,20),dt.date(2026,10,28))
        self.assertEqual(result['status'],'partial')
        self.assertEqual(result['rows'],[{'day':'2026-10-27'}])

    def test_website_prioritizes_latest_day_and_stops_at_rate_limit(self):
        calls=[]
        def source(start, end):
            calls.append((str(start),str(end)))
            if start==dt.date(2026,11,2):
                return {'rows':[{'dimensions':{'date':'2026-11-08'},'sum':{'visits':3}}]}
            raise RuntimeError('Cloudflare GraphQL rate limit')
        with patch.object(c,'website_day',side_effect=source):
            result=c.website(dt.date(2026,11,1),dt.date(2026,11,9))
        self.assertEqual(calls,[('2026-11-02','2026-11-09'),('2026-11-01','2026-11-02')])
        self.assertEqual(result['status'],'partial')
        self.assertEqual([x['date'] for x in result['unavailable_dates']],['2026-11-01'])
        self.assertEqual(len(result['rows']),1)

    def test_website_queries_seven_dates_in_one_bounded_request(self):
        start=dt.date(2026,11,2)
        end=dt.date(2026,11,9)
        with patch.object(c,'website_day',return_value={'rows':[]}) as request:
            result=c.website(start,end)
        request.assert_called_once_with(start,end)
        self.assertEqual(result['status'],'accessible')

    def test_website_query_has_bounded_row_limit(self):
        reply={'data':{'viewer':{'zones':[{'httpRequestsAdaptiveGroups':[]}]}}}
        with patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',return_value=reply) as request:
            c.website_day(dt.date(2026,11,2),dt.date(2026,11,9))
        self.assertIn('limit:100',request.call_args.args[2]['query'])

    def test_website_traffic_uses_rolling_window_and_separates_hosts(self):
        end=dt.datetime(2026,11,9,17,tzinfo=dt.timezone.utc)
        rows=[{'dimensions':{'date':'2026-11-09','clientRequestHTTPHost':'waddlewars.io'},'sum':{'visits':5}},
              {'dimensions':{'date':'2026-11-09','clientRequestHTTPHost':'www.waddlewars.io'},'sum':{'visits':1}},
              {'dimensions':{'date':'2026-11-09','clientRequestHTTPHost':'play.waddlewars.io'},'sum':{'visits':2}}]
        reply={'data':{'viewer':{'zones':[{'httpRequestsAdaptiveGroups':rows}]}}}
        with patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',return_value=reply) as request:
            result=c.website_traffic_24h(end)
        self.assertEqual(result['marketing_edge_visits'],6)
        self.assertEqual(result['play_edge_visits'],2)
        self.assertIn('2026-11-08T17:00:00.000Z',request.call_args.args[2]['query'])

    def test_website_actions_exclude_known_operator_and_label_click_intent(self):
        end=dt.datetime(2026,11,9,17,tzinfo=dt.timezone.utc)
        with tempfile.TemporaryDirectory() as directory:
            qa=Path(directory)/'identities.json'
            qa.write_text('{"website":"known-test-device"}')
            reply={'success':True,'result':[{'success':True,'results':[
                {'tracked_site_visits':2,'visit_sessions':2,'clicked_visit_sessions':1,
                 'app_store_clicks':1,'google_play_clicks':0,'play_browser_clicks':0}]}]}
            with patch.object(c,'WEBSITE_QA_ID_FILE',qa),patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',return_value=reply) as request:
                result=c.website_actions_24h(end)
        self.assertEqual(result['tracked_site_visits'],2)
        self.assertEqual(result['outbound_clicks'],{'app_store':1,'google_play':0,'play_browser':0})
        self.assertEqual(result['clicked_visit_sessions'],1)
        self.assertEqual(result['cta_click_through_rate'],0.5)
        self.assertTrue(result['known_operator_excluded'])
        self.assertIn('known-test-device',request.call_args.args[2]['params'])
        self.assertNotIn('known-test-device',str(result))
        self.assertIn('intent',result['definition'])

    def test_website_game_join_requires_order_expiry_same_session_and_non_operator(self):
        end=dt.datetime(2026,11,9,17,tzinfo=dt.timezone.utc)
        db=sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.row_factory=sqlite3.Row
        db.execute('''CREATE TABLE analytics_events (
            referral_id TEXT, received_at TEXT, surface TEXT, event TEXT,
            destination TEXT, environment TEXT, install_id TEXT, session_id TEXT,
            source TEXT, medium TEXT, campaign TEXT)''')
        def add(ref,clock,surface,event,install,session,destination=None):
            db.execute('INSERT INTO analytics_events VALUES (?,?,?,?,?,?,?,?,?,?,?)',
                (ref,'2026-11-09T'+clock+'.000Z',surface,event,destination,'production',
                 install,session,'reddit','social',None))
        for ref in 'abcegh':
            add(ref,'16:00:00','website','cta_click','site_real','site_'+ref,'play_browser')
        add('a','16:05:00','web_app','session_start','game_real','game_a')
        add('a','16:10:00','web_app','run_start','game_real','game_a')
        add('b','16:31:00','web_app','session_start','game_real','game_b')
        add('c','15:59:00','web_app','session_start','game_real','game_c')
        add('e','16:05:00','web_app','session_start','game_qa','game_e')
        add('g','16:05:00','web_app','session_start','game_real','game_g')
        add('g','16:10:00','web_app','run_start','game_real','different_session')
        add('h','16:05:00','web_app','session_start','game_real','game_h')
        add('h','16:10:00','web_app','run_start','other_install','game_h')
        add('operator','16:00:00','website','cta_click','site_qa','site_qa','play_browser')
        add('store','16:00:00','website','cta_click','site_real','site_store','app_store')
        def query(_url,_token,payload):
            rows=[dict(row) for row in db.execute(payload['sql'],payload['params'])]
            return {'success':True,'result':[{'success':True,'results':rows}]}
        with tempfile.TemporaryDirectory() as directory:
            qa=Path(directory)/'identities.json'
            qa.write_text('{"website":"site_qa","web_app":"game_qa"}')
            with patch.object(c,'WEBSITE_QA_ID_FILE',qa),patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',side_effect=query):
                result=c.website_to_game_24h(end)
        self.assertEqual(result['tokenized_browser_clicks'],6)
        self.assertEqual(result['matched_game_starts'],3)
        self.assertEqual(result['matched_first_runs'],1)
        self.assertEqual(result['click_to_game_start_rate'],0.5)
        self.assertEqual(result['click_to_first_run_rate'],1/6)
        self.assertTrue(result['known_operator_excluded'])

    def test_website_actions_and_game_join_exclude_multiple_operator_ids(self):
        end=dt.datetime(2026,11,9,17,tzinfo=dt.timezone.utc)
        db=sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.row_factory=sqlite3.Row
        db.execute('''CREATE TABLE analytics_events (
            referral_id TEXT, received_at TEXT, surface TEXT, event TEXT,
            destination TEXT, environment TEXT, install_id TEXT, session_id TEXT,
            source TEXT, medium TEXT, campaign TEXT)''')
        def add(ref,clock,surface,event,install,session,destination=None):
            db.execute('INSERT INTO analytics_events VALUES (?,?,?,?,?,?,?,?,?,?,?)',
                (ref,'2026-11-09T'+clock+'.000Z',surface,event,destination,'production',
                 install,session,'reddit','social',None))
        add('real','16:00:00','website','cta_click','site_real','site_real','play_browser')
        add('real','16:05:00','web_app','session_start','game_real','game_real')
        add('real','16:10:00','web_app','run_start','game_real','game_real')
        add('op1','16:00:00','website','cta_click','site_qa_1','site_op1','play_browser')
        add('op2','16:00:00','website','cta_click','site_qa_2','site_op2','play_browser')
        add('op_g','16:00:00','website','cta_click','site_real','site_opg','play_browser')
        add('op_g','16:05:00','web_app','session_start','game_qa_2','game_opg')
        add('op_r','16:00:00','website','cta_click','site_real','site_opr','play_browser')
        add('op_r','16:05:00','web_app','session_start','game_real','game_opr')
        add('op_r','16:10:00','web_app','run_start','game_qa_1','game_opr')
        def query(_url,_token,payload):
            rows=[dict(row) for row in db.execute(payload['sql'],payload['params'])]
            return {'success':True,'result':[{'success':True,'results':rows}]}
        with tempfile.TemporaryDirectory() as directory:
            qa=Path(directory)/'identities.json'
            qa.write_text(json.dumps({
                'website':'site_qa_1',
                'website_ids':['site_qa_1','site_qa_2'],
                'web_app':'game_qa_1',
                'web_app_ids':['game_qa_1','game_qa_2'],
            }))
            with patch.object(c,'WEBSITE_QA_ID_FILE',qa),patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',side_effect=query):
                join_res=c.website_to_game_24h(end)
                act_req={'success':True,'result':[{'success':True,'results':[
                    {'tracked_site_visits':1,'visit_sessions':1,'clicked_visit_sessions':1,
                     'app_store_clicks':0,'google_play_clicks':0,'play_browser_clicks':1}]}]}
            with patch.object(c,'WEBSITE_QA_ID_FILE',qa),patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',return_value=act_req) as req:
                act_res=c.website_actions_24h(end)
        self.assertEqual(join_res['tokenized_browser_clicks'],3)
        self.assertEqual(join_res['matched_game_starts'],2)
        self.assertEqual(join_res['matched_first_runs'],1)
        self.assertTrue(join_res['known_operator_excluded'])
        self.assertTrue(act_res['known_operator_excluded'])
        self.assertIn('site_qa_1',req.call_args.args[2]['params'])
        self.assertIn('site_qa_2',req.call_args.args[2]['params'])
        self.assertNotIn('site_qa_1',str(join_res)+str(act_res))
        self.assertNotIn('site_qa_2',str(join_res)+str(act_res))
        self.assertNotIn('game_qa_2',str(join_res))

    def test_web_acquisition_24h_aggregates_page_source_and_country_excluding_qa(self):
        with self.assertRaises(ValueError):
            c.web_acquisition_24h(dt.datetime(2026,12,17,12,0))
        end=dt.datetime(2026,12,17,18,0,tzinfo=dt.timezone.utc)
        db=sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.row_factory=sqlite3.Row
        db.execute('''CREATE TABLE analytics_events (
            received_at TEXT, surface TEXT, event TEXT, build TEXT,
            environment TEXT, install_id TEXT, session_id TEXT,
            source TEXT, country TEXT)''')
        def add(received_at,surface,event,build,install_id,session_id,source,country,env='production'):
            db.execute('INSERT INTO analytics_events VALUES (?,?,?,?,?,?,?,?,?)',
                (received_at,surface,event,build,env,install_id,session_id,source,country))
        # Production website + web_app events within 24h window
        add('2026-12-17T10:00:00.000Z','website','website_visit','homepage-analytics-v1','inst_1','s_1','itch','US')
        add('2026-12-17T10:01:00.000Z','website','cta_click','homepage-analytics-v1','inst_1','s_1','itch','US')
        add('2026-12-17T11:00:00.000Z','website','website_visit','leaderboard-v1','inst_2','s_2','x','CA')
        add('2026-12-17T12:00:00.000Z','website','website_visit','daily-trail-v1','inst_3','s_3',None,None)
        add('2026-12-17T12:05:00.000Z','web_app','session_start','web-1','inst_4','s_4','crazygames','DE')
        add('2026-12-17T12:06:00.000Z','web_app','run_start','web-1','inst_4','s_4','crazygames','FR')
        # Excluded: known operators, native ios, old event (>24h)
        add('2026-12-17T13:00:00.000Z','website','website_visit','leaderboard-v1','op_site_1','s_op1','reddit','GB')
        add('2026-12-17T13:05:00.000Z','web_app','session_start','web-1','op_game_1','s_op2','minireview','FR')
        add('2026-12-17T14:00:00.000Z','ios','app_open','ios-59','inst_ios','s_ios','direct',None)
        add('2026-12-16T17:59:59.000Z','website','website_visit','homepage-analytics-v1','inst_old','s_old','google','US')
        def query(_url,_token,payload):
            rows=[dict(row) for row in db.execute(payload['sql'],payload['params'])]
            return {'success':True,'result':[{'success':True,'results':rows}]}
        with tempfile.TemporaryDirectory() as directory:
            qa=Path(directory)/'identities.json'
            qa.write_text(json.dumps({
                'website':'op_site_1',
                'website_ids':['op_site_1'],
                'web_app':'op_game_1',
                'web_app_ids':['op_game_1'],
            }))
            with patch.object(c,'WEBSITE_QA_ID_FILE',qa),patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',side_effect=query):
                res=c.web_acquisition_24h(end)
        self.assertTrue(res['known_operator_excluded'])
        self.assertNotIn('op_site_1',str(res))
        self.assertNotIn('op_game_1',str(res))
        self.assertEqual(res['by_page'],[
            {'build':'homepage-analytics-v1','website_visits':1,'cta_clicks':1,'visit_sessions':1},
            {'build':'daily-trail-v1','website_visits':1,'cta_clicks':0,'visit_sessions':1},
            {'build':'leaderboard-v1','website_visits':1,'cta_clicks':0,'visit_sessions':1},
        ])
        self.assertEqual({r['source']:r for r in res['by_source']}, {
            'itch':{'source':'itch','events':2,'sessions':1,'website_visits':1,'cta_clicks':1,'web_app_sessions':0},
            'x':{'source':'x','events':1,'sessions':1,'website_visits':1,'cta_clicks':0,'web_app_sessions':0},
            'unknown':{'source':'unknown','events':1,'sessions':1,'website_visits':1,'cta_clicks':0,'web_app_sessions':0},
            'crazygames':{'source':'crazygames','events':2,'sessions':1,'website_visits':0,'cta_clicks':0,'web_app_sessions':1},
        })
        self.assertEqual(res['totals'],{
            'events':6,'sessions':4,'website_visits':3,'cta_clicks':1,'web_app_sessions':1,
        })
        self.assertEqual({r['country']:r for r in res['by_country']}, {
            'US':{'country':'US','events':2,'sessions':1,'website_visits':1,'cta_clicks':1,'web_app_sessions':0},
            'CA':{'country':'CA','events':1,'sessions':1,'website_visits':1,'cta_clicks':0,'web_app_sessions':0},
            'unknown':{'country':'unknown','events':1,'sessions':1,'website_visits':1,'cta_clicks':0,'web_app_sessions':0},
            'DE':{'country':'DE','events':1,'sessions':1,'website_visits':0,'cta_clicks':0,'web_app_sessions':1},
            'FR':{'country':'FR','events':1,'sessions':1,'website_visits':0,'cta_clicks':0,'web_app_sessions':1},
        })

    def test_web_funnel_30d_excludes_operator_web_app_ids_and_tracks_loader_stages(self):
        end=dt.datetime(2026,12,20,18,0,tzinfo=dt.timezone.utc)
        db=sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.row_factory=sqlite3.Row
        db.execute('''CREATE TABLE analytics_events (
            received_at TEXT, surface TEXT, event TEXT, build TEXT,
            environment TEXT, install_id TEXT, session_id TEXT,
            source TEXT, code TEXT, reason TEXT, duration_ms INTEGER)''')
        def add(ts,event,build,iid,sid,src='google',code=None,reason=None,dur=None):
            db.execute('INSERT INTO analytics_events VALUES (?,?,?,?,?,?,?,?,?,?,?)',
                (ts,'web_app',event,build,'production',iid,sid,src,code,reason,dur))
        # Operator QA runs (must be excluded!)
        add('2026-12-16T22:48:04.000Z','load_start','web-20261216','op_qa_1','s_op1','direct')
        add('2026-12-16T22:48:04.500Z','load_start','web-20261216','op_qa_1','s_op2','direct')
        add('2026-12-16T22:48:05.000Z','menu_ready','web-20261216','op_qa_1','s_op2','direct')
        # Real player who converts
        add('2026-12-17T10:00:00.000Z','load_start','web-20261216','u_1','s_1','google')
        add('2026-12-17T10:00:02.000Z','loader_stage','web-20261216','u_1','s_1','google',reason='loader_p25',dur=2000)
        add('2026-12-17T10:00:07.000Z','menu_ready','web-20261216','u_1','s_1','google')
        add('2026-12-17T10:00:20.000Z','run_start','web-20261216','u_1','s_1','google')
        # Real silent drop
        add('2026-12-20T00:05:08.000Z','load_start','web-20261216','u_2','s_2','google')
        # Direct WebGL2 missing
        add('2026-12-17T06:00:00.000Z','load_start','web-20261216','u_3','s_3','direct')
        add('2026-12-17T06:00:01.000Z','client_error','web-20261216','u_3','s_3','direct',code='loader',reason='loader_missing_webgl2')
        def query(_url,_token,payload):
            rows=[dict(row) for row in db.execute(payload['sql'],payload['params'])]
            return {'success':True,'result':[{'success':True,'results':rows}]}
        with tempfile.TemporaryDirectory() as directory:
            qa=Path(directory)/'identities.json'
            qa.write_text(json.dumps({'web_app':'op_qa_1','web_app_ids':['op_qa_1','op_qa_2']}))
            with patch.object(c,'WEBSITE_QA_ID_FILE',qa),patch.object(c,'cloudflare_token',return_value='test'),patch.object(c,'request',side_effect=query):
                res=c.web_funnel_30d(end)
        self.assertTrue(res['known_operator_excluded'])
        self.assertNotIn('op_qa_1',str(res))
        self.assertEqual(res['overall']['sessions'],3)
        self.assertEqual(res['overall']['load_starts'],3)
        self.assertEqual(res['overall']['menu_ready'],1)
        self.assertEqual(res['overall']['run_start_installs'],1)
        self.assertEqual(res['overall']['error_sessions'],1)
        self.assertEqual(res['overall']['silent_pre_menu_drops'],1)
        self.assertEqual(res['overall']['error_breakdown'],{'loader_missing_webgl2':1})
        self.assertEqual(res['overall']['loader_stage_counts'],{'loader_p25':1})
        self.assertEqual(res['latest_build_id'],'web-20261216')

    def test_utf16_and_gzipped_tsv_reports(self):
        self.assertEqual(c.report_rows('Date,Count\n2026-10-25,3\n'.encode('utf-16'))[0]['Count'],'3')
        self.assertEqual(c.report_rows(gzip.compress(b'Date\tCounts\n2026-10-25\t2\n'),'\t')[0]['Counts'],'2')

    def test_apple_corrections_replace_entire_date_partition(self):
        def row(day,n): return {'Date':day,'Counts':str(n),'App Apple Identifier':c.APPLE_APP}
        old=[row('2026-10-25',2),row('2026-10-25',3),row('2026-10-26',4)]
        new=[row('2026-10-25',6)]
        result=c.latest_apple_dates([('2026-10-28',new),('2026-10-27',old)],dt.date(2026,10,25),dt.date(2026,10,27))
        self.assertEqual(result['2026-10-25']['rows'],new)
        self.assertEqual(len(result['2026-10-26']['rows']),1)

    def test_apple_empty_ongoing_request_reports_pending(self):
        req={'data':[{'id':'r','attributes':{'accessType':'ONGOING','stoppedDueToInactivity':False}}]}
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'request',side_effect=[req,{'data':[]}]):
            result=c.apple(dt.date(2026,10,25),dt.date(2026,10,27))
        self.assertEqual(result['coverage'],'awaiting_first_reports')

    def test_apple_multiple_segments_download_and_checksum(self):
        data=gzip.compress(b'Date\tApp Apple Identifier\tCounts\n2026-10-25\t6818416048\t2\n')
        responses=[{'data':[{'id':'r','attributes':{'accessType':'ONGOING'}}]},
          {'data':[{'id':'report','attributes':{'name':'App Store Downloads'}}]},
          {'data':[{'id':'instance','attributes':{'processingDate':'2026-10-27'}}]},
          {'data':[{'attributes':{'url':'https://example.com/report','sizeInBytes':len(data),'checksum':hashlib.md5(data).hexdigest()}}]*2}]
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'request',side_effect=responses),patch.object(c,'download',return_value=data) as download:
            result=c.apple(dt.date(2026,10,25),dt.date(2026,10,27))
        self.assertEqual(len(result['reports']['App Store Downloads']['2026-10-25']['rows']),2)
        download.assert_called_with('https://example.com/report')

    def test_apple_standard_aliases_and_corrected_campaign_downloads_are_separate(self):
        start, end = dt.date(2026,11,20), dt.date(2026,11,21)
        catalog = ['App Store Downloads', 'App Downloads Standard', 'App Sessions Standard',
                   'App Store Discovery and Engagement Standard', 'App Downloads Detailed']
        def pages(url, token):
            if '/apps/' in url:
                return [{'id':'request', 'attributes':{'accessType':'ONGOING'}}]
            if '/analyticsReportRequests/' in url:
                return [{'id':name, 'attributes':{'name':name}} for name in catalog]
            raise AssertionError(url)
        def partitions(base, report_id, token, start, end):
            if report_id == 'App Store Downloads':
                raise AssertionError('An alias would duplicate the current standard report')
            rows = [{'Counts':'10'}] if report_id != 'App Downloads Detailed' else [
                {'Campaign':c.NATIVE_CAMPAIGN, 'Counts':'3', 'Download Type':'First-time download', 'Source Info':'private-referrer'},
                {'Campaign':'another campaign', 'Counts':'9'}]
            return {'2026-11-20':{'processing_date':'2026-11-21','rows':rows}}, '2026-11-21'
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'apple_pages',side_effect=pages),patch.object(c,'apple_daily_partitions',side_effect=partitions):
            result = c.apple(start,end)
        self.assertEqual(set(result['reports']),{'App Store Downloads','App Sessions','App Store Discovery and Engagement'})
        self.assertEqual(result['reports']['App Store Downloads']['2026-11-20']['rows'],[{'Counts':'10'}])
        supplement = result['native_campaign']['reports']
        matched = supplement['App Downloads Detailed']['days']['2026-11-20']
        self.assertEqual(matched['processing_date'],'2026-11-21')
        self.assertEqual(matched['rows'],[{'Campaign':c.NATIVE_CAMPAIGN,'Counts':'3','Download Type':'First-time download'}])
        self.assertEqual(supplement['App Store Discovery and Engagement Detailed']['coverage'],'report_unavailable')
        self.assertEqual(result['native_campaign']['conversions'], {
            'metric':'first_time_downloads', 'coverage':'reported_rows', 'daily':{'2026-11-20':3}, 'reported_count':3,
            'latest_reported_date':'2026-11-20', 'latest_source_date':'2026-11-20', 'latest_processing_date':'2026-11-21'})

    def test_apple_campaign_conversions_use_latest_disclosed_first_time_counts_only(self):
        start, end = dt.date(2026,11,19), dt.date(2026,11,22)
        def row(day, kind, count, campaign=c.NATIVE_CAMPAIGN):
            return {'Date':day, 'App Apple Identifier':c.APPLE_APP, 'Campaign':campaign, 'Download Type':kind, 'Counts':count}
        initial = [row('2026-11-19','First-time Download','7')]
        corrected = [
            row('2026-11-19','First-time Download','2'), row('2026-11-19','Redownload','30'),
            row('2026-11-20','First-time Download','0'), row('2026-11-20','First-time Download','1','other'),
            row('2026-11-21','Manual update','9')]
        partitions = c.latest_apple_dates([('2026-11-21',initial),('2026-11-22',corrected)],start,end)
        req = {'id':'r','attributes':{'accessType':'ONGOING'}}
        catalog = [{'id':'downloads','attributes':{'name':'App Downloads Detailed'}}]
        with patch.object(c,'signed_token',return_value='test'), patch.object(c,'apple_pages',side_effect=[[req],catalog]), patch.object(c,'apple_daily_partitions',return_value=(partitions,'2026-11-22')):
            conversions = c.apple(start,end)['native_campaign']['conversions']
        self.assertEqual(conversions['daily'],{'2026-11-19':2,'2026-11-20':0})
        self.assertEqual(conversions['reported_count'],2)
        self.assertEqual(conversions['latest_source_date'],'2026-11-21')
        self.assertEqual(conversions['latest_reported_date'],'2026-11-20')
        self.assertEqual(conversions['latest_processing_date'],'2026-11-22')

    def test_apple_failed_detailed_download_preserves_standard_report(self):
        req = {'id':'r','attributes':{'accessType':'ONGOING'}}
        reports = [{'id':name,'attributes':{'name':name}} for name in ('App Downloads Standard','App Downloads Detailed')]
        standard = {'2026-11-20':{'processing_date':'2026-11-21','rows':[{'Counts':'4'}]}}
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'apple_pages',side_effect=[[req],reports]),patch.object(c,'apple_daily_partitions',side_effect=[(standard,'2026-11-21'),RuntimeError('HTTP 403')]):
            result = c.apple(dt.date(2026,11,20),dt.date(2026,11,21))
        self.assertEqual(result['reports']['App Store Downloads'],standard)
        self.assertEqual(result['native_campaign']['reports']['App Downloads Detailed'],{'coverage':'unavailable','error':'HTTP 403'})
        self.assertEqual(result['native_campaign']['conversions']['coverage'],'unavailable')
        self.assertIsNone(result['native_campaign']['conversions']['reported_count'])

    def test_google_install_overview_filters_dates_and_package(self):
        name=f'stats/installs/installs_{c.APP}_202610_overview.csv'
        data=f'Date,Package name,Daily Device Installs\n2026-10-25,{c.APP},1\n2026-10-27,{c.APP},2\n'.encode('utf-16')
        with patch.object(c,'signed_token',return_value='test') as auth,patch.object(c,'request',return_value={'items':[{'name':name}]}),patch.object(c,'download',return_value=data):
            result=c.android_store(dt.date(2026,10,25),dt.date(2026,10,27))
        auth.assert_called_once_with('google-play-reporting','https://www.googleapis.com/auth/devstorage.read_only')
        self.assertEqual(len(result['files'][0]['rows']),1)
        self.assertEqual(result['files'][0]['latest_date'],'2026-10-27')

    def test_google_report_rejects_foreign_package(self):
        name=f'stats/installs/installs_{c.APP}_202610_overview.csv'
        data=b'Date,Package name\n2026-10-25,com.other.app\n'
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'request',return_value={'items':[{'name':name}]}),patch.object(c,'download',return_value=data):
            with self.assertRaisesRegex(RuntimeError,'Unexpected package'):
                c.android_store(dt.date(2026,10,25),dt.date(2026,10,27))

    def test_google_campaign_is_filtered_and_excluded_from_country_totals(self):
        def read(base,token,name,start,end):
            if 'traffic_source' not in name:
                return {'name':name,'rows':[{'Counts':'20'}]}
            return {'name':name,'latest_date':'2026-11-18','rows':[
                {'Date':'2026-11-18','UTM source':source,'UTM campaign':campaign,'Store listing acquisitions':count}
                for source,campaign,count in [('chatgpt',c.NATIVE_CAMPAIGN,'2'),('Other',c.NATIVE_CAMPAIGN,'4'),('chatgpt','different','8')]]}
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'google_store_file',side_effect=read):
            result = c.android_store(dt.date(2026,11,18),dt.date(2026,11,21))
        self.assertEqual(len(result['files']),3)
        self.assertTrue(any('_country.csv' in f['name'] and 'stats/installs/' in f['name'] for f in result['files']))
        report = result['native_campaign']['files'][0]
        self.assertEqual(result['native_campaign']['coverage'],'reported_campaign_rows')
        self.assertEqual(report['latest_date'],'2026-11-18')
        self.assertEqual([r['Store listing acquisitions'] for r in report['rows']],['2'])
        self.assertEqual(result['native_campaign']['conversions'], {
            'metric':'store_listing_acquisitions','coverage':'reported_rows','daily':{'2026-11-18':2},'reported_count':2,
            'latest_reported_date':'2026-11-18','latest_source_date':'2026-11-18','latest_processing_date':None})

    def test_google_campaign_preserves_readable_months_when_another_is_denied(self):
        def read(base,token,name,start,end):
            if '202611_traffic_source' in name:
                raise RuntimeError('HTTP 403')
            return {'name':name,'latest_date':None,'rows':[]}
        with patch.object(c,'signed_token',return_value='test'),patch.object(c,'google_store_file',side_effect=read):
            result = c.android_store(dt.date(2026,10,31),dt.date(2026,11,2))
        self.assertEqual(len(result['files']),6)
        campaign = result['native_campaign']
        self.assertEqual(campaign['errors'],{'202611':'HTTP 403'})
        self.assertEqual(campaign['coverage'],'partial')
        self.assertEqual(len(campaign['files']),1)
        self.assertEqual(campaign['conversions']['coverage'],'partial')
        self.assertIsNone(campaign['conversions']['reported_count'])

    def test_google_country_installs_collected_and_package_checked(self):
        import urllib.parse
        country_name = f'stats/installs/installs_{c.APP}_202612_country.csv'
        csv_text = (
            'Date,Package name,Country,Daily Device Installs,Daily User Installs,Active Device Installs,Install events\n'
            f'2026-12-10,{c.APP},US,1,1,2,1\n'
            f'2026-12-15,{c.APP},JP,2,2,3,2\n'
            f'2026-12-18,{c.APP},DE,4,4,5,4\n'
        ).encode('utf-16')
        def fake_request(url, token, data=None, form=False):
            if urllib.parse.urlencode({'prefix': country_name}) in url:
                return {'items': [{'name': country_name, 'updated': '2026-12-19T16:18:22.587Z'}]}
            return {'items': []}
        with patch.object(c, 'signed_token', return_value='test'), \
             patch.object(c, 'request', side_effect=fake_request), \
             patch.object(c, 'download', return_value=csv_text):
            result = c.android_store(dt.date(2026, 12, 12), dt.date(2026, 12, 17))
        self.assertEqual(len(result['files']), 1)
        f = result['files'][0]
        self.assertEqual(f['name'], country_name)
        self.assertEqual(f['latest_date'], '2026-12-18')
        self.assertEqual(f['latest_in_window_date'], '2026-12-15')
        self.assertEqual(len(f['rows']), 1)
        row = f['rows'][0]
        self.assertEqual(row['Country'], 'JP')
        self.assertEqual(row['Daily Device Installs'], '2')
        self.assertEqual(row['Daily User Installs'], '2')
        self.assertEqual(row['Active Device Installs'], '3')
        self.assertEqual(row['Install events'], '2')

    def test_google_store_isolates_inaccessible_country_file_and_preserves_campaign(self):
        country_name = f'stats/installs/installs_{c.APP}_202612_country.csv'
        overview_name = f'stats/installs/installs_{c.APP}_202612_overview.csv'
        traffic_name = f'stats/store_performance/store_performance_{c.APP}_202612_traffic_source.csv'
        def read(_base, _token, name, _start, _end):
            if name == country_name:
                raise RuntimeError('HTTP 403')
            if name == overview_name:
                return {'name': name, 'latest_date': '2026-12-15', 'latest_in_window_date': '2026-12-15', 'rows': [{'Date': '2026-12-15', 'Daily Device Installs': '0'}]}
            if name == traffic_name:
                return {'name': name, 'latest_date': '2026-12-15', 'latest_in_window_date': '2026-12-15', 'rows': [{'Date': '2026-12-15', 'UTM source': 'chatgpt', 'UTM campaign': c.NATIVE_CAMPAIGN, 'Store listing acquisitions': '1'}]}
            return None
        with patch.object(c, 'signed_token', return_value='test'), patch.object(c, 'google_store_file', side_effect=read):
            result = c.android_store(dt.date(2026, 12, 12), dt.date(2026, 12, 17))
        self.assertEqual(result['coverage'], 'partial')
        self.assertEqual(result['file_errors'], {country_name: 'HTTP 403'})
        self.assertEqual(len(result['files']), 1)
        self.assertEqual(result['files'][0]['name'], overview_name)
        self.assertEqual(result['native_campaign']['coverage'], 'reported_campaign_rows')
        self.assertEqual(result['native_campaign']['conversions']['reported_count'], 1)

    def test_disclosed_conversion_zero_and_unknown_are_distinct(self):
        cases = [
            ([], 'no_reportable_rows', {}, None),
            ([('2026-11-20','0')], 'reported_rows', {'2026-11-20':0}, 0),
            ([('2026-11-19','3'),('2026-11-20','2'),('2026-11-20',None)], 'partial', {'2026-11-19':3}, None),
        ]
        for observations, coverage, daily, total in cases:
            with self.subTest(observations=observations):
                counts = c.campaign_conversion_counts('store_listing_acquisitions',observations,'reported_campaign_rows','2026-11-20')
                self.assertEqual(counts['coverage'],coverage)
                self.assertEqual(counts['daily'],daily)
                self.assertEqual(counts['reported_count'],total)

if __name__=='__main__': unittest.main()

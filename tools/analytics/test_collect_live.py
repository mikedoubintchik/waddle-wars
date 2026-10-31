import datetime as dt
import gzip
import hashlib
import unittest
from unittest.mock import patch
import collect_live as c

class CoverageTests(unittest.TestCase):
    def test_incomplete_and_invalid_windows_rejected(self):
        today=dt.datetime.now(dt.timezone.utc).date()
        for start,end in [(today,today),(today,today+dt.timedelta(days=1)),(today-dt.timedelta(days=32),today)]:
            with self.assertRaises(ValueError): c.collect(start,end)

    def test_failure_isolated_from_other_sources(self):
        with patch.object(c,'audience_snapshot',return_value={'platforms':{}}), patch.object(c,'website',side_effect=RuntimeError('HTTP 403')), patch.object(c,'gameplay',return_value={'rows':[]}),patch.object(c,'android',return_value={'rows':[]}),patch.object(c,'android_store',return_value={'files':[]}),patch.object(c,'apple',return_value={'rows':[]}):
            result=c.collect(dt.date(2026,10,25),dt.date(2026,10,26))
        self.assertEqual(result['sources']['website']['status'],'unavailable')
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

    def test_one_unavailable_website_date_preserves_other_days(self):
        with patch.object(c,'website_day',side_effect=[RuntimeError('expired range'),{'rows':[{'day':'2026-10-26'}]}]):
            result=c.website(dt.date(2026,10,25),dt.date(2026,10,27))
        self.assertEqual(result['status'],'partial')
        self.assertEqual(result['rows'],[{'day':'2026-10-26'}])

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

if __name__=='__main__': unittest.main()

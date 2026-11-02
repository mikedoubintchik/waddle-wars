"""Read-only audience aggregates. Installation identities are not people.

Legacy website traffic cannot be separated from gameplay without explicit
surface instrumentation. Never infer visitor identities from IPs or sessions.
"""
import datetime as dt
from zoneinfo import ZoneInfo


def stamp(value):
    return value.astimezone(dt.timezone.utc).isoformat(timespec='milliseconds').replace('+00:00','Z')


def readout(query, end):
    if end.tzinfo is None or end.utcoffset() is None:
        raise ValueError('A timezone-aware reporting instant is required')
    end=end.astimezone(dt.timezone.utc)
    start=end-dt.timedelta(hours=24)
    columns={r['name'] for r in query('PRAGMA table_info(analytics_events)',[])}
    tables={r['name'] for r in query("SELECT name FROM sqlite_master WHERE type='table' AND name='analytics_surface_installations'",[])}
    if 'surface' in columns and 'analytics_surface_installations' in tables:
        return surface_readout(query,start,end)
    # Identify game sessions using actual game markers, never homepage CTA alone.
    sql='''WITH game_sessions AS (
      SELECT DISTINCT platform,session_id FROM analytics_events
      WHERE environment='production' AND received_at < ?
        AND event IN ('load_start','app_open','menu_ready','run_start')
    ), observed AS (
      SELECT e.* FROM analytics_events e JOIN game_sessions g
        ON e.platform=g.platform AND e.session_id=g.session_id
      WHERE e.environment='production' AND e.received_at < ?
    ) SELECT e.platform,
      COUNT(DISTINCT e.install_id) retained_observed_devices,
      COUNT(DISTINCT CASE WHEN e.received_at >= ? THEN e.install_id END) active_devices,
      COUNT(DISTINCT CASE WHEN e.received_at >= ? AND c.first_seen >= ? AND c.first_seen < ? THEN e.install_id END) new_devices,
      COUNT(DISTINCT CASE WHEN e.received_at >= ? AND e.install_id IS NULL THEN e.session_id END) anonymous_sessions,
      GROUP_CONCAT(DISTINCT e.build) observed_builds, MIN(e.received_at) retained_events_since, MAX(e.received_at) latest_event
      FROM observed e LEFT JOIN analytics_installations c
        ON e.platform=c.platform AND e.install_id=c.install_id
      GROUP BY e.platform'''
    a,b=stamp(start),stamp(end)
    rows=query(sql,[b,b,a,a,a,b,a])
    platforms={}
    for surface,platform in [('website',None),('web_app','web'),('ios','ios'),('android','android')]:
        row=next((r for r in rows if r['platform']==platform),None)
        identified=bool(row and row['retained_observed_devices'])
        platforms[surface]={
            'status': 'observed_identity_sample' if identified else ('surface_instrumentation_missing' if platform is None else 'no_identity_evidence'),
            'total_users':None,
            'retained_observed_devices':row['retained_observed_devices'] if identified else None,
            'new_tracked_devices_24h':row['new_devices'] if identified else None,
            'active_tracked_devices_24h':row['active_devices'] if identified else None,
            'anonymous_sessions_24h':row['anonymous_sessions'] if row else None,
            'retained_events_since':row['retained_events_since'] if row else None,
            'latest_event':row['latest_event'] if row else None,
            'observed_builds':sorted(row['observed_builds'].split(',')) if row and row['observed_builds'] else [],
            'current_release_collection_verified':False,
        }
    return {'schema':'legacy_v1','window':{'start_inclusive':a,'end_exclusive':b,
                     'local_start':start.astimezone(ZoneInfo('America/New_York')).isoformat(),
                     'local_end':end.astimezone(ZoneInfo('America/New_York')).isoformat()},
            'unique_people_total':None,'platforms':platforms,
            'caveats':[
                'Counts cover identified browser/installation events, not people; no cross-platform deduplication. Legacy opt-in and required-policy builds remain distinguishable by build.',
                'Retained observed devices is not a lifetime total: events expire after35days, cohorts after90days inactive.',
                'New means first observed under the applicable collection policy, not account signup or store installation.',
                'Anonymous sessions cannot be converted into unique users.',
                'Production-tagged QA may remain. No current-release verification is inferred from historical events.',
                'Website needs explicit visit/surface instrumentation; missing counts are not zero.'
            ]}


def surface_readout(query, start, end):
    a,b=stamp(start),stamp(end)
    rows=query("""SELECT e.surface,
        COUNT(DISTINCT e.install_id) retained_observed_devices,
        COUNT(DISTINCT CASE WHEN e.received_at >= ? THEN e.install_id END) active_devices,
        COUNT(DISTINCT CASE WHEN e.received_at >= ? AND e.install_id IS NULL THEN e.session_id END) anonymous_sessions,
        GROUP_CONCAT(DISTINCT e.build) observed_builds,
        MIN(e.received_at) retained_events_since, MAX(e.received_at) latest_event
        FROM analytics_events e WHERE e.environment='production' AND e.received_at < ? AND e.surface IS NOT NULL
        GROUP BY e.surface""",[a,a,b])
    cohorts=query("""SELECT surface,COUNT(*) retained_total,
        SUM(CASE WHEN first_seen >= ? THEN 1 ELSE 0 END) new_devices,
        MIN(first_seen) earliest_retained_first_seen
        FROM analytics_surface_installations WHERE first_seen < ? GROUP BY surface""",[a,b])
    unknown=query("SELECT COUNT(*) events FROM analytics_events WHERE environment='production' AND platform='web' AND surface IS NULL AND received_at < ?",[b])[0]['events']
    platforms={}
    for surface in ['website','web_app','ios','android']:
        r=next((r for r in rows if r['surface']==surface),{})
        c=next((r for r in cohorts if r['surface']==surface),{})
        identified=bool(c.get('retained_total') or r.get('retained_observed_devices'))
        platforms[surface]={
            'status':'observed_identity_sample' if identified else 'no_identity_evidence',
            'total_users':None,
            'retained_tracked_devices_total':c.get('retained_total') if identified else None,
            'retained_observed_devices':r.get('retained_observed_devices',0) if identified else None,
            'new_tracked_devices_24h':c.get('new_devices') if identified else None,
            'active_tracked_devices_24h':r.get('active_devices',0) if identified else None,
            'anonymous_sessions_24h':r.get('anonymous_sessions'),
            'earliest_retained_first_seen':c.get('earliest_retained_first_seen'),
            'retained_events_since':r.get('retained_events_since'),
            'latest_event':r.get('latest_event'),
            'observed_builds':sorted(r['observed_builds'].split(',')) if r.get('observed_builds') else [],
            'current_release_collection_verified':False,
        }
    return {'schema':'surface_v2','window':{'start_inclusive':a,'end_exclusive':b,
        'local_start':start.astimezone(ZoneInfo('America/New_York')).isoformat(),
        'local_end':end.astimezone(ZoneInfo('America/New_York')).isoformat()},
        'unique_people_total':None,'platforms':platforms,'legacy_unclassified_web_events':unknown,
        'caveats':[
            'Retained tracked devices are browser/installation identities, not people or lifetime users.',
            'Cohorts expire after90days inactive; events after35days. Storage/consent resets can create a new identity.',
            'Surface first-seen defines new; website and web app are distinct cohorts, never additive unique people.',
            'Legacy web without explicit surface is excluded and reported separately, not guessed.',
            'Production-tagged testing may remain; current released native collection needs separate verification.',
            'No identity evidence means unavailable, not zero users.'
        ]}

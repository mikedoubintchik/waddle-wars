# Noon audience reporting

`collect_live.py` includes `audience_24h`; `audience.py` runs aggregate-only,
read-only D1 queries. No player/session/installation identifiers leave D1.
The clock is an exact elapsed 24-hour interval, start inclusive/end exclusive,
with America/New_York display timestamps. DST days still use 24 elapsed hours.

Identity is a random installation/browser identifier, not a person/account.
Legacy builds use opt-in identity; the prepared required-policy update records
`required` mode explicitly and does not claim player consent. Production status
must come from the release receipt, not the presence of this code. Anonymous events cannot establish new or unique users.
Never combine platform counts into a deduplicated people total.

Legacy homepage emits CTA events without a visit/surface discriminator. Only
sessions with game markers enter game counts; website counts remain unavailable
until explicit website collection is verified. Cohorts provide first-seen dates,
so event expiry does not make a returning device appear new. Events expire after
35 days, cohorts after 90 days inactive. Retained observed devices therefore is
not lifetime total. Known production-tagged testing still requires separate
exclusion/evidence; historic native QA is not proof of current-build collection.

Validation: 21 collector/audience checks pass, including repeated sessions,
anonymous events, homepage CTA, QA, time boundaries, cross-platform IDs, and DST.
A real aggregate query succeeds; current data has two historical web identities,
one old iOS QA identity, and no Android identity evidence. These are diagnostic
samples, not customer totals. Runtime/website/native remediation remains with
Waddle Wars Orchestrator under WW-ANALYTICS-RUNTIME-20261028.

Surface migration integration: schema detection selects surface_v2 only when
both analytics_events.surface and analytics_surface_installations exist.
Explicit surfaces use separate first-seen cohorts; legacy unclassified web is
excluded and counted diagnostically. retained_tracked_devices_total counts
retained cohorts, including those whose events have expired, not lifetime people.
No migration/write is performed by reporting. The real live pre-migration
schema still uses legacy_v1 successfully. Two migration-fixture regressions
failed before integration and pass now; the actual0002 SQL is used in fixtures.

## Parked schema compatibility

`fixtures/analytics_surface_v2.sql` is a synthetic test fixture for the read-only audience reader. It is not a deployable migration. Surface migrations are integrated locally for the November2 release; deployment remains separately verified. Migration0003 preserves legacy rows while allowing explicit required-policy events. Legacy schema detection remains supported.

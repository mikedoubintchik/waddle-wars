# Analytics readout

This feature branch starts at `origin/main` commit
`f06658a2ba673b2748c988ce1732958f3619823b`. At the owner's direction, the newer
runtime was then imported from the selected implementation checkout; exact
paths, hashes, source identity, and exclusions are recorded in
`runtime-import.json`. Analytics is integrated into that imported source.
Production rollout remains separate from this local implementation.

## Run locally

Export the analytics D1 database through an authorized Cloudflare session, then
open the SQL export with SQLite to produce a local database. Do not commit
exports: they contain pseudonymous identifiers. `report.py` opens SQLite in
read-only mode and makes no network calls.

```sh
python3 tools/analytics/report.py --database /absolute/path/analytics.sqlite \
  --start 2026-10-16 --end 2026-10-23 \
  --store-csv /absolute/path/store-daily.csv
```

Windows use UTC calendar dates, inclusive start and exclusive end. Use windows
within the retained 35-day event history. Missing native events or missing store
exports mean unavailable coverage, not zero players. Check collection rollout,
consent, and endpoint health before interpreting a fall in events.

The output includes per-platform session event reach, menu-before-run sessions,
replay reach, runs per session, matched run ends and durations, reasons, loader
timing percentiles, error categories, acquisition sources, opted-in return
cohorts, and server-verified commerce totals by currency. Unmatched run ends do
not enter duration averages. Session reach is not an ordered funnel; the
menu-before-run metric requires receipt order but remains affected by retries.

Return cohorts measure installation IDs first observed after consent. They do
not measure unique humans, reinstall attribution, or all players. Day 1 and day
7 mean the exact following UTC calendar day. Cohorts enter the denominator when
their return-observation day falls within the completed report window; first
observation can precede the window. Clearing storage, turning collection off, and inactivity expiry
can reset identity. Consent selection can bias the cohort.

## Apple and Google data

Download daily reports from the owner's App Store Connect and Play Console
accounts. Normalize only daily additive metrics into this schema:

```csv
date,platform,metric,value,unit,source
2026-10-22,ios,impressions,10,count,App Store Connect daily export
2026-10-22,ios,first_time_downloads,1,count,App Store Connect daily export
2026-10-22,android,revenue,1.99,USD,Play Console daily export
```

Example rows are synthetic. Supported metrics: impressions, product_page_views,
first_time_downloads, redownloads, sessions, crashed_sessions, revenue, refunds.
Counts must be nonnegative integers. Money uses a separate ISO currency unit;
currencies are never combined. Money must use the same revenue basis across
days (for example developer proceeds); record that basis in the source label.
The report rejects overlapping daily metrics instead of double-counting them.
Covered days are shown per metric; omitted rows do not imply zero.

Do not feed dashboard cumulative totals, rolling active-user totals, or rates
into additive metrics. Do not combine Apple impressions with Google device
impressions as one comparable number. Preserve platform-specific definitions,
timezone, export date, and reporting lag alongside the CSV. Retention and
crash-free rates from store consoles require their actual denominator and
should remain separately labeled until normalized with equal coverage.

No credentials or automated store connection are provisioned by this branch.
Apple's expired browser session still requires the owner to sign in. This CLI
can be run weekly by an existing authorized reporting process; no schedule or
external publication is created here.

## Decisions supported

1. Check QA exclusions and event completeness before comparing releases.
2. Compare source-to-first-run reach before spending on acquisition.
3. Inspect menu-to-run, first finish, replay, and tutorial reach for onboarding.
4. Compare mature opted-in return cohorts by platform/build, with counts.
5. Diagnose load failures and timing by build before attributing churn to design.
6. Count verified purchases/refunds from the server ledger. Client intent is
   only a funnel signal and cannot establish revenue.
   Verified outcomes with unavailable amount/currency remain null and expose
   an unknown-amount count. Never substitute a catalogue price or zero revenue.

## Local verification

```sh
python3 -m unittest discover -s tests/analytics -p 'test_*.py' -v
node --test web-host/tests/analytics.test.mjs
```

Tests use temporary synthetic databases and never query production.

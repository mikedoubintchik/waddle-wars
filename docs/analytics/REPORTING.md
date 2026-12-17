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

### Loading diagnostics (1.2.0)

`client_error.code=loader` means the browser observed Godot's explicit fatal
startup notice. Generic JavaScript exceptions and unhandled rejections use
`runtime`, including before the first menu. Older builds conflated these cases;
do not retroactively identify the cause of their `loader` rows.

The later browser diagnostic bridge retains `code=runtime` and adds only a fixed
`reason` category: `runtime_<exception|rejection>_<pre_menu|post_menu>_<analytics|game|third_party|unknown>`.
The server validates the whole category and accepts it only for browser-game
runtime errors. `analytics` covers a separately loaded first-party analytics
script, `game` covers the first-party game page/loader script, and `third_party`
means an external script origin. An inline analytics-bridge exception may appear
as `game` because the browser attributes it to the game page. Rejections have
an `unknown` script bucket because their values are not
inspected. No exception text, stack, filename, URL or rejection value is sent.
At most three distinct runtime categories are queued per browser session.
Older rows without `reason` remain unclassified; category narrows the failing
area but does not establish the root cause of an individual exception.

For `code=loader`, the updated browser shell classifies Godot's local fatal startup notice into fixed `reason` categories (`loader_missing_webgl2`, `loader_missing_feature`, `loader_download`, `loader_wasm`, `loader_fs`, `loader_start`, `loader_unknown`) and attaches client-measured `duration_ms` without sending raw notice text, URLs, or stacks. The telemetry Worker also excludes known search and social crawlers server-side (returning `204` without storing `User-Agent` strings) so crawler disconnects do not inflate `web_app` device counts or `loader` failure alerts.

Scene recovery keeps `code=scene_load`. A watchdog expiry includes
`reason=timeout` and `duration_ms` for active loading time; scene-swap and
unexpected presentation failures use `reason=unknown`. Hidden-tab and native
background time no longer consumes the watchdog budget. QA lifecycle traces
also retain the local route and last completed work milestone; those paths and
arbitrary error text are not sent to analytics.

Android/iOS default consent is Off. Missing Android rows therefore cannot prove
transport failure or zero usage. Automated coverage exercises native enablement,
consent and QA gates, retry identity, timeout fields, and no-Origin ingestion
for both platforms. Live delivery remains a separately labeled emulator/device
observation; simulated Android payloads are not an Android runtime receipt.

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

## Browser asset cache (1.2 source)

The browser stores only immutable release `index.pck` bytes in Cache Storage, keyed by release URL. This is functional asset storage, independent of analytics consent; it does not store player data or identifiers. Current release plus one fallback are retained. Unversioned, cross-origin, query-bearing, authenticated, ranged and signaled requests bypass it. Storage denial, quota and slow cache sinks preserve normal network loading. The optional cache stream is bounded to 16 MiB; oversized/truncated streams never commit. Root HTML remains fresh; public versioned asset headers are immutable. Publication refuses to overwrite different existing release bytes under the serialized release workflow.

This changes only download reuse, not the187MB first-download payload. Browser eviction/private-mode limits can require another download. Browser QA must separately show cold full-byte load and warm cache hit with zero PCK network bytes; fixture passes alone are insufficient.

## Live coverage collector (October28 repair)

`tools/analytics/collect_live.py` reads aggregate data directly, without exporting
player identifiers. Run with the bundled Python (includes cryptography):

```sh
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 \
  tools/analytics/collect_live.py --start 2026-10-27 --end 2026-10-28
```

Use completed UTC dates, end exclusive, at most31 days. The collector reads the
existing Wrangler credential and existing release credentials from their private
local locations. Expired Wrangler OAuth is refreshed locally before Cloudflare
reads; no credential value is printed. It does not change permissions, consent,
store settings, app releases or analytics configuration. Provider failures are
isolated so all available sections remain reportable.

- Website traffic: `website_traffic_24h` reports estimated Cloudflare edge visits
  for `waddlewars.io`/`www.waddlewars.io` over the same rolling window as the
  audience readout. It reports `play.waddlewars.io` separately. Edge visits can
  include bots/QA and are not unique people. The completed-date `website` source
  remains available for dated context; never use zone-wide views as marketing traffic.
- Website actions: `website_actions_24h` reports tracked `website_visit` page
  loads and `cta_click` events by `play_browser`, `app_store`, and `google_play`.
  The known release-test identity is excluded when its receipt is available;
  other QA may remain. CTA clicks are outbound intent, not verified game starts
  or store installs. Do not divide edge visits by tracked clicks: sources and
  denominators differ. `cta_click_through_rate` uses tracked visit sessions with
  a same-session CTA click divided by tracked visit sessions in the same window.
  Website browser identities are diagnostics, not a primary marketing KPI.
- Website-to-game conversion: `website_to_game_24h` counts browser CTA clicks
  carrying a random one-navigation `ww_ref` token, then distinct tokens with a
  matching web-game `session_start` and a `run_start` in that same game session.
  The game strips the token from its URL where browser history permits. The
  website sends browser CTA events independently of queued page visits and
  waits up to 750 ms for a response on ordinary same-tab clicks. Modified
  or new-tab clicks use immediate keepalive delivery without delaying navigation;
  those and network failures can still undercount matches. The server-side join
  requires the game events after the click, within 30 minutes,
  with the same sanitized source/medium/campaign. Known website and game operator
  installation IDs are excluded. Rates divide matched tokens by tokenized
  browser clicks, never by edge visits or all historical clicks. A zero-token
  window has unavailable rates. These are observed client events, not verified
  humans, purchases, or store installs. Old events cannot be backfilled into
  matched conversions. Schema migration `web-host/migrations/0004_analytics_referral.sql`
  must precede the backend update; website and browser-game assets must ship
  together. Public browser privacy copy must ship before measurement is called live.
- Gameplay: D1 event/session aggregates for web, iOS and Android. Raw counts still
  include QA; use known exclusion receipts before claiming customer performance.
  Absent native rows remain unavailable consented coverage, not zero players.
- Android vitals: OAuth `playdeveloperreporting`, provider freshness, Los Angeles daily boundaries, version codes and pagination. Empty/stale rows are not zero crashes.
- Android installs/store performance: `devstorage.read_only` reads Waddle's install overview and store-performance country and traffic-source CSV files from the console-observed bucket `pubsite_prod_9132521315692749104`. UTF-16 decoding, completed-date filtering and package validation preserve daily source fields. Never combine alternate breakdown totals or sum installed-audience snapshots. Owner-approved account-wide permission was saved October28, but the Waddle release identity still returned403. Bulk reports now use the existing `chancey-fastlane` account credential with verified access to this same developer account, privately stored0600 as `google-play-reporting.json`. No new key or broader permission was created. OAuth remains `devstorage.read_only`; queries remain Waddle-only. Actual CSV header `Package name` is validated.12 tests and real install/store-performance downloads pass; see canonical `docs/review/analytics-coverage-20261028/android-access-fix.json`. Report freshness may lag several days; retain explicit latest-date labels.
- iOS: dedicated Sales and Reports key `PZKQ7L69ML`, private configuration `~/Library/Application Support/WaddleWarsSecrets/release/apple-analytics.json`, private key0600. Authorized one-time bootstrap used an existing Admin key in memory, not the scheduled job. Ongoing request `a459bd0f-488b-4230-ab02-9785a7764c10` created successfully. Reporting-key readback works. First reports may take1–2 days. Standard daily downloads, discovery/engagement, sessions and crashes are selected; all segments are downloaded with size/MD5 checks. A newer processing-date partition replaces all rows for an event date to avoid correction double-counting. Unique device/user columns must not be summed across dimensions. Apple opt-in sampling, privacy thresholds and2–5-day completeness limits apply.

- The mobile ad pilot uses the campaign name `ww_native_pilot`. Google Play's traffic-source export supplies store listing visitors and acquisitions for rows tagged with both this campaign and `utm_source=chatgpt`. Apple supplies campaign-level downloads and product page activity in its Detailed reports. Read the store's `native_campaign` result separately from overall totals. Use the reported dates and show missing or withheld results as unavailable. First runs in game telemetry have no ad campaign identifier.

  The noon report reads `native_campaign.conversions.daily` for each store. Apple counts first-time downloads and Google Play counts store listing acquisitions. A day appears only when the store discloses a count. The subtotal covers the disclosed days only. When store data arrives late, recheck the pilot dates even after they leave the usual seven-day window. For cost per acquisition, divide each mobile ad’s own spend by its positive store count only for matching, mature reporting dates. The Android campaign also contains earlier browser spend, so its campaign total cannot supply that calculation.

Noon automation now runs this collector directly with private credentials and no browser/manual-login fallback. Provider failures remain explicit and are retried on the next run. Routine read-only reporting is not build/QA production; new collector validation uses the serialized storage wrapper. Tests cover provider isolation, freshness, pagination, encoding, date/package filtering, Apple segments and date-partition correction replacement. Native consented runtime delivery and mature retention remain separate from store reporting.

## Automatic QA and Pre-Release Exclusions

- **Browser & Chrome Beta (`web/analytics.js`):** Automatically disables collection on `/releases/...` staged paths and when `qa`, `test`, `release_check`, `capture`, `headless`, or `qa_token` query parameters are present. Setting `?qa_persist=1` once in a browser profile stores `ww.analytics.qa.v1=1` in `localStorage` so plain production visits stay muted until cleared with `?qa_persist=0`.
- **Native test environments (`scripts/utilities/telemetry.gd`, `WaddlePlatform.kt`):** Automatically suppresses telemetry on iOS Simulator, `WADDLE_QA=1`, Google Play Firebase Test Lab (`firebase.test.lab`), and Android emulators unless `--allow-emulator-telemetry` is explicitly passed.
- **Unreleased store-review builds (`docs/analytics/native-release-windows.json`):** `audience.load_release_windows` and `audience.wrap_filtered_query` filter out events and devices first seen on an in-review build while `public_since_utc` is `null` (or before `public_since_utc`), so store review traffic drops cleanly without manual per-device ID hunting. Once a native build goes live on a store, set its `public_since_utc` timestamp in `docs/analytics/native-release-windows.json`.

# Analytics coverage repair

Owner request: repair missing website/app coverage and verify the web-error handoff.

## Findings and changes

- Cloudflare hostname traffic query works. October27 UTC: marketing apex39
  estimated visits /792 requests; www0 /271; web-game44 /645. Additional
  port-suffixed host rows remain separate. Includes bots/QA; not unique people.
  Earlier unavailable website reporting was a retrieval gap, not absent collection.
- Google release helper used androidpublisher OAuth scope. Requesting the existing
  account's playdeveloperreporting scope succeeds without permission changes.
  New collector uses that scope, checks provider freshness, paginates metrics and
  preserves denominators. Daily crash-data freshness initially ended October19;
  stale/empty data is not zero crashes. Downloads/acquisition exports added below; initial storage authorization remains pending.
- Apple reporting key created with explicit owner approval; API access works. Ongoing daily report generation enabled using an existing admin credential. New reporting key is used for the scheduled job; first report data pending.
- Custom native telemetry defaults Off. Lack of Android rows does not establish
  a transport defect. Previous installed-build51 emulator smoke failed to reach
  consent due to System UI ANR; no verified Android runtime-to-server delivery.
- Added implementation tools/analytics/collect_live.py and its focused tests;
  expanded docs/analytics/REPORTING.md. Only aggregate provider output is emitted.
  No runtime, consent, store release or backend collection configuration changed.

## Web-error verification

[Source verification](web-fix-verification.json) links released candidate manifest
and frozen source. web/analytics.js and telemetry.gd match the r2 fix hashes;
scene_router.gd subsequently changed but retains active-time watchdog accounting.
Current published release receipt identifies web-20261027-b3b378171249.

Orchestrator fixed a reproduced lifecycle timeout and error classification, with
r2 tests recorded. Historical production root causes remain unproven. A fresh D1
query observed four runtime errors in three sessions on this release on October28.
There is no recorded reason or stack in those privacy-bounded events. Do not
report all errors fixed or infer their cause from the generic runtime category.

## Automated store reporting setup

Apple Sales and Reports key `PZKQ7L69ML` created with owner approval, saved privately0600. Ongoing request `a459bd0f-488b-4230-ab02-9785a7764c10` enabled for app6818416048; reporting-key readback succeeds. New reports expected after1–2 days; no numerical iOS results yet.

Google console-observed bucket `pubsite_prod_9132521315692749104` contains Waddle install overview and store-performance country exports. Owner explicitly approved account-wide read-only bulk-report permission for the existing waddlewars-release service account. Saved state verified in UI; no financial/publishing permission added. Storage API still returns403, so this is an unresolved access gap, possibly propagation, not a verified connection.

Noon automation `waddle-wars-daily-performance` updated in place: noon America/New_York unchanged; direct private-credential collection, all four surfaces, no console/manual-login fallback. Missing data remains explicitly pending/unavailable. Next daily run automatically retries reads.

## Validation and remaining work

11/11 focused collector tests passed. D1, Android vitals and Apple report-request access passed; Apple report rows pending. Website initially passed, but final run returned partial daily query results; missing dates remain explicit, and a subsequent direct October27 query succeeded. Google bulk authorization remains403. Full live validation is incomplete. Failed batches reconciled with outputs preserved (`cleanup-stores.json`, `cleanup-final.json`), not represented as successful cleanup. See `store-setup.json` and implementation `build/analytics-reporting/provider-readback.json`. No push, remote CI, runtime build or deployment.

Remaining: verify Google storage access after permission propagation and first Apple report segments when generated; native consented runtime delivery remains a separate gap. Web runtime fixes are present in released source, but remaining generic errors need coordinator reproduction. Do not claim full analytics coverage or all web errors fixed.

## Android access resolved (October28)

[Verified fix](android-access-fix.json) supersedes the Google403 gap above. Both list/get failed with the newly granted Waddle release credential, while an existing service account in the same developer account successfully downloaded the identical Waddle report. Bulk collector now uses that existing credential from private0600 `google-play-reporting.json`, requesting only `devstorage.read_only`; vitals retains the Waddle credential. No new key or permission created. Also corrected CSV `Package name` casing discovered in real data.

12/12 focused tests passed; live downloads verified16 install rows through October24 and2 store-performance rows through October19. Those are source freshness limits, not today's activity. Bounded cleanup complete (`cleanup-auth-csv.json`); zero retired. Noon automation updated, same schedule, direct API reporting without consoles. Android automatic reporting request is complete; underlying new service-account propagation is not claimed resolved.

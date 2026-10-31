# Analytics disclosure handoff — WW-ANALYTICS-DISCLOSURES r1

Source: analytics commit `572d0702cd7945b8c77d5b6b70cb42219d2cfa6d`.
Status: draft prepared; no runtime edits, remote writes, engines or browser sessions.

## Exact payloads

- `browser-policy.html` replaces `web/oauth-privacy.html` after integration review.
- `mobile-policy.html` replaces `web/native/privacy.html` after integration review.
- `disclosure-mapping.json` specifies incremental store answers and unresolved conditions. It is a review payload, not a platform API request.

Draft dates are October 24, 2026; set actual publication date if later. Mobile wording no longer falsely claims analytics remains disabled after activation. Existing accounts, feedback, support, provider and deletion sections are preserved from the candidate, so reconcile them against latest native platform configurations before publication. Do not replace whole existing store forms with the analytics delta.

Apple categories: Product Interaction, Device ID, Performance Data (loading), Other Diagnostic Data (fixed errors), purpose Analytics, tracking No. Linked Yes reflects return-visit device identity and associated events. Run duration belongs to gameplay interaction; load duration supports performance. No raw crash traces collected, so do not claim Crash Data solely from bounded error categories. No Advertising Data or advertising purpose introduced. Native analytics is optional Off by default; routine opt-in measurement still needs disclosure.

Google additions: App interactions, Diagnostics, Device or other IDs; collected, Analytics purpose, optional for this native analytics flow, non-ephemeral. Existing uses of the same categories may have other purposes/required status. Apply the service-provider sharing exception only after confirming actual arrangements and use. Do not overwrite existing approximate location, feedback or account entries.

Server commerce is a separate flow: client Off does not disable verified server commerce recording. A transaction digest is not proof of anonymization. Purchase history and its linking/required treatment must follow the actual enabled commerce and SDK flow. Current free native release must not gain commerce declarations merely because dormant code exists; preserve browser commerce treatment separately.

## Publication sequence and commands

1. Coordinator integrates policy sources into selected release checkout; refresh relevant source-bound checks and visual review. Update iOS collected-data privacy manifest for activated native analytics, preserving required-reason declarations. Store labels and the binary manifest are separate artifacts.
2. Stage final pages with `python3 tools/stage_web_analytics.py --output build/web --build BUILD_ID`, substituting validated final build ID. Existing `tools/deploy_cloudflare.sh` uploads staged pages through the configured R2 bucket. Use its full release workflow only after enumerated local gates. For a separately approved policy-only publish, the existing repository Wrangler executable supports:

```sh
leaderboard/node_modules/.bin/wrangler r2 object put waddle-wars-web/oauth-privacy.html --file build/web/oauth-privacy.html --content-type 'text/html; charset=utf-8' --remote
leaderboard/node_modules/.bin/wrangler r2 object put waddle-wars-web/native/privacy.html --file build/web/native/privacy.html --content-type 'text/html; charset=utf-8' --remote
```

Verify actual account/bucket routing first. Read back stored bytes and public HTTPS at both canonical origins as applicable; inspect final rendered notices. No command above was executed.
3. Apple: authorized App Store Connect role → app6818416048 → App Privacy. Capture existing answers, merge categories/purposes/linking, retain policy URL `https://waddlewars.io/native/privacy.html` and choices URL `https://waddlewars.io/native/delete-data.html`; publish and verify saved/public state. No documented API for the full questionnaire was established during this review; use supported UI, not guessed private endpoints.
4. Google: app `com.blubberandbyte.waddlewars` → App content → Data safety. Export current CSV/template, merge this delta without losing prior entries, preview and submit. Official API alternative: POST `https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.blubberandbyte.waddlewars/dataSafety`, OAuth scope `https://www.googleapis.com/auth/androidpublisher`, JSON body `{"safetyLabels": "<complete current-template CSV contents>"}`. Generate JSON with a JSON library from the reviewed CSV. No fabricated template or executable upload payload supplied: current template and all existing answers are required. Preserve resulting submission/review status; HTTP success alone does not prove public approval.
5. Coordinator provisions/tests backend and consent behavior, then ships native candidates only after disclosure and binary gates. Backend enablement does not modify already installed native binaries. Confirm each platform release and collection separately.

## Read-only access findings

Public policy GETs returned403 through Python; web tool could not load either public store listing. These are access-method failures, not proof pages are down. Current portal forms remain unverified. No named store/cloud credentials were present in this process environment; this does not establish absence from approved configuration or keychain. No secrets were inspected. Coordinator owns browser, so authenticated inspection needs a serialized slot. Earlier expired Apple login is historical, not a fresh authentication result.

## Acceptance gaps

Current forms and provider sharing basis; final integrated native manifest/SDK inventory; actual signed-build Off/Basic/Return visits traffic and lifecycle verification; platform-specific account and commerce scope; native store review/release. Existing reports contain old free-MVP observations and cannot prove current account-enabled release behavior. Off clears local identity and stops future events; no immediate analytics server-erasure endpoint exists. Do not advertise immediate deletion or mark a blanket data-deletion answer from the toggle alone.

## Sources checked October 24, 2026

- https://developer.apple.com/app-store/app-privacy-details/
- https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy
- https://support.google.com/googleplay/android-developer/answer/10787469?hl=en
- https://developers.google.com/android-publisher/api-ref/rest/v3/applications/dataSafety

## Cleanup

Only small report/draft files created in assigned directory. No caches, builds, credentials, remote records, browser tabs or background processes created. No cleanup required.

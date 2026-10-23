# Analytics backend setup

The analytics handler is implemented but disabled until explicitly provisioned.
Production remains unchanged. Local configuration adds a disabled analytics flag
and daily expiry trigger alongside the existing five-minute health checks; no
Cloudflare resource or store disclosure has been changed remotely.

## Provisioning checklist for the release owner

1. Create a dedicated D1 database; bind it as `ANALYTICS_DB` in the host Worker.
   Apply `migrations/0001_analytics.sql` to that database. Use a local D1 database
   for verification before applying the migration remotely.
2. Bind a Cloudflare rate limiter as `ANALYTICS_LIMITER` with a new unused
   namespace ID. Suggested initial limit: 120 events per 60 seconds per client
   IP. IP is used only by the limiter and is not written to analytics.
3. Set `ANALYTICS_ENABLED = "true"` only after client consent and privacy text,
   native collection disclosure, and local integration checks are accepted.
4. Set comma-separated `ANALYTICS_CAMPAIGNS` and `ANALYTICS_PRODUCTS` registries.
   Unknown campaigns/products are rejected; raw URLs and arbitrary text are not
   accepted. Empty registries permit events without those optional fields.
5. The local configuration includes a daily scheduled trigger (`0 12 * * *`,
   UTC) for the implemented Worker `scheduled` handler. Verify
   `purgeExpiredAnalytics` completes successfully after deployment.
   This schedule is data expiry, not a user notification automation.
6. Verify QA traffic returns 204 without creating rows, anonymous events have no
   installation ID, retention events update cohorts, and duplicate IDs create
   only one event. Check platform/build dimensions with an opted-in local test.

Use a dedicated test configuration for local D1 bindings; do not add a fake
production database ID to `wrangler.toml`. Runtime intentionally returns 503
when required bindings are missing, disabled, or unavailable.

## Contract

`POST /api/telemetry` accepts a maximum 2 KiB UTF-8 JSON body. Exact event and
field allowlists are in `src/analytics.js`. Version 1 requires `event_id`,
`session_id`, `consent`, `platform`, `build`, and `environment`.
IDs are random 32-character lowercase hexadecimal values or UUID v4 strings.
`install_id` is required only with `consent: "retention"`; it is rejected for
anonymous events. Events use server receipt time rather than trusting client
clocks. Delivery is best effort; reports must not interpret absent events as
proof of a crash or failed run.

`environment: "qa"` events are discarded before database insertion. This is a
client declaration, not proof that production events came from humans. Bots,
manual misconfiguration, and multiple people sharing an installation remain
measurement limitations. Rate limiting can undercount traffic behind shared IPs.

Event rows expire after 35 days. First-observed cohort rows use only opted-in
installation IDs and expire after 90 days of inactivity. They measure first
observation after consent, not a store install. Clearing storage, reinstalling,
revoking consent and later re-enabling it, or expiry creates a new identity.
Do not join identifiers to accounts or use fingerprinting. Consent withdrawal
stops future collection and clears local identity; prior pseudonymous data
expires on the stated schedule. No client-provided identifying free text is
stored.

## Commerce trust boundary

Client events include `shop_view`, `purchase_attempt`, `purchase_cancel`, and
`purchase_failure`. `purchase_verification_pending` means payment may have succeeded
but receipt verification or entitlement synchronization is unresolved. It requires a
registered `product`; optional `code` is only `payment`, `network`, or `unknown`.
It is not a payment failure, verified purchase, or revenue. Public ingestion rejects
verified-purchase and refund events.
A server that has already validated a store receipt or signed notification may
call the exported `recordVerifiedCommerce(env, event)` function. Generate its
`event_id` as SHA-256 of provider + transaction + outcome; never pass raw receipt,
transaction, account, email, or player identifiers to analytics. Amounts must be
integer minor currency units from the verified provider result. When the provider
result lacks financial data, pass both amount and currency as null: count the
verified outcome but mark its revenue unknown. Never substitute catalog price or
zero. Do not sum unlike currencies. These anonymous commerce rows expire after 400 days.

The transplanted commerce service now calls `commerce_analytics.mjs` after
verified native receipt persistence and authenticated store refund notifications.
Stripe verified checkout and full-refund paths also call it; disputes are not
classified as refunds. Bind the same dedicated `ANALYTICS_DB` to the leaderboard
Worker, configure `ANALYTICS_PRODUCTS`, and enable its separate analytics flag.
Native amounts remain null because the normalized provider result has no price;
Stripe uses its verified provider amount/currency.

Choose exactly one `ANALYTICS_COMMERCE_SOURCE`: `direct` (native + Stripe) or
`revenuecat`. The RevenueCat path runs only after the server-read snapshot passes
all identity/environment/product validation and is accepted by the durable race
fence. It records validated transaction history; only an explicit `refunded_at`
produces a refund. Removed entitlements alone never do. RevenueCat and direct
store transaction IDs cannot currently be matched, so the mutually exclusive
selector prevents double collection. Do not change sources against an existing
reporting dataset without a documented cutover and exclusion of overlap.

RevenueCat entries without explicit refund data cannot establish refund totals;
use provider financial exports. Existing live RevenueCat product setup remains a
separate commerce gate. Historical restores may first appear today: `received_at`
is first analytics observation, not purchase date. Store exports remain the
sales-period revenue authority. Analytics failures are best effort, emit only a
fixed failure code, and never block successful purchase/refund fulfillment.

Legacy `/api/analytics` responds 410. `/api/telemetry` accepts only consented v1
payloads; old no-consent bodies cannot feed the new dataset. Historical Analytics
Engine datasets remain separate for dated comparisons.

## Validation

`node --test web-host/tests/analytics.test.mjs` runs HTTP, consent, identifier,
QA, deduplication, trust-boundary, and real in-memory SQLite migration checks.
Python 3's standard-library SQLite module is used for database checks.

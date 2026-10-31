# RevenueCat server adapter — local candidate, sales disabled

This adapter supports the existing authenticated client contract. It does not
activate a Founder product, configure any service, deploy a Worker, run billing,
or change privacy disclosures. Current Cozy/Research/Aurora catalog entries are
test fixtures and are explicitly rejected in `live` mode. No Founder identifier
has been fabricated. Live activation requires a separately accepted catalog and
the store/art/device gates below.

## Contracts

`GET /api/commerce/revenuecat/config?platform=apple|google|web` requires exactly
one supported platform, verified authentication and an active subject. Returns
only `provider`, `mode`, `app_user_id` (exact authenticated subject), `platform`,
selected public SDK `api_key`, `offering_id`, and internal-product-to-store-ID
`products`. Platform selects a public key, never identity or grant authority.
The SDK must configure the authenticated custom ID before purchasing. Public key
prefixes must match selected platform/store; Web Billing sandbox/live prefixes
are separated. Legacy local Test Store responses are a separate test harness,
not this server's production contract.

`POST /api/commerce/revenuecat/reconcile` accepts `{}` or a known configured
`{"product_id":"..."}` hint only. User IDs, CustomerInfo, grant arrays, claimed
timestamps, modes and receipts from the client are rejected. A hint cannot grant
or narrow reconciliation. Server reads
`https://api.revenuecat.com/v1/subscribers/{encoded_authenticated_subject}` using
the server secret, without `X-Platform`. Only complete validated HTTP 200/201
CustomerInfo is used. HTTP 404, auth errors, redirects, transport failures,
invalid JSON, missing sections, pagination indicators, oversized or truncated
bodies and stale/future timestamps are failures, not empty ownership. An
eight-second deadline covers headers and body; decoded payload limit is 256 KiB.

Success returns the normal aggregate `product_ids`, `cosmetic_ids`, and
`verified_at`, plus `provider`/`mode`. Authoritative missing or expired RC
entitlements remove only RC ownership. Historical non-subscription records
alone never grant access. Failed verification never replaces an accepted
snapshot. Authenticated `/entitlements` reads retain accepted RC ownership even
when RevenueCat integration or sales is disabled. Missing migration or DB read
failure fails the whole response instead of publishing partial ownership.

## Local configuration contract, not configured by this change

- Existing `COMMERCE_ENABLED` and `COMMERCE_MODE` (`test` or `live`) gates still
  apply. Leave deployment values and sales gates unchanged.
- `REVENUECAT_ENABLED=true` permits reconciliation; default/unset disables it.
- `REVENUECAT_SALES_ENABLED=true` is additionally required to return SDK config.
  It is not required to reconcile/revoke previously verified purchases. Leave
  false/unset until separate activation approval and all gates pass.
- `REVENUECAT_SECRET_KEY`: server-only project secret API key (`sk_...`) with
  subscriber-read access. Never return/log it. No real key is present here.
- `REVENUECAT_CONFIG_JSON`: object with `offering_id`, `platforms`, `products`.
  `platforms` may contain `apple`, `google`, `web`, each an object with public
  `api_key` and `store`. Platform stores are `app_store`, `play_store`,
  `rc_billing`; test-only `test_store` is also supported. Prefixes are `appl_`,
  `goog_`, `rcb_` (live Web Billing), `rcb_sb_` (sandbox Web Billing), or `test_`
  (Test Store only). Apple/Google platform keys also serve platform sandboxes;
  authoritative transaction `is_sandbox` must match `COMMERCE_MODE` exactly.
- Each `products` entry has existing internal `product_id`, exact RevenueCat
  `entitlement_id`, and a `store_products` object mapping allowed store names to
  exact product identifiers. Every configured product/entitlement must be unique;
  the same store identifier cannot map to different internal products. GET config
  exposes only mappings for the selected platform store. All configured stores
  are reconciled together, regardless of the requesting platform.

Apply additive migration `0009_revenuecat.sql` before deploying this router,
including deployments where RevenueCat is disabled. It adds only independent
snapshot/hashed-transaction tables and account-retirement/identity fences;
existing financial, save and earned-inventory tables are not rebuilt or edited.

All currently known products are blocked in live mode. The live implementation
branch remains gated until a separate accepted non-fixture catalog entry exists.
Tests of this candidate use explicit local fixture configuration, not actual
keys, apps, offerings, prices, purchases or platform billing.

## Identity, revocation, ordering and preservation

Strict identity policy requires `subscriber.original_app_user_id` to equal the
authenticated subject. Anonymous-first purchases, aliases, merged identities,
cross-account transfers and a different original ID are rejected. No
client-supplied alias is trusted. This deliberately denies some legitimate
RevenueCat merge/restore cases; supported authenticated-only identity and restore
settings must be proven before release. Separate test/live projects or subject
namespaces avoid mixed history, which this adapter rejects conservatively.

Every entitlement must map to a configured non-consumable and a matching
non-subscription purchase at its purchase timestamp, with permitted store and
correct sandbox flag. Unknown entitlements/products/stores, subscriptions,
promotional grants, malformed history, unmatched active grants, conflicting
refund data, duplicate transactions and excessive counts fail the whole read.
Known expired entitlements are authoritative absence of access. RevenueCat v1
does not require `refunded_at` on non-subscription history; absence of that field
does not prove an active grant. Current entitlement status is authoritative.

A DB-issued request generation is reserved before outbound I/O. Only the latest
generation may atomically publish its complete product list and transaction
claims. Older in-flight responses cannot undo a newer reconciliation, including
when the newer request failed (prior accepted ownership remains). Decreasing
provider request timestamps and equal-time conflicting snapshots reject;
identical equal-time snapshots are idempotent. Transaction hashes remain bound
to their original authenticated account/product even after RC grant removal.
Account retirement checks occur before/after I/O and before response; DB
triggers fence races inside atomic publication.

Persisted configuration fence hashes exact product mappings and a one-way server
credential digest. A changed project/key or mapping cannot create a new empty
customer and silently erase old grants. Legitimate credential rotation and
mapping changes require a separately reviewed, verified snapshot/rebind migration;
do not delete snapshots or automatically reset their fence. No rebind endpoint
or retention policy is introduced here. Existing financial-evidence retention
and account-erasure policy still need explicit release review.

RevenueCat `request_date_ms` is request time, **not a documented data revision**.
The generation/hash rules protect local races, duplicate delivery and stale
responses; they do not prove absence of upstream eventual consistency or a
provider returning a newer-timestamped stale business state. Preserve this
limitation during release review rather than claiming absolute refund ordering.

No webhook or background scheduler is introduced. Reconciliation happens on
authenticated refresh, purchase/restore completion or explicit retry. Immediate
offline revocation is not provided. Configure platform server notifications to
RevenueCat and prove refund/revocation propagation and actual reconciliation
latency before activation; do not treat an arbitrary webhook body as a grant.

## Verification and remaining release gates

Local Node tests use real in-memory SQLite with actual schema/migrations and
injected provider fixtures, including an eight-second stalled-body test. Run:

```sh
node --test tests/commerce_revenuecat.test.mjs tests/commerce_backend.test.mjs \
  tests/commerce_native_auth.test.mjs tests/commerce_notifications.test.mjs \
  tests/account_retirement.test.mjs
```

Pending external/integration gates: exact RevenueCat project and scoped secret;
approved Founder asset and exact catalog/product/entitlement/offering IDs;
matching Apple/Google/Web apps and public keys; identity/restore/transfer policy;
platform notifications; authenticated deployment migration/rebind plan; upstream
rate/abuse and outage policy; financial-evidence privacy/retention review; actual
Apple sandbox and Google Play license-test purchase/cancel/pending/fail/restore/
reinstall/account-switch/duplicate/refund tests; physical-device behavior and
owner asset approval. Native telemetry remains off pending its disclosure gate.
No paid activation, store submission/review mutation, live service call, remote
CI, build/export, or production DB action is part of this local backend task.

## Primary documentation checked October 19, 2026

- [Customers v1](https://www.revenuecat.com/docs/api-v1/customers): subscriber GET
  may create a customer; server read uses encoded App User ID and omits X-Platform.
- [Customer Info schema](https://www.revenuecat.com/docs/api-v1/customer-info-model):
  complete dictionaries, expired entitlements, non-subscription store/sandbox data.
- [Identity/aliases](https://www.revenuecat.com/docs/customers/identifying-customers):
  merged IDs share customer state; this adapter deliberately supports strict IDs.
- [Customer status/refunds](https://www.revenuecat.com/docs/customers/customer-info):
  entitlement state changes after provider refund detection.
- [API keys](https://www.revenuecat.com/docs/projects/authentication) and
  [official Web SDK guide](https://revenuecat.github.io/codelabs/guides/web-sdk-quickstart.html):
  server secrets versus platform public keys and Web Billing sandbox prefix.
- [Test Store](https://www.revenuecat.com/docs/test-and-launch/sandbox/test-store):
  simulated purchases differ from platform billing and cannot ship in store builds.

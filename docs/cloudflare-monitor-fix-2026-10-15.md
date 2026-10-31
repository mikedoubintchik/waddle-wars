# Leaderboard monitor routing fix — October 15, 2026

## Cause and reproduction

The web Worker's five-minute cron used global `fetch()` to call the
same-account `waddle-wars-leaderboard.ninjaconsultingllc.workers.dev` hostname.
Cloudflare rejected that Worker-to-Worker request with **HTTP 404**,
`Content-Type: text/plain; charset=UTF-8`, body **`error code: 1042\n`**.
The public endpoint returned HTTP 200 with valid leaderboard entries. The
original monitor discarded the upstream status/body, so all failures appeared
as `monitor: leaderboard_unavailable`.

Reproduced in an isolated Cloudflare remote-development preview with the same
compatibility date (`2026-01-01`) and request URL, User-Agent, and timeout.
Adding `global_fetch_strictly_public` alone still returned 1042. An explicit
`LEADERBOARD` service binding to the production leaderboard returned HTTP 200,
`application/json`, and a valid `entries` array.

Cloudflare documents this routing restriction under
[Worker to Worker communication](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/#worker-to-worker-communication).

## Correction

- Bind `LEADERBOARD` to `waddle-wars-leaderboard` in `web-host/wrangler.toml`.
- Call `env.LEADERBOARD.fetch()` with the existing read-only query.
- Preserve the eight-second timeout, R2 probes, error alert codes and cron.
- Include fixed failure reasons and HTTP status in failure logs, without
  recording response bodies, account data, or exception messages.
- Fail visibly when the service binding is absent.

The cron now checks the production leaderboard handler and D1 through the
binding. Public DNS, TLS, and edge routing remain separate incident/deployment
checks. No leaderboard deployment, database migration, game export, R2 media
upload, or alert-policy change was performed.

## Local validation and deployment

No `.github/workflows` directory exists in this checkout. Applicable gates for
this monitoring-only change:

| Check | Result |
| --- | --- |
| `node --test web-host/src/*.test.mjs` | 29 passed; 0 failed, skipped, or canceled |
| Wrangler deploy dry-run, production web config | Passed; expected `LEADERBOARD` binding present |
| Wrangler local runtime with local R2 fixtures and bound leaderboard fixture | Health HTTP 200; `/__scheduled` HTTP 200, `Ran scheduled event`; no monitor errors |
| `git diff --check -- web-host` | Passed |
| Production baseline vs pre-edit local bundle | Byte-identical |
| Candidate bundle diff vs production baseline | Scheduled monitor only |
| Config comparison | Existing bindings, variables, compatibility settings preserved |

An auxiliary direct-Miniflare harness failed to initialize and was replaced
by the successful Wrangler local-runtime check; it is not counted as a pass.
An extra predeployment baseline comparison had a multipart-name parser error;
the shell continued into the already locally validated deployment. Postdeploy
version-history readback confirmed the predecessor was the expected baseline,
and source/settings readback verified the exact intended deployment.

- Prior production version: `d6a126d0-d0e9-4212-9d11-1a7033551ef6`.
- New production version: `733f9c4f-d317-4a6d-84e9-b62d39b0a57b`, 100%.
- Deployment timestamp: `2026-10-15T19:48:48.351144Z` (3:48 PM ET).
- Tested/deployed bundle SHA256:
  `32c154f97b8401bfd41d942b48141d393bffafd4c2247bb434b68978398362a9`.
- Source/config fingerprint:
  `829b763686770bfddd136538c08e33faf02cec0bdbf6161c04903c345a3cb323`.
- Deployed source was downloaded and compared byte-for-byte with tested bundle.
- Existing bindings, secrets, variables and compatibility settings were verified
  unchanged; the production `LEADERBOARD` binding was verified present.
- No Git push, PR, or remote CI run.

Postdeploy public checks: homepage HTTP 200; health HTTP 200 with `ok: true`;
public leaderboard HTTP 200 with valid entries.

## Production cron verification

Two consecutive five-minute invocations of the deployed version passed:

| Invocation timestamp (UTC / ET) | Outcome | Logs | Exceptions | Wall time |
| --- | --- | --- | --- | --- |
| `2026-10-15T19:50:45.015Z` / 3:50:45 PM ET | `ok` | 0 | 0 | 665 ms |
| `2026-10-15T19:55:44.310Z` / 3:55:44 PM ET | `ok` | 0 | 0 | 593 ms |

Both identify script version `733f9c4f-d317-4a6d-84e9-b62d39b0a57b`.
Their scheduled timestamps differ by exactly 300,000 ms. The sanitized
[verification receipt](cloudflare-monitor-fix-2026-10-15.receipt.json) preserves
version, scheduled and invocation timestamps, outcome, empty log/exception
arrays, runtime duration, source hashes, and local test counts. Verification
complete. No ongoing monitoring automation was created.

Local detailed build/test/deployment and tail evidence:
`/tmp/waddle-monitor-20261015/`. Temporary raw data is not a durable archive;
the final sanitized cron receipt belongs beside this document.

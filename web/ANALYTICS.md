# Browser acquisition and loader tracking

`analytics.js` is the canonical bridge. `tools/sync_web_analytics.py` embeds it in
`export_presets.cfg` so **every Godot Web export**, including local exports,
contains the same script before the engine boots. No extra asset copy or network
request is required. Run the sync tool after changing the bridge; its `--check`
mode is a release gate in the existing deployment script. That script stamps the
build ID into the inline bridge before upload. Local unstamped builds use
`web-unversioned` until Godot supplies its build ID.

Basic browser collection defaults to **anonymous** (ephemeral session IDs only).
An explicit Off preference is honored across visits. Retention requires an explicit
choice. Native collection remains separately gated. The API is:

```js
WaddleAnalytics.setConsent('off'); // anonymous = basic; retention = explicit return-visit choice
WaddleAnalytics.setBuild('web-release-123');
WaddleAnalytics.getContext(); // consent and shared session; install ID only in retention
WaddleAnalytics.isQA();
WaddleAnalytics.track('menu_ready'); // elapsed milliseconds since shell initialized
```

Godot uses this same session and consent rather than creating a second browser
identity. Anonymous consent stores only the preference, never an installation
ID. Retention consent creates a random installation ID in localStorage; choosing
off or anonymous deletes it. Collection sends no account IDs, emails, raw URLs,
referrer paths, search queries, error messages, or browser fingerprints.
The opt-in installation identifies a browser profile, not a person; clearing
storage and using another device create separate installations. Browser consent
is per origin. Withdrawal prevents future sends; an already submitted request
cannot be recalled by the client.

Production host allowlist excludes localhost and preview hosts. Query parameters
`qa`, `test`, `release_check`, `capture`, and `headless` exclude collection even
when their values are false-like. Automated browsers (`navigator.webdriver`)
are excluded. QA must use one of these markers; manual unmarked production
visits remain indistinguishable from players.

Attribution accepts fixed source/medium values. Unknown source maps to `other`.
Campaigns must be explicitly registered in **both** the browser configuration and
backend `ANALYTICS_CAMPAIGNS` configuration:

```html
<script>window.WADDLE_ANALYTICS_CONFIG = {campaigns: ['launch_october']};</script>
<!-- This configuration must precede the embedded bridge. -->
<a href="https://play.waddlewars.io/"
   data-analytics-destination="play_browser"
   data-analytics-placement="hero">Play</a>
```

Allowed destinations: `play_browser`, `app_store`, `google_play`.
Allowed placements: `hero`, `footer`, `menu`, `results`, `shop`; otherwise `other`.
Only sanitized source/medium/registered campaign values are forwarded to the
browser game link. No installation or session identifier travels in a URL.

The actual `web/oauth-home.html` now binds browser, Google Play and App Store
links. Its visible control offers Off or anonymous counters. The homepage uses
`surface: 'homepage'`, so its visits never create game app/session/load events.
Store links remain outbound intent, not verified installs. Game return-visit
consent is separate, per origin; no identity travels between the homepage and game.

`tools/stage_web_analytics.py --output build/web --build BUILD_ID` stages the
homepage, shared bridge and browser/native privacy notices alongside an export.
The existing deployment script invokes this step and uploads relative paths,
including `native/privacy.html`. Ordinary Godot exports already include the
inline bridge; static-page previews can serve `web/` directly.

The shell emits load_start/session_start/app_open once per session. Main-menu
readiness comes from Godot after rendering, and measures duration from shell
initialization. A handled Godot load rejection displays its native error notice;
the existing shell observer reports that as a deduplicated loader failure.
Global error events carry fixed categories only. Pagehide closes a session on
actual navigation, but BFCache suspension preserves session and active-run IDs.
These best-effort counters are not a complete native crash-reporting service.

Validation: `node --test tools/tests/web_analytics.test.mjs` and
`python3 tools/sync_web_analytics.py --check`,
`python3 -m unittest discover -s tools/tests -p test_stage_web_analytics.py`,
`python3 tools/check_web_shell.py`, and `node tools/test_web_shell_behaviour.mjs`.

const REQUIRED_FIELDS = new Set([
  "ad_network", "tenjin_campaign_id", "is_conversion_integer",
  "is_organic", "is_impression", "click_id", "acquired_at_ms",
]);
const AUTH_TOKEN = /^[A-Za-z0-9_-]{43}$/; // 32 random bytes, base64url without padding.
const UNRESOLVED = /[{}<>\x00-\x20\x7f]|%(?:7b|7d)|\$\(|^\[.*\]$|^(?:null|undefined|unknown|none|n\/a|not[_ -]?set|0|-|click_id|oppref)$/i;
const OBVIOUS_PERSONAL_VALUE = /@|:\/\/|^\d{1,3}(?:\.\d{1,3}){3}$|^[a-f\d:]*:[a-f\d:]*$|^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/i;
const text = new TextEncoder();
const probeForm = text.encode("transport_probe=public-check");
const probeBasic = "Basic " + btoa("probe:public-check");

function reply(status) {
  return new Response(null, { status, headers: { "Cache-Control": "no-store" } });
}

// This disabled-mode diagnostic recognizes only public fixtures. Never persist or forward its inputs.
async function verifyTransport(request, url) {
  if (url.search || !["GET", "POST"].includes(request.method)) return reply(422);
  const authorization = request.headers.get("Authorization");
  const basic = authorization === probeBasic;
  if (authorization !== null && !basic) return reply(422);
  let count = 0;
  if (request.body) {
    if (request.method !== "POST" || Number(request.headers.get("Content-Length")) > probeForm.length) return reply(422);
    const reader = request.body.getReader();
    try {
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        if (count + value.length > probeForm.length || !value.every((byte, i) => byte === probeForm[count + i])) {
          void reader.cancel().catch(() => {});
          return reply(422);
        }
        count += value.length;
      }
    } catch {
      return reply(422);
    } finally {
      reader.releaseLock();
    }
  }
  if (count === 0) return reply(basic ? 204 : 422);
  if (count !== probeForm.length || request.headers.get("Content-Type")?.split(";")[0].trim().toLowerCase() !==
      "application/x-www-form-urlencoded") return reply(422);
  return reply(basic ? 200 : 202);
}

async function sha256(value) {
  const digest = await crypto.subtle.digest("SHA-256", text.encode(value));
  return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
}

function configuration(env, platform) {
  const prefix = platform.toUpperCase();
  const channel = env[prefix + "_CHANNEL"];
  const campaign = env[prefix + "_CAMPAIGN_ID"];
  const matchType = env[prefix + "_MATCH_TYPE"];
  const directClicksSince = env[prefix + "_DIRECT_CLICKS_SINCE_MS"];
  const excludes = (env.QA_CLICK_DIGESTS || "").split(",").filter(Boolean);
  // Use either a provider-confirmed match value or a dated channel policy, never an implicit fallback.
  if (Boolean(matchType) === Boolean(directClicksSince) ||
      (matchType && /model|probab|fingerprint|impression|view.through/i.test(matchType)) ||
      (directClicksSince && !/^[1-9]\d{12}$/.test(directClicksSince))) return null;
  if (!channel || !campaign ||
      !env.PIXEL_ID || !env.CAPI_TOKEN || env[prefix + "_BINDINGS_VERIFIED"] !== "true" ||
      !excludes.every(digest => /^[a-f0-9]{64}$/.test(digest))) return null;
  if (env.RELAY_MODE === "live" && env[prefix + "_LIVE_APPROVED"] !== "true") return null;
  return { channel, campaign, matchType, directClicksSince: Number(directClicksSince || 0), excludes: new Set(excludes) };
}

// The configured transport determines which secret is accepted. A URL token never doubles as a header token.
async function authenticate(request, params, env, platform, credentials) {
  const prefix = platform.toUpperCase();
  const queryTokens = params.getAll("token");
  const hasQueryToken = queryTokens.length > 0;
  const header = request.headers.get("Authorization");
  if (queryTokens.length > 1 || (hasQueryToken && header !== null)) return 400;
  if (hasQueryToken && env[prefix + "_QUERY_LOG_REDACTION_VERIFIED"] !== "true") return 503;
  const expected = env[prefix + (hasQueryToken ? "_CALLBACK_URL_TOKEN" : "_CALLBACK_TOKEN")];
  if (!AUTH_TOKEN.test(expected || "") || credentials.filter(secret => secret === expected).length !== 1) return 503;
  const supplied = hasQueryToken ? queryTokens[0] : /^Bearer ([A-Za-z0-9_-]{43})$/.exec(header || "")?.[1];
  if (!AUTH_TOKEN.test(supplied || "") || await sha256(supplied) !== await sha256(expected)) return 403;
  params.delete("token");
  return 0;
}

function validFields(params, matchType) {
  const seen = new Set();
  for (const key of params.keys()) {
    if ((!REQUIRED_FIELDS.has(key) && !(matchType && key === "match_type")) || seen.has(key)) return false;
    seen.add(key);
  }
  return seen.size === REQUIRED_FIELDS.size + (matchType ? 1 : 0);
}

export async function receive(request, env, send = fetch, now = Date.now()) {
  const url = new URL(request.url);
  if (url.protocol === "https:" && url.pathname === "/verify/tenjin-transport" && env.RELAY_MODE === "disabled") {
    return verifyTransport(request, url);
  }
  if (env.RELAY_MODE !== "live" && env.RELAY_MODE !== "validate_only") return reply(404);
  const route = /^\/install\/(ios|android)$/.exec(url.pathname);
  if (!route || request.method !== "GET" || url.protocol !== "https:") return reply(404);
  const platform = route[1];
  const cfg = configuration(env, platform);
  if (!cfg) return reply(503);
  if (url.search.length > 4096) return reply(400);
  const credentials = [env.IOS_CALLBACK_TOKEN, env.ANDROID_CALLBACK_TOKEN,
    env.IOS_CALLBACK_URL_TOKEN, env.ANDROID_CALLBACK_URL_TOKEN, env.CAPI_TOKEN].filter(Boolean);
  const params = url.searchParams;
  const authFailure = await authenticate(request, params, env, platform, credentials);
  if (authFailure) return reply(authFailure);
  if (!validFields(params, cfg.matchType)) return reply(400);
  if (params.get("ad_network") !== cfg.channel || params.get("tenjin_campaign_id") !== cfg.campaign ||
      params.get("is_conversion_integer") !== "1" || params.get("is_organic") !== "0" ||
      params.get("is_impression") !== "0" || (cfg.matchType && params.get("match_type") !== cfg.matchType)) return reply(204);

  const click = params.get("click_id");
  const acquired = params.get("acquired_at_ms");
  if (!click || click.length > 2048 || UNRESOLVED.test(click) || OBVIOUS_PERSONAL_VALUE.test(click) ||
      credentials.some(secret => click.includes(secret))) return reply(400);
  if (!/^\d{13}$/.test(acquired)) return reply(400);
  const timestamp = Number(acquired);
  if (timestamp < now - 7 * 86400000 || timestamp > now + 10 * 60000) return reply(400);
  // A delayed callback can describe a match made before the channel stopped allowing estimates.
  if (cfg.directClicksSince && (cfg.directClicksSince > now || timestamp < cfg.directClicksSince)) return reply(204);

  const validate = env.RELAY_MODE === "validate_only";
  if (cfg.excludes.has(await sha256(click)) !== validate) return reply(204);
  // OpenAI deduplicates using Pixel ID, event type and this ID, including across concurrent retries.
  const id = "ww_" + await sha256("waddle-wars:app_installed:" + platform + ":" + click);
  const event = { id, type: "app_installed", timestamp_ms: timestamp, action_source: "mobile_app",
    oppref: click, data: { type: "customer_action" } };
  const endpoint = new URL("https://bzr.openai.com/v1/events");
  endpoint.searchParams.set("pid", env.PIXEL_ID);
  try {
    const upstream = await send(endpoint.toString(), {
      method: "POST", redirect: "error",
      headers: { Authorization: "Bearer " + env.CAPI_TOKEN, "Content-Type": "application/json" },
      body: JSON.stringify({ validate_only: validate, events: [event] }),
      signal: AbortSignal.timeout(10000),
    });
    if (upstream.status === 429 || upstream.status >= 500) return reply(503);
    if (!upstream.ok) return reply(502);
    const result = await upstream.json();
    return reply(result?.accepted_events === 1 ? 204 : 502);
  } catch {
    return reply(503);
  }
}

export default { fetch: (request, env) => receive(request, env) };

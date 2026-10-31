var __defProp = Object.defineProperty;
var __name = (target, value) => __defProp(target, "name", { value, configurable: true });

// ../qa_shots/promotable-build51-20261025/backend-candidate-v2/worker.mjs
var { registerGuest, guestScoreIdentity, deleteGuest } = /* @__PURE__ */ (() => {
  const hex = /* @__PURE__ */ __name((bytes) => Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join(""), "hex");
  const randomHex = /* @__PURE__ */ __name((length) => hex(crypto.getRandomValues(new Uint8Array(length))), "randomHex");
  const TOKEN = /^wwg_[0-9a-f]{64}$/;
  async function limitGuestWrite(env, request, operation) {
    if (typeof env.GUEST_RATE_LIMITER?.limit !== "function") {
      throw new CommerceError("guest_rate_limiter_unavailable", 503);
    }
    const ip = request.headers.get("CF-Connecting-IP")?.trim();
    if (!ip || ip.length > 64) throw new CommerceError("guest_ip_unavailable", 503);
    const bucket = await sha256(`waddle-wars:guest-rate:v1:${ip}`);
    let result;
    try {
      result = await env.GUEST_RATE_LIMITER.limit({ key: `guest:${operation}:${bucket}` });
    } catch {
      throw new CommerceError("guest_rate_limiter_unavailable", 503);
    }
    if (!result || typeof result.success !== "boolean") {
      throw new CommerceError("guest_rate_limiter_unavailable", 503);
    }
    if (!result.success) throw new CommerceError("guest_rate_limited", 429);
  }
  __name(limitGuestWrite, "limitGuestWrite");
  async function registerGuest2(env, request) {
    await limitGuestWrite(env, request, "register");
    const token = `wwg_${randomHex(32)}`;
    const guestId = `guest_${randomHex(16)}`;
    const name = `Penguin-${guestId.slice(6, 18).toUpperCase()}`;
    const tokenHash = await sha256(token);
    await env.DB.prepare(
      "INSERT INTO leaderboard_guests (guest_id, token_sha256, name) VALUES (?1, ?2, ?3)"
    ).bind(guestId, tokenHash, name).run();
    return { guest_id: guestId, name, token };
  }
  __name(registerGuest2, "registerGuest2");
  async function guestScoreIdentity2(env, request, { write = false } = {}) {
    const auth = request.headers.get("Authorization") || "";
    if (!auth.startsWith("Bearer wwg_")) return null;
    if (write) await limitGuestWrite(env, request, "score");
    const token = auth.slice(7);
    if (!TOKEN.test(token)) throw new CommerceError("guest_token_invalid", 401);
    const tokenHash = await sha256(token);
    const guest = await env.DB.prepare(
      "SELECT guest_id, name FROM leaderboard_guests WHERE token_sha256 = ?1"
    ).bind(tokenHash).first();
    if (!guest) throw new CommerceError("guest_token_invalid", 401);
    return {
      guest_id: guest.guest_id,
      sub: `guest:${guest.guest_id}`,
      name: guest.name,
      token_sha256: tokenHash
    };
  }
  __name(guestScoreIdentity2, "guestScoreIdentity2");
  async function deleteGuest2(env, request) {
    const guest = await guestScoreIdentity2(env, request);
    if (!guest) throw new CommerceError("guest_token_invalid", 401);
    await limitGuestWrite(env, request, "delete");
    await env.DB.batch([
      env.DB.prepare("DELETE FROM scores WHERE user_id = ?1").bind(guest.sub),
      env.DB.prepare("DELETE FROM leaderboard_guests WHERE guest_id = ?1 AND token_sha256 = ?2").bind(guest.guest_id, guest.token_sha256)
    ]);
    return { ok: true };
  }
  __name(deleteGuest2, "deleteGuest2");
  return { registerGuest: registerGuest2, guestScoreIdentity: guestScoreIdentity2, deleteGuest: deleteGuest2 };
})();
var __defProp2 = Object.defineProperty;
var __name2 = /* @__PURE__ */ __name((target, value) => __defProp2(target, "name", { value, configurable: true }), "__name");
var encoder = new TextEncoder();
var CommerceError = class extends Error {
  static {
    __name(this, "CommerceError");
  }
  static {
    __name2(this, "CommerceError");
  }
  constructor(code, status2 = 400) {
    super(code);
    this.code = code;
    this.status = status2;
  }
};
async function sha256(value) {
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)));
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}
__name(sha256, "sha256");
__name2(sha256, "sha256");
async function boundedText(request, limit = 65536) {
  const declared = request.headers.get("content-length");
  if (declared && Number(declared) > limit) throw new CommerceError("body_too_large", 413);
  if (!request.body) return "";
  const reader = request.body.getReader();
  let size = 0;
  const chunks = [];
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel();
      throw new CommerceError("body_too_large", 413);
    }
    chunks.push(value);
  }
  const result = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    result.set(chunk, offset);
    offset += chunk.length;
  }
  return new TextDecoder("utf-8", { fatal: true }).decode(result);
}
__name(boundedText, "boundedText");
__name2(boundedText, "boundedText");
var NATIVE_CLERK_ISSUER = "https://clerk.waddlewars.io";
var NATIVE_CLERK_PUBLISHABLE_KEY = "pk_live_Y2xlcmsud2FkZGxld2Fycy5pbyQ";
var NATIVE_AUTH_ORIGIN = "https://waddlewars.io";
var NATIVE_SUBJECT_PREFIX = "clerk_live:";
function nativeStorageSubject(subject2) {
  if (typeof subject2 !== "string" || !/^[A-Za-z0-9_-]{1,256}$/.test(subject2)) throw new Error("invalid native subject");
  return NATIVE_SUBJECT_PREFIX + subject2;
}
__name(nativeStorageSubject, "nativeStorageSubject");
__name2(nativeStorageSubject, "nativeStorageSubject");
function providerSubject(env, subject2) {
  if (env.ACCOUNT_SUBJECT_PREFIX !== NATIVE_SUBJECT_PREFIX) return subject2;
  if (typeof subject2 !== "string" || !subject2.startsWith(NATIVE_SUBJECT_PREFIX)) throw new Error("invalid native subject");
  const raw = subject2.slice(NATIVE_SUBJECT_PREFIX.length);
  if (nativeStorageSubject(raw) !== subject2) throw new Error("invalid native subject");
  return raw;
}
__name(providerSubject, "providerSubject");
__name2(providerSubject, "providerSubject");
function acceptedClerkIssuer(env, claimedIssuer) {
  if (typeof claimedIssuer !== "string") return null;
  if (claimedIssuer === env.CLERK_ISSUER) return claimedIssuer;
  if (env.NATIVE_ACCOUNTS_ENABLED === "true" && env.NATIVE_CLERK_ISSUER === NATIVE_CLERK_ISSUER && claimedIssuer === NATIVE_CLERK_ISSUER) return claimedIssuer;
  return null;
}
__name(acceptedClerkIssuer, "acceptedClerkIssuer");
__name2(acceptedClerkIssuer, "acceptedClerkIssuer");
function nativeAccountEnvironment(env) {
  if (env.NATIVE_ACCOUNTS_ENABLED !== "true" || env.NATIVE_CLERK_ISSUER !== NATIVE_CLERK_ISSUER || typeof env.NATIVE_CLERK_SECRET_KEY !== "string" || !env.NATIVE_CLERK_SECRET_KEY.startsWith("sk_live_")) return null;
  return {
    ...env,
    CLERK_ISSUER: NATIVE_CLERK_ISSUER,
    CLERK_SECRET_KEY: env.NATIVE_CLERK_SECRET_KEY,
    NATIVE_ACCOUNTS_ENABLED: "false",
    ACCOUNT_SUBJECT_PREFIX: NATIVE_SUBJECT_PREFIX,
    COMMERCE_NATIVE_AUTH_ENABLED: "true",
    COMMERCE_NATIVE_AUTH_ORIGIN: NATIVE_AUTH_ORIGIN,
    COMMERCE_ALLOWED_ORIGINS: NATIVE_AUTH_ORIGIN,
    COMMERCE_CLERK_PUBLISHABLE_KEY: NATIVE_CLERK_PUBLISHABLE_KEY,
    ACCOUNT_DELETION_ENABLED: "true"
  };
}
__name(nativeAccountEnvironment, "nativeAccountEnvironment");
__name2(nativeAccountEnvironment, "nativeAccountEnvironment");
var SUBJECT = /^(?:clerk_live:)?[A-Za-z0-9_-]{1,256}$/;
var RECEIPT = /^[0-9a-f]{64}$/;
var RECEIPT_HEADER = "X-Waddle-Deletion-Receipt";
var ROOT = "/api/account";
function subject(value) {
  if (typeof value !== "string" || !SUBJECT.test(value)) throw new CommerceError("unauthorized", 401);
  return value;
}
__name(subject, "subject");
__name2(subject, "subject");
async function isSubjectRetired(env, userId) {
  subject(userId);
  return Boolean(await env.DB.prepare("SELECT user_id FROM account_retirements WHERE user_id = ?1").bind(userId).first());
}
__name(isSubjectRetired, "isSubjectRetired");
__name2(isSubjectRetired, "isSubjectRetired");
async function requireActiveSubject(env, userId) {
  if (await isSubjectRetired(env, userId)) throw new CommerceError("account_retired", 403);
}
__name(requireActiveSubject, "requireActiveSubject");
__name2(requireActiveSubject, "requireActiveSubject");
async function retireSubjectData(env, userId, recoveryReceipt = void 0) {
  subject(userId);
  const receiptStatements = [];
  if (recoveryReceipt !== void 0) {
    if (typeof recoveryReceipt !== "string" || !RECEIPT.test(recoveryReceipt)) {
      throw new CommerceError("invalid_deletion_receipt", 400);
    }
    const digest = await sha256(recoveryReceipt);
    receiptStatements.push(env.DB.prepare(`INSERT INTO account_deletion_receipts(receipt_hash, user_id)
      VALUES (?1, ?2) ON CONFLICT(receipt_hash) DO NOTHING`).bind(digest, userId));
  }
  try {
    await env.DB.batch([
      ...receiptStatements,
      env.DB.prepare("INSERT INTO account_retirements(user_id) VALUES (?1) ON CONFLICT DO NOTHING").bind(userId),
      ...["scores", "profiles", "saves", "commerce_native_auth_sessions", "commerce_native_auth_requests"].map((table) => env.DB.prepare(`DELETE FROM ${table} WHERE user_id = ?1`).bind(userId))
    ]);
  } catch (error) {
    if (String(error?.message || "").includes("deletion_receipt_conflict")) {
      throw new CommerceError("deletion_receipt_conflict", 409);
    }
    throw error;
  }
  return env.DB.prepare("SELECT retired_at, clerk_deleted_at FROM account_retirements WHERE user_id = ?1").bind(userId).first();
}
__name(retireSubjectData, "retireSubjectData");
__name2(retireSubjectData, "retireSubjectData");
function headers(env, request) {
  const origin = request.headers.get("Origin");
  const allowed = String(env.COMMERCE_ALLOWED_ORIGINS || "").split(",").map((item) => item.trim()).filter(Boolean);
  return {
    "Content-Type": "application/json",
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    Vary: "Origin",
    ...origin && allowed.includes(origin) ? {
      "Access-Control-Allow-Origin": origin,
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers": `Authorization, Content-Type, ${RECEIPT_HEADER}`
    } : {}
  };
}
__name(headers, "headers");
__name2(headers, "headers");
function reply(env, request, body, status2 = 200) {
  return new Response(JSON.stringify(body), { status: status2, headers: headers(env, request) });
}
__name(reply, "reply");
__name2(reply, "reply");
function requireProviderConfiguration(env) {
  let issuer;
  try {
    issuer = new URL(env.CLERK_ISSUER);
  } catch {
  }
  if (env.ACCOUNT_DELETION_ENABLED !== "true" || typeof env.CLERK_SECRET_KEY !== "string" || !env.CLERK_SECRET_KEY || !issuer || issuer.protocol !== "https:" || issuer.origin !== env.CLERK_ISSUER) {
    throw new CommerceError("account_deletion_unavailable", 503);
  }
}
__name(requireProviderConfiguration, "requireProviderConfiguration");
__name2(requireProviderConfiguration, "requireProviderConfiguration");
function requireStatusConfiguration(env, request) {
  if (env.ACCOUNT_DELETION_ENABLED !== "true" || typeof env.ACCOUNT_DELETION_LIMITER?.limit !== "function") {
    throw new CommerceError("account_deletion_unavailable", 503);
  }
  const origin = request.headers.get("Origin");
  const allowed = String(env.COMMERCE_ALLOWED_ORIGINS || "").split(",").map((item) => item.trim()).filter(Boolean);
  if (origin && !allowed.includes(origin)) throw new CommerceError("origin_not_allowed", 403);
}
__name(requireStatusConfiguration, "requireStatusConfiguration");
__name2(requireStatusConfiguration, "requireStatusConfiguration");
function requireConfiguration(env, request) {
  requireProviderConfiguration(env);
  requireStatusConfiguration(env, request);
}
__name(requireConfiguration, "requireConfiguration");
__name2(requireConfiguration, "requireConfiguration");
function status(row) {
  if (!row) return { requested: false, deletion_complete: false };
  return {
    requested: true,
    account_data_erased: true,
    identity_deleted: Boolean(row.clerk_deleted_at),
    state: row.clerk_deleted_at ? "identity_deleted_retention_pending" : "identity_pending",
    deletion_complete: false,
    retention_review_required: true
  };
}
__name(status, "status");
__name2(status, "status");
async function deleteClerkIdentity(env, userId, fetcher) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 1e4);
  try {
    const providerUserId = providerSubject(env, userId);
    const url = `https://api.clerk.com/v1/users/${encodeURIComponent(providerUserId)}`;
    const authorization = { Authorization: `Bearer ${env.CLERK_SECRET_KEY}` };
    const binding = await sha256(JSON.stringify([env.CLERK_ISSUER, env.CLERK_SECRET_KEY]));
    const prior = await env.DB.prepare("SELECT clerk_identity_seen_at, clerk_binding_hash FROM account_retirements WHERE user_id = ?1").bind(userId).first();
    if (!prior) return false;
    if (!prior.clerk_identity_seen_at || prior.clerk_binding_hash !== binding) {
      const identity = await fetcher(url, { headers: authorization, signal: controller.signal });
      if (!identity.ok || (await identity.json()).id !== providerUserId) return false;
      await env.DB.prepare("UPDATE account_retirements SET clerk_identity_seen_at = datetime('now'), clerk_binding_hash = ?2 WHERE user_id = ?1").bind(userId, binding).run();
    }
    const result = await fetcher(url, {
      method: "DELETE",
      headers: authorization,
      signal: controller.signal
    });
    if (!result.ok && result.status !== 404) return false;
    await env.DB.prepare("UPDATE account_retirements SET clerk_deleted_at = COALESCE(clerk_deleted_at, datetime('now')) WHERE user_id = ?1").bind(userId).run();
    return true;
  } catch {
    return false;
  } finally {
    clearTimeout(timer);
  }
}
__name(deleteClerkIdentity, "deleteClerkIdentity");
__name2(deleteClerkIdentity, "deleteClerkIdentity");
async function retryPendingIdentityDeletions(env, { fetcher = fetch, limit = 5 } = {}) {
  requireProviderConfiguration(env);
  if (!Number.isSafeInteger(limit) || limit < 1 || limit > 5) throw new CommerceError("invalid_retry_limit");
  const native = env.ACCOUNT_SUBJECT_PREFIX === "clerk_live:";
  const rows = await env.DB.prepare(native ? `SELECT user_id FROM account_retirements WHERE clerk_deleted_at IS NULL AND user_id LIKE 'clerk_live:%'
        ORDER BY COALESCE(last_identity_attempt_at, retired_at), user_id LIMIT ?1` : "SELECT user_id FROM account_retirements WHERE clerk_deleted_at IS NULL ORDER BY retired_at, user_id LIMIT ?1").bind(limit).all();
  let completed = 0;
  for (const row of rows.results) {
    if (native) await env.DB.prepare("UPDATE account_retirements SET last_identity_attempt_at = datetime('now') WHERE user_id = ?1").bind(row.user_id).run();
    if (await deleteClerkIdentity(env, row.user_id, fetcher)) completed++;
  }
  return {
    attempted: rows.results.length,
    identity_deleted: completed,
    pending: rows.results.length - completed,
    deletion_complete: false
  };
}
__name(retryPendingIdentityDeletions, "retryPendingIdentityDeletions");
__name2(retryPendingIdentityDeletions, "retryPendingIdentityDeletions");
async function handleAccountLifecycle(request, env, authenticate, { fetcher = fetch } = {}) {
  const url = new URL(request.url);
  const path = url.pathname;
  const receiptRoute = path === `${ROOT}/deletion/receipt`;
  if (![`${ROOT}/delete`, `${ROOT}/deletion`, `${ROOT}/deletion/receipt`].includes(path)) return null;
  try {
    if (receiptRoute) {
      requireStatusConfiguration(env, request);
      if (url.search || request.headers.has("Authorization") || request.headers.has("Proxy-Authorization")) {
        throw new CommerceError("invalid_deletion_receipt_request", 400);
      }
      if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: headers(env, request) });
      if (request.method !== "GET") throw new CommerceError("not_found", 404);
      const address = request.headers.get("CF-Connecting-IP");
      const bucket = address && /^[0-9a-fA-F:.]{1,64}$/.test(address) ? address : "unknown";
      const limited2 = await env.ACCOUNT_DELETION_LIMITER.limit({ key: `account-deletion-receipt:${bucket}` });
      if (limited2?.success !== true) throw new CommerceError("account_deletion_rate_limited", 429);
      const receipt = request.headers.get(RECEIPT_HEADER);
      if (typeof receipt !== "string" || !RECEIPT.test(receipt)) throw new CommerceError("invalid_deletion_receipt", 400);
      const digest = await sha256(receipt);
      const row2 = await env.DB.prepare(`SELECT retirement.clerk_deleted_at FROM account_deletion_receipts AS receipt
        JOIN account_retirements AS retirement ON retirement.user_id = receipt.user_id
        WHERE receipt.receipt_hash = ?1`).bind(digest).first();
      if (!row2) throw new CommerceError("status_unavailable", 404);
      return reply(env, request, status(row2));
    }
    requireConfiguration(env, request);
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: headers(env, request) });
    const claims = await authenticate(env, request);
    const userId = subject(claims?.sub);
    const limited = await env.ACCOUNT_DELETION_LIMITER.limit({ key: `account-deletion:${userId}` });
    if (!limited.success) throw new CommerceError("account_deletion_rate_limited", 429);
    if (path.endsWith("/deletion") && request.method === "GET") {
      const row2 = await env.DB.prepare("SELECT retired_at, clerk_deleted_at FROM account_retirements WHERE user_id = ?1").bind(userId).first();
      return reply(env, request, status(row2));
    }
    if (!path.endsWith("/delete") || request.method !== "POST") throw new CommerceError("not_found", 404);
    const now = Math.floor(Date.now() / 1e3);
    if (!Number.isSafeInteger(claims.iat) || claims.iat > now + 30 || now - claims.iat > 300) {
      throw new CommerceError("fresh_session_token_required", 401);
    }
    let body;
    try {
      body = JSON.parse(await boundedText(request, 4096));
    } catch (error) {
      if (error instanceof CommerceError) throw error;
      throw new CommerceError("invalid_json");
    }
    if (!body || Array.isArray(body) || typeof body !== "object" || Object.keys(body).length !== 2 || body.confirm !== "DELETE_ACCOUNT" || !Object.hasOwn(body, "recovery_receipt")) {
      throw new CommerceError("deletion_confirmation_required", 400);
    }
    const row = await retireSubjectData(env, userId, body.recovery_receipt);
    if (!row.clerk_deleted_at) await deleteClerkIdentity(env, userId, fetcher);
    const current = await env.DB.prepare("SELECT retired_at, clerk_deleted_at FROM account_retirements WHERE user_id = ?1").bind(userId).first();
    return reply(env, request, status(current), 202);
  } catch (error) {
    return reply(
      env,
      request,
      { error: error instanceof CommerceError ? error.code : "account_deletion_unavailable" },
      error instanceof CommerceError ? error.status : 503
    );
  }
}
__name(handleAccountLifecycle, "handleAccountLifecycle");
__name2(handleAccountLifecycle, "handleAccountLifecycle");
var UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
var VERIFIER = /^[A-Za-z0-9_-]{43,128}$/;
var CALLBACK_CODE = /^[A-Za-z0-9_-]{43}$/;
var changedRows = /* @__PURE__ */ __name2((result) => Number(result?.meta?.changes ?? result?.changes ?? 0), "changedRows");
var nowSeconds = /* @__PURE__ */ __name2(() => Math.floor(Date.now() / 1e3), "nowSeconds");
function configuration(env, request) {
  if (env.COMMERCE_NATIVE_AUTH_ENABLED !== "true" || !env.CLERK_SECRET_KEY || !env.COMMERCE_AUTH_LIMITER || !/^pk_(test|live)_[A-Za-z0-9]+$/.test(env.COMMERCE_CLERK_PUBLISHABLE_KEY || "")) {
    throw new CommerceError("native_auth_unavailable", 503);
  }
  let origin;
  let issuer;
  try {
    origin = new URL(env.COMMERCE_NATIVE_AUTH_ORIGIN);
    issuer = new URL(env.CLERK_ISSUER);
  } catch {
    throw new CommerceError("native_auth_unavailable", 503);
  }
  if (origin.protocol !== "https:" || origin.origin !== env.COMMERCE_NATIVE_AUTH_ORIGIN || issuer.protocol !== "https:" || issuer.username || issuer.password || issuer.search || issuer.hash || !String(env.COMMERCE_ALLOWED_ORIGINS || "").split(",").map((value) => value.trim()).includes(origin.origin) || new URL(request.url).origin !== origin.origin) throw new CommerceError("native_auth_unavailable", 503);
  const incoming = request.headers.get("Origin");
  if (incoming && incoming !== origin.origin) throw new CommerceError("origin_not_allowed", 403);
  return { origin: origin.origin, issuer: issuer.origin };
}
__name(configuration, "configuration");
__name2(configuration, "configuration");
async function jsonBody(request) {
  try {
    const body = JSON.parse(await boundedText(request, 4096));
    if (!body || typeof body !== "object" || Array.isArray(body)) throw new Error();
    return body;
  } catch (error) {
    if (error instanceof CommerceError) throw error;
    throw new CommerceError("invalid_json");
  }
}
__name(jsonBody, "jsonBody");
__name2(jsonBody, "jsonBody");
function response(env, request, value, status2 = 200) {
  const origin = request.headers.get("Origin");
  return new Response(JSON.stringify(value), { status: status2, headers: {
    "Content-Type": "application/json",
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    Vary: "Origin",
    ...origin === env.COMMERCE_NATIVE_AUTH_ORIGIN ? {
      "Access-Control-Allow-Origin": origin,
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      "Access-Control-Allow-Headers": "Authorization, Content-Type"
    } : {}
  } });
}
__name(response, "response");
__name2(response, "response");
async function pkceChallenge(verifier) {
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
  return btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}
__name(pkceChallenge, "pkceChallenge");
__name2(pkceChallenge, "pkceChallenge");
async function requestWithVerifier(env, body, { allowExchanged = false } = {}) {
  if (!UUID.test(body.request_id || "") || !VERIFIER.test(body.verifier || "")) throw new CommerceError("invalid_auth_request");
  const row = await env.DB.prepare("SELECT * FROM commerce_native_auth_requests WHERE request_id = ?1").bind(body.request_id).first();
  if (!row || row.challenge !== await pkceChallenge(body.verifier) || row.state === "cancelled") throw new CommerceError("invalid_auth_request", 401);
  if (row.expires_at <= nowSeconds() && !(allowExchanged && row.state === "exchanged")) throw new CommerceError("auth_request_expired", 410);
  return row;
}
__name(requestWithVerifier, "requestWithVerifier");
__name2(requestWithVerifier, "requestWithVerifier");
async function clerkToken(env, userId, sessionId, authenticate, fetcher) {
  await requireActiveSubject(env, userId);
  const providerUserId = providerSubject(env, userId);
  if (!/^sess_[A-Za-z0-9]+$/.test(sessionId || "")) throw new CommerceError("auth_session_invalid", 401);
  const headers2 = { Authorization: `Bearer ${env.CLERK_SECRET_KEY}`, "Content-Type": "application/json" };
  const check = await fetcher(`https://api.clerk.com/v1/sessions/${sessionId}`, { headers: headers2 });
  if (!check.ok) throw new CommerceError("auth_session_unavailable", check.status === 404 ? 401 : 503);
  const session = await check.json();
  if (session.id !== sessionId || session.user_id !== providerUserId || session.status !== "active") throw new CommerceError("auth_session_invalid", 401);
  const issued = await fetcher(`https://api.clerk.com/v1/sessions/${sessionId}/tokens`, {
    method: "POST",
    headers: headers2,
    body: JSON.stringify({ expires_in_seconds: 60 })
  });
  if (!issued.ok) throw new CommerceError("auth_session_unavailable", 503);
  const token = (await issued.json()).jwt;
  if (typeof token !== "string") throw new CommerceError("auth_session_unavailable", 503);
  const claims = await authenticate(env, new Request("https://native-auth.internal", { headers: { Authorization: `Bearer ${token}` } }));
  if (claims?.sub !== providerUserId || claims?.sid !== sessionId || !Number.isFinite(claims.exp) || claims.exp <= nowSeconds()) {
    throw new CommerceError("auth_session_invalid", 401);
  }
  await requireActiveSubject(env, userId);
  return { token, user_id: providerUserId, expires_in: Math.min(claims.exp - nowSeconds(), 60) };
}
__name(clerkToken, "clerkToken");
__name2(clerkToken, "clerkToken");
function iosAuthorizationMarkup(id, nonce) {
  const callback = `com.blubberandbyte.waddlewars.auth://native-auth/return?request_id=${id}`;
  return `<main class="ios"><h1>Sign in to Waddle Wars</h1><p id="notice" role="status" aria-live="polite">Loading secure sign-in\u2026</p><div id="signin"></div><button id="connect" hidden disabled>Continue</button><p class="help">Continue only if you opened sign-in from Waddle Wars on this device.</p><details class="help"><summary>Security details</summary><p>Connection code: <strong>${id.slice(0, 8).toUpperCase()}</strong></p><p>This code should match the one shown in your game.</p></details></main>
<script nonce="${nonce}">(()=>{
  const button=document.getElementById('connect'),notice=document.getElementById('notice'),signin=document.getElementById('signin');
  const requestID=${JSON.stringify(id)};
  let mounted=false,phase='idle',loads=0;
  const fail=message=>{phase='failed';button.hidden=true;button.disabled=true;notice.textContent=message};
  async function connect(){
    if(phase!=='idle')return;
    const session=window.Clerk.session,user=window.Clerk.user;
    if(!session||!user)return;
    phase='connecting';button.disabled=true;button.hidden=true;notice.textContent='Signing you in\u2026';
    try{
      const token=await session.getToken();
      if(!token||window.Clerk.session!==session||window.Clerk.user!==user)throw Error();
      const result=await fetch('/api/commerce/native-auth/complete',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+token},body:JSON.stringify({request_id:requestID})});
      if(!result.ok||(await result.json()).connected!==true)throw Error();
      phase='done';notice.textContent='Signed in. Returning to Waddle Wars\u2026';window.location.replace(${JSON.stringify(callback)});
    }catch{fail('Sign-in could not finish. Close this sheet and try again from the game.')}
  }
  button.onclick=connect;
  async function setup(){try{
    if(!window.Clerk){if(++loads>150){fail('Sign-in is unavailable. Close this sheet and try again.');return}setTimeout(setup,100);return}
    await window.Clerk.load();
    const sync=()=>{
      if(phase!=='idle')return;
      if(window.Clerk.user&&window.Clerk.session){
        if(mounted){window.Clerk.unmountSignIn(signin);mounted=false}
        const name=window.Clerk.user.primaryEmailAddress?.emailAddress||window.Clerk.user.fullName||'your account';
        notice.textContent='Continue with '+name+'?';button.textContent='Continue to Waddle Wars';button.hidden=false;button.disabled=false;
      }else{
        button.hidden=true;button.disabled=true;notice.textContent='Sign in to save your progress.';
        if(!mounted){window.Clerk.mountSignIn(signin,{routing:'virtual',forceRedirectUrl:window.location.href,signUpForceRedirectUrl:window.location.href});mounted=true}
      }
    };
    sync();window.Clerk.addListener(sync);
  }catch{fail('Sign-in is unavailable. Close this sheet and try again.')}}
  setup();
})();<\/script>`;
}
__name(iosAuthorizationMarkup, "iosAuthorizationMarkup");
__name2(iosAuthorizationMarkup, "iosAuthorizationMarkup");
function iosV2AuthorizationMarkup(id, nonce) {
  const callback = `com.blubberandbyte.waddlewars.auth://native-auth/return?request_id=${id}&code=`;
  return `<main class="ios"><p id="notice" role="status" aria-live="polite">Loading secure sign-in\u2026</p><div id="signin"></div></main>
<script nonce="${nonce}">(()=>{
  const notice=document.getElementById('notice'),signin=document.getElementById('signin');
  let mounted=false,phase='idle',loads=0;
  const fail=()=>{phase='failed';notice.textContent='Sign-in could not finish. Close this sheet and try again from the game.'};
  async function complete(){
    if(phase!=='idle')return;
    const session=window.Clerk.session,user=window.Clerk.user;if(!session||!user)return;
    phase='connecting';notice.textContent='Signing you in\u2026';
    try{
      const token=await session.getToken();
      if(!token||window.Clerk.session!==session||window.Clerk.user!==user)throw Error();
      const result=await fetch('/api/commerce/native-auth/complete',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+token},body:JSON.stringify({request_id:${JSON.stringify(id)},flow_version:2})});
      if(!result.ok)throw Error();const reply=await result.json();
      if(reply.connected!==true||typeof reply.callback_code!=='string'||!/^[A-Za-z0-9_-]{43}$/.test(reply.callback_code))throw Error();
      phase='done';notice.textContent='Returning to Waddle Wars\u2026';window.location.replace(${JSON.stringify(callback)}+reply.callback_code);
    }catch{fail()}
  }
  async function setup(){try{
    if(!window.Clerk){if(++loads>150){fail();return}setTimeout(setup,100);return}
    await window.Clerk.load();
    const sync=()=>{if(phase!=='idle')return;
      if(window.Clerk.user&&window.Clerk.session){if(mounted){window.Clerk.unmountSignIn(signin);mounted=false}void complete()}
      else{notice.textContent='Sign in to save your progress.';if(!mounted){window.Clerk.mountSignIn(signin,{routing:'virtual',forceRedirectUrl:window.location.href,signUpForceRedirectUrl:window.location.href});mounted=true}}
    };sync();window.Clerk.addListener(sync);
  }catch{fail()}}setup();
})();<\/script>`;
}
__name(iosV2AuthorizationMarkup, "iosV2AuthorizationMarkup");
__name2(iosV2AuthorizationMarkup, "iosV2AuthorizationMarkup");
function authorizationPage(env, configurationValue, id, nonce, presentation, flowVersion) {
  const scriptURL = `${configurationValue.issuer}/npm/@clerk/clerk-js@5/dist/clerk.browser.js`;
  const pk = env.COMMERCE_CLERK_PUBLISHABLE_KEY;
  const callback = presentation === "ios" ? `com.blubberandbyte.waddlewars.auth://native-auth/return?request_id=${id}` : null;
  const returnScript = callback ? `window.location.replace(${JSON.stringify(callback)});` : "";
  const html = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${presentation === "ios" ? "Sign in to Waddle Wars" : "Connect Waddle Wars"}</title>
<style nonce="${nonce}">body{margin:0;background:#102038;color:#edf5ff;font:18px system-ui}main{max-width:520px;margin:6vh auto;padding:24px}h1{font-size:30px}#connect{padding:14px 22px;border:0;border-radius:12px;background:#80d0f7;color:#102038;font:700 18px system-ui}#connect:disabled{opacity:.4}#notice{line-height:1.5}#signin{margin:24px 0}.ios{box-sizing:border-box;max-width:440px;margin:24px auto;padding:24px;background:#faf7ef;color:#112b50;border-radius:20px}.ios h1{font-size:26px;line-height:1.2;margin:0 0 16px}.ios #signin{display:flex;justify-content:center;margin:20px 0;min-width:0}.ios #signin>div{width:100%;max-width:100%;min-width:0}.ios #signin .cl-rootBox,.ios #signin .cl-cardBox,.ios #signin .cl-card{max-width:100%;min-width:0;box-sizing:border-box}.ios .help{font-size:14px;line-height:1.5;color:#49617a}.ios #connect{background:#ef4d3e;color:white;width:100%}@media(max-width:480px){.ios{margin:16px 12px;padding:20px 12px}}#connect[hidden]{display:none}</style>
<script nonce="${nonce}" async crossorigin="anonymous" data-clerk-publishable-key="${pk}" src="${scriptURL}"><\/script>
${presentation === "ios" ? flowVersion === 2 ? iosV2AuthorizationMarkup(id, nonce) : iosAuthorizationMarkup(id, nonce) : `<main><h1>Connect Waddle Wars</h1><p>Connection code: <strong>${id.slice(0, 8).toUpperCase()}</strong></p><p>Match this code with your game. Only connect if you started sign-in on your own device.</p><p id="notice">Loading account sign-in\u2026</p><div id="signin"></div><button id="connect" disabled>Connect this account to my game</button><p>No payment occurs here. Return to the game after connecting.</p></main>
<script nonce="${nonce}">(()=>{const button=document.getElementById('connect'),notice=document.getElementById('notice'),signin=document.getElementById('signin');let mounted=false;async function setup(){try{if(!window.Clerk){setTimeout(setup,100);return}await window.Clerk.load();const sync=()=>{if(window.Clerk.user&&window.Clerk.session){button.disabled=false;notice.textContent='Signed in as '+(window.Clerk.user.primaryEmailAddress?.emailAddress||window.Clerk.user.fullName||'your account')+'.';if(mounted){window.Clerk.unmountSignIn(signin);mounted=false}}else{button.disabled=true;notice.textContent='Sign in, then connect your account.';if(!mounted){window.Clerk.mountSignIn(signin,{routing:'virtual',forceRedirectUrl:window.location.href,signUpForceRedirectUrl:window.location.href});mounted=true}}};sync();window.Clerk.addListener(sync);button.onclick=async()=>{button.disabled=true;notice.textContent='Connecting\u2026';try{const token=await window.Clerk.session.getToken();const result=await fetch('/api/commerce/native-auth/complete',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+token},body:JSON.stringify({request_id:'${id}'})});if(!result.ok||(await result.json()).connected!==true)throw Error();notice.textContent='Account connected. Return to Waddle Wars.';button.hidden=true;${returnScript}}catch{notice.textContent='Connection expired or unavailable. Start sign-in again from your game.'}}}catch{notice.textContent='Account sign-in unavailable. Return to your game and try again.'}}setup()})();<\/script>`}</html>`;
  return new Response(html, { headers: {
    "Content-Type": "text/html; charset=utf-8",
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    // Clerk's official CSP guidance requires runtime inline styles and narrowly
    // scoped fraud-protection/image/worker hosts. Scripts still require our
    // nonce or a trusted provider host; never allow arbitrary inline script.
    "Content-Security-Policy": `default-src 'none'; script-src 'nonce-${nonce}' ${configurationValue.issuer} https://challenges.cloudflare.com https://*.protect.clerk.com; style-src 'unsafe-inline'; connect-src 'self' ${configurationValue.issuer} https://*.protect.clerk.com:*; img-src ${configurationValue.issuer} https://img.clerk.com data:; worker-src 'self' blob:; frame-src ${configurationValue.issuer} https://challenges.cloudflare.com https://*.protect.clerk.com; form-action 'self'; base-uri 'none'; frame-ancestors 'none'`
  } });
}
__name(authorizationPage, "authorizationPage");
__name2(authorizationPage, "authorizationPage");
async function handleNativeAuth(request, env, authenticate, { fetcher = fetch } = {}) {
  const url = new URL(request.url);
  const path = url.pathname;
  if (!path.startsWith("/api/commerce/native-auth/")) return null;
  try {
    const config = configuration(env, request);
    if (request.method === "OPTIONS") return new Response(null, {
      status: 204,
      headers: response(env, request, {}).headers
    });
    const peer = request.headers.get("CF-Connecting-IP") || "native-auth-unknown";
    const limit = await env.COMMERCE_AUTH_LIMITER.limit({ key: `native-auth:${peer}:${path.endsWith("/start") ? "start" : "flow"}` });
    if (!limit.success) throw new CommerceError("auth_rate_limited", 429);
    if (["/api/commerce/native-auth/authorize", "/api/commerce/native-auth/authorize-ios", "/api/commerce/native-auth/authorize-ios-v2"].includes(path) && request.method === "GET") {
      const id = url.searchParams.get("request_id");
      if (!UUID.test(id || "")) throw new CommerceError("invalid_auth_request");
      const row = await env.DB.prepare("SELECT * FROM commerce_native_auth_requests WHERE request_id = ?1").bind(id).first();
      if (!row || row.expires_at <= nowSeconds() || !["pending", "approved"].includes(row.state)) throw new CommerceError("auth_request_expired", 410);
      const presentation = path.endsWith("/authorize") ? "browser" : "ios";
      const flowVersion = path.endsWith("/authorize-ios-v2") ? 2 : 1;
      if (row.presentation !== presentation || Number(row.flow_version || 1) !== flowVersion || [...url.searchParams.keys()].some((key) => key !== "request_id") || url.searchParams.getAll("request_id").length !== 1) throw new CommerceError("invalid_auth_request");
      return authorizationPage(env, config, id, crypto.randomUUID(), presentation, flowVersion);
    }
    if (request.method !== "POST") throw new CommerceError("not_found", 404);
    const body = await jsonBody(request);
    if (path.endsWith("/start")) {
      if (!/^[A-Za-z0-9_-]{43}$/.test(body.challenge || "")) throw new CommerceError("invalid_auth_request");
      if (body.presentation !== void 0 && body.presentation !== "ios") throw new CommerceError("invalid_auth_request");
      if ("redirect_url" in body || "callback_url" in body) throw new CommerceError("invalid_auth_request");
      const presentation = body.presentation === "ios" ? "ios" : "browser";
      const flowVersion = body.flow_version === void 0 ? 1 : body.flow_version;
      if (![1, 2].includes(flowVersion) || flowVersion === 2 && presentation !== "ios") throw new CommerceError("invalid_auth_request");
      const id = crypto.randomUUID();
      const now = nowSeconds();
      await env.DB.batch([
        env.DB.prepare("DELETE FROM commerce_native_auth_sessions WHERE expires_at < ?1 OR revoked = 1").bind(now),
        env.DB.prepare(`DELETE FROM commerce_native_auth_requests WHERE expires_at < ?1
          AND request_id NOT IN (SELECT request_id FROM commerce_native_auth_sessions WHERE expires_at > ?2 AND revoked = 0)`).bind(now - 300, now)
      ]);
      await env.DB.prepare("INSERT INTO commerce_native_auth_requests(request_id, challenge, expires_at, created_at, presentation, flow_version) VALUES (?1, ?2, ?3, ?4, ?5, ?6)").bind(id, body.challenge, now + 300, now, presentation, flowVersion).run();
      return response(env, request, {
        request_id: id,
        expires_in: 300,
        interval: 3,
        presentation,
        flow_version: flowVersion,
        authorize_url: `${config.origin}/api/commerce/native-auth/${flowVersion === 2 ? "authorize-ios-v2" : presentation === "ios" ? "authorize-ios" : "authorize"}?request_id=${id}`
      });
    }
    if (path.endsWith("/complete")) {
      if (request.headers.get("Origin") !== config.origin) throw new CommerceError("origin_not_allowed", 403);
      const claims = await authenticate(env, request);
      if (!claims?.sub || !/^sess_[A-Za-z0-9]+$/.test(claims.sid || "")) throw new CommerceError("unauthorized", 401);
      const userId = env.ACCOUNT_SUBJECT_PREFIX === NATIVE_SUBJECT_PREFIX ? nativeStorageSubject(claims.sub) : claims.sub;
      await requireActiveSubject(env, userId);
      const row = await env.DB.prepare("SELECT * FROM commerce_native_auth_requests WHERE request_id = ?1").bind(body.request_id || "").first();
      if (!row || row.expires_at <= nowSeconds() || !["pending", "approved"].includes(row.state)) throw new CommerceError("auth_request_expired", 410);
      const flowVersion = body.flow_version === void 0 ? 1 : body.flow_version;
      if (![1, 2].includes(flowVersion) || Number(row.flow_version || 1) !== flowVersion) throw new CommerceError("invalid_auth_request");
      if (flowVersion === 2) {
        if (row.presentation !== "ios" || row.state !== "pending") throw new CommerceError("auth_request_already_approved", 409);
        const bytes = crypto.getRandomValues(new Uint8Array(32));
        const code = btoa(String.fromCharCode(...bytes)).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
        const hash = await sha256(code), now = nowSeconds();
        const approved2 = await env.DB.prepare(`UPDATE commerce_native_auth_requests SET state = 'approved', user_id = ?2,
          clerk_session_id = ?3, callback_code_hash = ?4, callback_code_expires_at = ?5
          WHERE request_id = ?1 AND state = 'pending' AND expires_at > ?6 AND flow_version = 2 AND presentation = 'ios'`).bind(row.request_id, userId, claims.sid, hash, Math.min(row.expires_at, now + 120), now).run();
        if (changedRows(approved2) !== 1) throw new CommerceError("auth_request_already_approved", 409);
        await requireActiveSubject(env, userId);
        return response(env, request, { connected: true, callback_code: code });
      }
      if (row.state === "approved" && (row.user_id !== userId || row.clerk_session_id !== claims.sid)) throw new CommerceError("auth_account_conflict", 409);
      await env.DB.prepare("UPDATE commerce_native_auth_requests SET state = 'approved', user_id = ?2, clerk_session_id = ?3 WHERE request_id = ?1 AND state = 'pending' AND expires_at > ?4").bind(row.request_id, userId, claims.sid, nowSeconds()).run();
      const approved = await env.DB.prepare("SELECT user_id, clerk_session_id FROM commerce_native_auth_requests WHERE request_id = ?1").bind(row.request_id).first();
      if (approved?.user_id !== userId || approved?.clerk_session_id !== claims.sid) throw new CommerceError("auth_account_conflict", 409);
      await requireActiveSubject(env, userId);
      return response(env, request, { connected: true });
    }
    if (path.endsWith("/cancel")) {
      const row = await requestWithVerifier(env, body, { allowExchanged: true });
      await env.DB.batch([
        env.DB.prepare("UPDATE commerce_native_auth_requests SET state = 'cancelled' WHERE request_id = ?1").bind(row.request_id),
        env.DB.prepare("UPDATE commerce_native_auth_sessions SET revoked = 1 WHERE request_id = ?1").bind(row.request_id)
      ]);
      return response(env, request, { cancelled: true });
    }
    if (path.endsWith("/token")) {
      const row = await requestWithVerifier(env, body);
      if (Number(row.flow_version || 1) === 2) {
        if (!CALLBACK_CODE.test(body.callback_code || "") || row.presentation !== "ios" || row.state !== "approved" || row.callback_code_consumed_at != null || row.callback_code_expires_at <= nowSeconds() || row.callback_code_hash !== await sha256(body.callback_code)) throw new CommerceError("invalid_callback_code", 401);
        const token2 = await clerkToken(env, row.user_id, row.clerk_session_id, authenticate, fetcher);
        const now = nowSeconds(), verifierHash = await sha256(body.verifier);
        const consumed = await env.DB.prepare(`UPDATE commerce_native_auth_requests SET state = 'exchanged', callback_code_consumed_at = ?7
          WHERE request_id = ?1 AND state = 'approved' AND user_id = ?2 AND clerk_session_id = ?3
          AND callback_code_hash = ?4 AND challenge = ?5 AND callback_code_expires_at > ?6 AND expires_at > ?6
          AND callback_code_consumed_at IS NULL AND flow_version = 2 AND presentation = 'ios'`).bind(row.request_id, row.user_id, row.clerk_session_id, row.callback_code_hash, row.challenge, now, now).run();
        if (changedRows(consumed) !== 1) throw new CommerceError("invalid_callback_code", 401);
        await env.DB.prepare(`INSERT INTO commerce_native_auth_sessions(request_id, verifier_hash, user_id, clerk_session_id, expires_at)
          SELECT request_id, ?2, user_id, clerk_session_id, ?5 FROM commerce_native_auth_requests
          WHERE request_id = ?1 AND user_id = ?3 AND clerk_session_id = ?4 AND state = 'exchanged'
          AND callback_code_consumed_at = ?6 AND callback_code_hash = ?7 ON CONFLICT DO NOTHING`).bind(row.request_id, verifierHash, row.user_id, row.clerk_session_id, now + 86400, now, row.callback_code_hash).run();
        await requireActiveSubject(env, row.user_id);
        const active2 = await env.DB.prepare(`SELECT s.* FROM commerce_native_auth_sessions s
          JOIN commerce_native_auth_requests r ON r.request_id = s.request_id
          WHERE s.request_id = ?1 AND r.state = 'exchanged' AND r.flow_version = 2`).bind(row.request_id).first();
        if (!active2 || active2.revoked || active2.verifier_hash !== verifierHash || active2.user_id !== row.user_id || active2.clerk_session_id !== row.clerk_session_id || active2.expires_at <= nowSeconds()) throw new CommerceError("auth_session_invalid", 401);
        return response(env, request, token2);
      }
      if (row.state === "pending") return response(env, request, { error: "authorization_pending" }, 409);
      if (!["approved", "exchanged"].includes(row.state)) throw new CommerceError("invalid_auth_request", 401);
      const token = await clerkToken(env, row.user_id, row.clerk_session_id, authenticate, fetcher);
      const hash = await sha256(body.verifier);
      await env.DB.batch([
        env.DB.prepare(`INSERT INTO commerce_native_auth_sessions(request_id, verifier_hash, user_id, clerk_session_id, expires_at)
          SELECT request_id, ?2, user_id, clerk_session_id, ?5 FROM commerce_native_auth_requests
          WHERE request_id = ?1 AND user_id = ?3 AND clerk_session_id = ?4 AND state IN ('approved', 'exchanged')
          ON CONFLICT DO NOTHING`).bind(row.request_id, hash, row.user_id, row.clerk_session_id, nowSeconds() + 86400),
        env.DB.prepare("UPDATE commerce_native_auth_requests SET state = 'exchanged' WHERE request_id = ?1 AND state = 'approved'").bind(row.request_id)
      ]);
      const active = await env.DB.prepare("SELECT * FROM commerce_native_auth_sessions WHERE request_id = ?1").bind(row.request_id).first();
      if (!active || active.revoked || active.verifier_hash !== hash || active.expires_at <= nowSeconds()) throw new CommerceError("auth_session_invalid", 401);
      await requireActiveSubject(env, active.user_id);
      return response(env, request, token);
    }
    if (path.endsWith("/refresh")) {
      if (!UUID.test(body.request_id || "") || !VERIFIER.test(body.verifier || "")) throw new CommerceError("invalid_auth_request");
      const hash = await sha256(body.verifier);
      const active = await env.DB.prepare("SELECT * FROM commerce_native_auth_sessions WHERE request_id = ?1").bind(body.request_id).first();
      if (!active || active.revoked || active.expires_at <= nowSeconds() || active.verifier_hash !== hash) throw new CommerceError("auth_session_invalid", 401);
      const token = await clerkToken(env, active.user_id, active.clerk_session_id, authenticate, fetcher);
      const current = await env.DB.prepare("SELECT * FROM commerce_native_auth_sessions WHERE request_id = ?1").bind(body.request_id).first();
      if (!current || current.request_id !== body.request_id || current.verifier_hash !== hash || current.user_id !== active.user_id || current.clerk_session_id !== active.clerk_session_id || current.revoked || current.expires_at <= nowSeconds()) throw new CommerceError("auth_session_invalid", 401);
      await requireActiveSubject(env, current.user_id);
      return response(env, request, token);
    }
    throw new CommerceError("not_found", 404);
  } catch (error) {
    return response(
      env,
      request,
      { error: error instanceof CommerceError ? error.code : "native_auth_unavailable" },
      error instanceof CommerceError ? error.status : 503
    );
  }
}
__name(handleNativeAuth, "handleNativeAuth");
__name2(handleNativeAuth, "handleNativeAuth");
function cloudProgressJSON(text) {
  const progress = JSON.parse(text);
  if (!progress || typeof progress !== "object" || Array.isArray(progress)) return null;
  for (const field of [
    "commerce",
    "account_deletion",
    "account_deletion_receipt",
    "account_deletion_receipts",
    "account_deletion_recovery_owner",
    "_cloud_owner"
  ]) delete progress[field];
  return JSON.stringify(progress);
}
__name(cloudProgressJSON, "cloudProgressJSON");
__name2(cloudProgressJSON, "cloudProgressJSON");
async function saveRevision(data) {
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(data));
  return Array.from(new Uint8Array(bytes), (value) => value.toString(16).padStart(2, "0")).join("");
}
__name(saveRevision, "saveRevision");
__name2(saveRevision, "saveRevision");
function changedRows2(result) {
  return Number(result?.meta?.changes ?? result?.changes ?? 0);
}
__name(changedRows2, "changedRows2");
__name2(changedRows2, "changedRows");
async function handleNativeSaveGet(env, request) {
  const claims = await authFromRequest(env, request);
  if (!claims) return json({ error: "unauthorized" }, 401);
  const row = await env.DB.prepare("SELECT data, updated_at FROM saves WHERE user_id = ?1").bind(claims.sub).first();
  const revisioned = new URL(request.url).searchParams.get("sync") === "2";
  if (!row) return json(revisioned ? { exists: false, sync_protocol: 2, revision: "absent" } : { exists: false });
  let progress;
  try {
    progress = cloudProgressJSON(row.data);
  } catch {
  }
  if (!progress) return json({ error: "invalid cloud save" }, 500);
  return json({
    exists: true,
    data: progress,
    updated_at: row.updated_at,
    ...revisioned ? { sync_protocol: 2, revision: await saveRevision(row.data) } : {}
  });
}
__name(handleNativeSaveGet, "handleNativeSaveGet");
__name2(handleNativeSaveGet, "handleNativeSaveGet");
async function handleNativeSavePut(env, request) {
  const claims = await authFromRequest(env, request);
  if (!claims) return json({ error: "unauthorized" }, 401);
  const text = await request.text();
  if (new TextEncoder().encode(text).byteLength > MAX_SAVE_BYTES) return json({ error: "save too large" }, 413);
  let progress, body;
  try {
    body = JSON.parse(text);
    progress = cloudProgressJSON(body?.sync_protocol === 2 ? JSON.stringify(body.progress) : text);
  } catch {
    return json({ error: "save must be JSON" }, 400);
  }
  if (!progress) return json({ error: "save must be an object" }, 400);
  const previous = await env.DB.prepare("SELECT data FROM saves WHERE user_id = ?1").bind(claims.sub).first();
  if (body?.sync_protocol === 2) {
    if (typeof body.base_revision !== "string" || !/^(absent|[a-f0-9]{64})$/.test(body.base_revision)) {
      return json({ error: "invalid save revision" }, 400);
    }
    const canonical = JSON.parse(progress);
    canonical.cloud_sync_version = 2;
    progress = JSON.stringify(canonical);
    const actualRevision = previous ? await saveRevision(previous.data) : "absent";
    if (body.base_revision !== actualRevision) return json({ error: "save_revision_conflict" }, 409);
    const result2 = previous ? await env.DB.prepare(`UPDATE saves SET data = ?2, updated_at = datetime('now')
          WHERE user_id = ?1 AND data = ?3
          AND NOT EXISTS (SELECT 1 FROM account_retirements WHERE user_id = ?1)`).bind(claims.sub, progress, previous.data).run() : await env.DB.prepare(`INSERT INTO saves (user_id, data, updated_at)
          SELECT ?1, ?2, datetime('now')
          WHERE NOT EXISTS (SELECT 1 FROM account_retirements WHERE user_id = ?1)
          ON CONFLICT(user_id) DO NOTHING`).bind(claims.sub, progress).run();
    if (changedRows2(result2) !== 1) return json({ error: "save_revision_conflict" }, 409);
    return json({ ok: true, sync_protocol: 2, revision: await saveRevision(progress) });
  }
  if (previous) {
    try {
      if (JSON.parse(previous.data)?.cloud_sync_version >= 2) {
        return json({ error: "save_client_upgrade_required" }, 409);
      }
    } catch {
      return json({ error: "invalid cloud save" }, 500);
    }
  }
  const result = previous ? await env.DB.prepare(`UPDATE saves SET data = ?2, updated_at = datetime('now')
        WHERE user_id = ?1 AND data = ?3
          AND NOT EXISTS (SELECT 1 FROM account_retirements WHERE user_id = ?1)`).bind(claims.sub, progress, previous.data).run() : await env.DB.prepare(`INSERT INTO saves (user_id, data, updated_at)
        SELECT ?1, ?2, datetime('now')
          WHERE NOT EXISTS (SELECT 1 FROM account_retirements WHERE user_id = ?1)
          ON CONFLICT(user_id) DO NOTHING`).bind(claims.sub, progress).run();
  if (changedRows2(result) !== 1) return json({ error: "save_revision_conflict" }, 409);
  return json({ ok: true });
}
__name(handleNativeSavePut, "handleNativeSavePut");
__name2(handleNativeSavePut, "handleNativeSavePut");
var __defProp22 = Object.defineProperty;
var __name22 = /* @__PURE__ */ __name2((target, value) => __defProp22(target, "name", { value, configurable: true }), "__name");
var RACE_COURSES = /* @__PURE__ */ new Set(["glacier", "aurora", "iceberg", "cinder", "hollow"]);
var BOUNDS = { time: [1e4, 18e5], endless: [1, 1e6], runner: [1, 1e9] };
function validBoard(mode, course) {
  return mode === "time" && RACE_COURSES.has(course) || mode === "endless" && course === "endless" || mode === "runner" && course === "runner";
}
__name(validBoard, "validBoard");
__name2(validBoard, "validBoard");
var CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
  "Access-Control-Max-Age": "86400"
};
var jwksCache = { issuer: null, keys: null, fetchedAt: 0 };
function json(body, status2 = 200) {
  return new Response(JSON.stringify(body), {
    status: status2,
    headers: { "Content-Type": "application/json", ...CORS }
  });
}
__name(json, "json");
__name2(json, "json");
__name22(json, "json");
function b64urlToBytes(s) {
  s = s.replace(/-/g, "+").replace(/_/g, "/");
  s += "=".repeat((4 - s.length % 4) % 4);
  const bin = atob(s);
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}
__name(b64urlToBytes, "b64urlToBytes");
__name2(b64urlToBytes, "b64urlToBytes");
__name22(b64urlToBytes, "b64urlToBytes");
async function getJwk(issuer, kid) {
  const now = Date.now();
  if (jwksCache.issuer !== issuer || !jwksCache.keys || now - jwksCache.fetchedAt > 36e5) {
    const r = await fetch(`${issuer}/.well-known/jwks.json`);
    if (!r.ok) return null;
    jwksCache = { issuer, keys: (await r.json()).keys || [], fetchedAt: now };
  }
  return jwksCache.keys.find((k) => k.kid === kid) || null;
}
__name(getJwk, "getJwk");
__name2(getJwk, "getJwk");
__name22(getJwk, "getJwk");
async function verifyClerkJwt(env, token) {
  try {
    const [h, p, sig] = token.split(".");
    if (!h || !p || !sig) return null;
    const dec = new TextDecoder();
    const header = JSON.parse(dec.decode(b64urlToBytes(h)));
    const payload = JSON.parse(dec.decode(b64urlToBytes(p)));
    if (header.alg !== "RS256") return null;
    const issuer = acceptedClerkIssuer(env, payload.iss);
    if (!issuer) return null;
    const jwk = await getJwk(issuer, header.kid);
    if (!jwk) return null;
    const key = await crypto.subtle.importKey(
      "jwk",
      jwk,
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"]
    );
    const ok = await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      key,
      b64urlToBytes(sig),
      new TextEncoder().encode(`${h}.${p}`)
    );
    if (!ok) return null;
    const now = Date.now() / 1e3;
    if (payload.iss !== issuer) return null;
    if (typeof payload.exp !== "number" || payload.exp < now - 5) return null;
    if (typeof payload.nbf === "number" && payload.nbf > now + 5) return null;
    if (!payload.sub) return null;
    return payload;
  } catch {
    return null;
  }
}
__name(verifyClerkJwt, "verifyClerkJwt");
__name2(verifyClerkJwt, "verifyClerkJwt");
__name22(verifyClerkJwt, "verifyClerkJwt");
function sanitizeName(raw) {
  if (typeof raw !== "string") return null;
  const cleaned = raw.replace(/[^A-Za-z0-9 _\-\.]/g, "").trim().slice(0, 20);
  return cleaned.length >= 2 ? cleaned : null;
}
__name(sanitizeName, "sanitizeName");
__name2(sanitizeName, "sanitizeName");
__name22(sanitizeName, "sanitizeName");
async function displayName(env, userId) {
  const profile = await env.DB.prepare("SELECT name FROM profiles WHERE user_id = ?1").bind(userId).first();
  if (profile?.name) return profile.name;
  return "Penguin";
}
__name(displayName, "displayName");
__name2(displayName, "displayName");
__name22(displayName, "displayName");
async function authFromRequest(env, request) {
  const auth = request.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return null;
  const claims = await verifyClerkJwt(env, auth.slice(7));
  if (claims && (env.NATIVE_ACCOUNTS_ENABLED === "true" && claims.iss === env.NATIVE_CLERK_ISSUER || env.ACCOUNT_SUBJECT_PREFIX === "clerk_live:")) {
    const scoped = { ...claims, sub: nativeStorageSubject(claims.sub) };
    if (!new URL(request.url).pathname.startsWith("/api/account/")) {
      try {
        await requireActiveSubject(env, scoped.sub);
      } catch {
        return null;
      }
    }
    return scoped;
  }
  return claims;
}
__name(authFromRequest, "authFromRequest");
__name2(authFromRequest, "authFromRequest");
__name22(authFromRequest, "authFromRequest");
async function handleLeaderboard(env, request, url) {
  const mode = url.searchParams.get("mode") || "time";
  const course = url.searchParams.get("course") || "glacier";
  if (!validBoard(mode, course)) return json({ error: "bad params" }, 400);
  const limit = Math.min(Math.max(parseInt(url.searchParams.get("limit") || "20", 10) || 20, 1), 100);
  const order = mode === "time" ? "ASC" : "DESC";
  const claims = await guestScoreIdentity(env, request) || await authFromRequest(env, request);
  const rows = await env.DB.prepare(
    `SELECT user_id, name, value, RANK() OVER (ORDER BY value ${order}) AS rank
     FROM scores WHERE mode = ?1 AND course = ?2
     ORDER BY value ${order}, created_at ASC, user_id ASC LIMIT ?3`
  ).bind(mode, course, limit).all();
  const entries = (rows.results || []).map((r) => ({
    rank: r.rank,
    name: r.name,
    value: r.value,
    is_me: Boolean(claims && r.user_id === claims.sub)
  }));
  let me = null;
  if (claims) {
    const mine = await env.DB.prepare(
      "SELECT value FROM scores WHERE user_id = ?1 AND mode = ?2 AND course = ?3"
    ).bind(claims.sub, mode, course).first();
    if (mine) {
      const cmp = mode === "time" ? "<" : ">";
      const better = await env.DB.prepare(
        `SELECT COUNT(*) AS n FROM scores WHERE mode = ?1 AND course = ?2 AND value ${cmp} ?3`
      ).bind(mode, course, mine.value).first();
      me = { rank: (better?.n || 0) + 1, value: mine.value };
    }
  }
  return json({ mode, course, entries, me });
}
__name(handleLeaderboard, "handleLeaderboard");
__name2(handleLeaderboard, "handleLeaderboard");
__name22(handleLeaderboard, "handleLeaderboard");
async function handleSubmit(env, request) {
  const guest = await guestScoreIdentity(env, request, { write: true });
  const claims = guest || await authFromRequest(env, request);
  if (!claims) return json({ error: "unauthorized" }, 401);
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "bad json" }, 400);
  }
  const { mode, course } = body || {};
  const value = body?.value;
  if (!validBoard(mode, course)) return json({ error: "bad params" }, 400);
  if (guest && (mode !== "runner" || course !== "runner")) return json({ error: "bad params" }, 400);
  const [lo, hi] = BOUNDS[mode];
  if (!Number.isSafeInteger(value) || value < lo || value > hi) return json({ error: "bad value" }, 400);
  const customName = guest ? null : sanitizeName(body?.name);
  if (customName) {
    await env.DB.prepare(
      "INSERT INTO profiles (user_id, name) VALUES (?1, ?2) ON CONFLICT(user_id) DO UPDATE SET name = ?2"
    ).bind(claims.sub, customName).run();
  }
  const name = guest?.name || customName || await displayName(env, claims.sub);
  const cmp = mode === "time" ? "<" : ">";
  const insert = guest ? `SELECT ?1, ?2, ?3, ?4, ?5 WHERE EXISTS (
         SELECT 1 FROM leaderboard_guests WHERE guest_id = ?6 AND token_sha256 = ?7)` : "VALUES (?1, ?2, ?3, ?4, ?5)";
  const values = [claims.sub, name, mode, course, value];
  if (guest) values.push(guest.guest_id, guest.token_sha256);
  const written = await env.DB.prepare(
    `INSERT INTO scores (user_id, name, mode, course, value) ${insert}
     ON CONFLICT(user_id, mode, course) DO UPDATE SET value = excluded.value,
       name = excluded.name, created_at = datetime('now')
     WHERE excluded.value ${cmp} scores.value
     RETURNING value`
  ).bind(...values).first();
  const improved = Boolean(written);
  if (!improved && !guest) {
    await env.DB.prepare("UPDATE scores SET name = ?2 WHERE user_id = ?1 AND mode = ?3 AND course = ?4").bind(claims.sub, name, mode, course).run();
  }
  const best = written?.value ?? (await env.DB.prepare(
    "SELECT value FROM scores WHERE user_id = ?1 AND mode = ?2 AND course = ?3"
  ).bind(claims.sub, mode, course).first())?.value;
  if (guest && best === void 0) return json({ error: "guest_token_invalid" }, 401);
  const betterCount = await env.DB.prepare(
    `SELECT COUNT(*) AS n FROM scores WHERE mode = ?1 AND course = ?2 AND value ${cmp} ?3`
  ).bind(mode, course, best).first();
  return json({ ok: true, improved, best, rank: (betterCount?.n || 0) + 1, name });
}
__name(handleSubmit, "handleSubmit");
__name2(handleSubmit, "handleSubmit");
__name22(handleSubmit, "handleSubmit");
async function handleProfile(env, request) {
  const claims = await authFromRequest(env, request);
  if (!claims) return json({ error: "unauthorized" }, 401);
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "bad json" }, 400);
  }
  const name = sanitizeName(body?.name);
  if (!name) return json({ error: "bad name (2-20 chars, letters/numbers/space/-_.)" }, 400);
  await env.DB.prepare(
    "INSERT INTO profiles (user_id, name) VALUES (?1, ?2) ON CONFLICT(user_id) DO UPDATE SET name = ?2"
  ).bind(claims.sub, name).run();
  await env.DB.prepare("UPDATE scores SET name = ?2 WHERE user_id = ?1").bind(claims.sub, name).run();
  return json({ ok: true, name });
}
__name(handleProfile, "handleProfile");
__name2(handleProfile, "handleProfile");
__name22(handleProfile, "handleProfile");
async function handleProfileGet(env, request) {
  const claims = await authFromRequest(env, request);
  if (!claims) return json({ error: "unauthorized" }, 401);
  const profile = await env.DB.prepare("SELECT name FROM profiles WHERE user_id = ?1").bind(claims.sub).first();
  return json({ name: profile?.name || "" });
}
__name(handleProfileGet, "handleProfileGet");
__name2(handleProfileGet, "handleProfileGet");
var MAX_SAVE_BYTES = 128 * 1024;
async function handleSaveGet(env, request) {
  const claims = await authFromRequest(env, request);
  if (!claims) return json({ error: "unauthorized" }, 401);
  const row = await env.DB.prepare("SELECT data, updated_at FROM saves WHERE user_id = ?1").bind(claims.sub).first();
  if (!row) return json({ exists: false });
  return json({ exists: true, data: row.data, updated_at: row.updated_at });
}
__name(handleSaveGet, "handleSaveGet");
__name2(handleSaveGet, "handleSaveGet");
__name22(handleSaveGet, "handleSaveGet");
async function handleSavePut(env, request) {
  const claims = await authFromRequest(env, request);
  if (!claims) return json({ error: "unauthorized" }, 401);
  const text = await request.text();
  if (text.length > MAX_SAVE_BYTES) return json({ error: "save too large" }, 413);
  try {
    JSON.parse(text);
  } catch {
    return json({ error: "save must be JSON" }, 400);
  }
  await env.DB.prepare(
    `INSERT INTO saves (user_id, data, updated_at) VALUES (?1, ?2, datetime('now'))
     ON CONFLICT(user_id) DO UPDATE SET data = ?2, updated_at = datetime('now')`
  ).bind(claims.sub, text).run();
  return json({ ok: true });
}
__name(handleSavePut, "handleSavePut");
__name2(handleSavePut, "handleSavePut");
__name22(handleSavePut, "handleSavePut");
var worker_default = {
  async scheduled(_event, env, ctx) {
    const nativeEnv = nativeAccountEnvironment(env);
    if (nativeEnv) await retryPendingIdentityDeletions(nativeEnv, { limit: 5 });
  },
  async fetch(request, env) {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
    const url = new URL(request.url);
    try {
      if (url.pathname === "/api/health") return json({ ok: true });
      if (url.pathname === "/api/guests" && request.method === "POST") {
        const response2 = json(await registerGuest(env, request), 201);
        response2.headers.set("Cache-Control", "no-store");
        return response2;
      }
      if (url.pathname === "/api/guests/me" && request.method === "DELETE") {
        return json(await deleteGuest(env, request));
      }
      if (url.pathname.startsWith("/api/commerce/native-auth/") || url.pathname.startsWith("/api/account/")) {
        const nativeEnv = nativeAccountEnvironment(env);
        if (!nativeEnv) return json({ error: "native_auth_unavailable" }, 503);
        if (url.pathname.startsWith("/api/commerce/native-auth/"))
          return await handleNativeAuth(request, nativeEnv, async (_env, req) => {
            const bearer = req.headers.get("Authorization") || "";
            return bearer.startsWith("Bearer ") ? verifyClerkJwt(nativeEnv, bearer.slice(7)) : null;
          });
        return await handleAccountLifecycle(request, nativeEnv, authFromRequest);
      }
      if (url.pathname === "/api/leaderboard" && request.method === "GET") {
        return await handleLeaderboard(env, request, url);
      }
      if (url.pathname === "/api/scores" && request.method === "POST") {
        return await handleSubmit(env, request);
      }
      if (url.pathname === "/api/profile" && request.method === "GET") {
        return await handleProfileGet(env, request);
      }
      if (url.pathname === "/api/profile" && request.method === "POST") {
        return await handleProfile(env, request);
      }
      if (url.pathname === "/api/save" && request.method === "GET") {
        const identity = await authFromRequest(env, request);
        if (identity?.sub?.startsWith("clerk_live:"))
          return await handleNativeSaveGet(env, request);
        return await handleSaveGet(env, request);
      }
      if (url.pathname === "/api/save" && request.method === "PUT") {
        const identity = await authFromRequest(env, request);
        if (identity?.sub?.startsWith("clerk_live:"))
          return await handleNativeSavePut(env, request);
        return await handleSavePut(env, request);
      }
      return json({ error: "not found" }, 404);
    } catch (e) {
      if (e instanceof CommerceError && e.code.startsWith("guest_"))
        return json({ error: e.code }, e.status);
      return json({ error: "internal" }, 500);
    }
  }
};
var AUDIENCE = "waddle-wars-staging-v2";
var MAX_AGE_SECONDS = 30 * 24 * 60 * 60;
var HEADER = "X-WW-Test-Access";
var CORS2 = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, X-WW-Test-Access",
  "Access-Control-Max-Age": "600"
};
function reply2(body, status2 = 200) {
  return new Response(JSON.stringify(body), {
    status: status2,
    headers: { ...CORS2, "Cache-Control": "no-store", "Content-Type": "application/json" }
  });
}
__name(reply2, "reply2");
function decodeBase64Url(value) {
  if (!/^[A-Za-z0-9_-]+$/.test(value) || value.length > 256) return null;
  try {
    const base64 = value.replace(/-/g, "+").replace(/_/g, "/");
    const decoded = atob(base64 + "=".repeat((4 - base64.length % 4) % 4));
    const bytes = Uint8Array.from(decoded, (char) => char.charCodeAt(0));
    const canonical = btoa(String.fromCharCode(...bytes)).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
    return canonical === value ? bytes : null;
  } catch {
    return null;
  }
}
__name(decodeBase64Url, "decodeBase64Url");
async function verifyStagingAccess(token, secret, now = Math.floor(Date.now() / 1e3)) {
  if (typeof secret !== "string" || !/^[0-9a-f]{64}$/.test(secret)) {
    return { ok: false, unavailable: true };
  }
  if (typeof token !== "string" || token.length > 512) return { ok: false };
  const parts = /^wwt1\.([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+)$/.exec(token);
  if (!parts) return { ok: false };
  const payloadBytes = decodeBase64Url(parts[1]);
  const signature = decodeBase64Url(parts[2]);
  if (!payloadBytes || !signature || signature.length !== 32) return { ok: false };
  let payload;
  try {
    payload = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(payloadBytes));
  } catch {
    return { ok: false };
  }
  if (!payload || Array.isArray(payload) || typeof payload !== "object" || Object.keys(payload).sort().join(",") !== "aud,exp,iat,nonce" || payload.aud !== AUDIENCE || !Number.isSafeInteger(payload.iat) || !Number.isSafeInteger(payload.exp) || typeof payload.nonce !== "string" || !/^[0-9a-f]{32}$/.test(payload.nonce) || !Number.isSafeInteger(now) || payload.iat > now + 60 || payload.exp <= now || payload.exp <= payload.iat || payload.exp - payload.iat > MAX_AGE_SECONDS) {
    return { ok: false };
  }
  try {
    const keyBytes = Uint8Array.from(secret.match(/../g), (hex) => parseInt(hex, 16));
    const key = await crypto.subtle.importKey(
      "raw",
      keyBytes,
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["verify"]
    );
    const valid = await crypto.subtle.verify(
      "HMAC",
      key,
      signature,
      new TextEncoder().encode(`wwt1.${parts[1]}`)
    );
    return valid ? { ok: true, expires_at: payload.exp } : { ok: false };
  } catch {
    return { ok: false, unavailable: true };
  }
}
__name(verifyStagingAccess, "verifyStagingAccess");
function allowedRoute(path, method) {
  return path === "/api/leaderboard" && method === "GET" || path === "/api/scores" && method === "POST" || path === "/api/guests" && method === "POST" || path === "/api/guests/me" && method === "DELETE";
}
__name(allowedRoute, "allowedRoute");
function addCors(response2) {
  const headers2 = new Headers(response2.headers);
  for (const [key, value] of Object.entries(CORS2)) headers2.set(key, value);
  return new Response(response2.body, { status: response2.status, statusText: response2.statusText, headers: headers2 });
}
__name(addCors, "addCors");
function createStagingWorker(base) {
  return {
    async fetch(request, env, context) {
      const url = new URL(request.url);
      if (request.method === "OPTIONS") {
        return new Response(null, { status: 204, headers: CORS2 });
      }
      if (url.pathname === "/api/health" && request.method === "GET") {
        return reply2({ ok: true, environment: "staging-v2" });
      }
      const validate = url.pathname === "/api/test-access" && request.method === "GET";
      if (!validate && !allowedRoute(url.pathname, request.method)) return reply2({ error: "not found" }, 404);
      const access = await verifyStagingAccess(request.headers.get(HEADER), env.STAGING_TEST_ACCESS_SECRET);
      if (!access.ok) return reply2(
        { error: access.unavailable ? "test_access_unavailable" : "test_access_invalid" },
        access.unavailable ? 503 : 401
      );
      if (validate) return reply2({ ok: true, expires_at: access.expires_at });
      return addCors(await base.fetch(request, env, context));
    }
  };
}
__name(createStagingWorker, "createStagingWorker");
var entry_default = createStagingWorker(worker_default);
export {
  entry_default as default
};
//# sourceMappingURL=worker.js.map

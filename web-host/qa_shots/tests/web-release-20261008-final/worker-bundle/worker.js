var __defProp = Object.defineProperty;
var __name = (target, value) => __defProp(target, "name", { value, configurable: true });

// src/feedback.js
var encoder = new TextEncoder();
var CATEGORIES = /* @__PURE__ */ new Set(["bug", "idea", "other"]);
var ORIGINS = /* @__PURE__ */ new Set([
  "https://waddlewars.io",
  "https://play.waddlewars.io",
  "https://waddlewars.ninjaconsulting.ai"
]);
function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" }
  });
}
__name(json, "json");
function validEmail(value) {
  return value.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);
}
__name(validEmail, "validEmail");
async function handleFeedback(request, env) {
  const origin = request.headers.get("Origin");
  if (!ORIGINS.has(origin)) {
    return json({ error: "Invalid origin" }, 403);
  }
  const response = request.method === "OPTIONS" ? new Response(null, { status: 204 }) : await submitFeedback(request, env);
  response.headers.set("Access-Control-Allow-Origin", origin);
  response.headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
  response.headers.set("Access-Control-Allow-Headers", "Content-Type");
  response.headers.set("Vary", "Origin");
  return response;
}
__name(handleFeedback, "handleFeedback");
async function submitFeedback(request, env) {
  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);
  if (!request.headers.get("Content-Type")?.toLowerCase().startsWith("application/json")) {
    return json({ error: "Expected JSON" }, 415);
  }
  const declaredSize = Number(request.headers.get("Content-Length") || 0);
  if (declaredSize > 12e3) return json({ error: "Feedback too long" }, 413);
  let data;
  try {
    const raw = await request.text();
    if (encoder.encode(raw).length > 12e3) return json({ error: "Feedback too long" }, 413);
    data = JSON.parse(raw);
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    return json({ error: "Invalid feedback" }, 400);
  }
  if (data.website) return json({ ok: true });
  const category = data.category;
  const message = typeof data.message === "string" ? data.message.trim() : "";
  const email = typeof data.email === "string" ? data.email.trim() : "";
  const context = typeof data.context === "string" ? data.context.trim() : "";
  if (!CATEGORIES.has(category) || message.length < 10 || message.length > 2e3 || context.length > 160 || /[\r\n]/.test(context) || email && !validEmail(email)) {
    return json({ error: "Check category, message, and email" }, 400);
  }
  if (!env.FEEDBACK_LIMITER || !env.AWS_ACCESS_KEY_ID || !env.AWS_SECRET_ACCESS_KEY) {
    return json({ error: "Feedback unavailable. Please email support." }, 503);
  }
  const ip = request.headers.get("CF-Connecting-IP") || "unknown";
  const { success } = await env.FEEDBACK_LIMITER.limit({ key: `feedback:${ip}` });
  if (!success) return json({ error: "Too many messages. Try again later." }, 429);
  try {
    await sendFeedbackEmail(env, { category, message, email, context });
  } catch {
    return json({ error: "Could not send feedback. Please email support." }, 502);
  }
  return json({ ok: true });
}
__name(submitFeedback, "submitFeedback");
async function sendFeedbackEmail(env, feedback) {
  const region = env.AWS_REGION || "us-east-1";
  const from = env.SES_FROM_EMAIL || "support@waddlewars.io";
  const to = env.FEEDBACK_TO_EMAIL || "support@waddlewars.io";
  const payload = JSON.stringify({
    FromEmailAddress: from,
    Destination: { ToAddresses: [to] },
    ...feedback.email ? { ReplyToAddresses: [feedback.email] } : {},
    Content: { Simple: {
      Subject: { Data: `Waddle Wars feedback: ${feedback.category}`, Charset: "UTF-8" },
      Body: { Text: { Data: [
        `Category: ${feedback.category}`,
        `Reply email: ${feedback.email || "Not provided"}`,
        ...feedback.context ? [`Game: ${feedback.context}`] : [],
        "",
        feedback.message
      ].join("\n"), Charset: "UTF-8" } }
    } }
  });
  const endpoint = `https://email.${region}.amazonaws.com/v2/email/outbound-emails`;
  const headers = await awsHeaders({
    accessKeyId: env.AWS_ACCESS_KEY_ID,
    secretAccessKey: env.AWS_SECRET_ACCESS_KEY,
    region,
    payload
  });
  const response = await fetch(endpoint, {
    method: "POST",
    headers: { ...headers, "content-type": "application/json" },
    body: payload
  });
  if (!response.ok) throw new Error(`SES ${response.status}`);
}
__name(sendFeedbackEmail, "sendFeedbackEmail");
async function sha256Hex(value) {
  const bytes = typeof value === "string" ? encoder.encode(value) : value;
  return Array.from(
    new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
    (byte) => byte.toString(16).padStart(2, "0")
  ).join("");
}
__name(sha256Hex, "sha256Hex");
async function hmac(keyBytes, value) {
  const key = await crypto.subtle.importKey(
    "raw",
    keyBytes,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  return new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(value)));
}
__name(hmac, "hmac");
async function awsHeaders({ accessKeyId, secretAccessKey, region, payload }) {
  const now = /* @__PURE__ */ new Date();
  const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, "");
  const date = amzDate.slice(0, 8);
  const signedHeaders = "content-type;host;x-amz-date";
  const canonicalRequest = [
    "POST",
    "/v2/email/outbound-emails",
    "",
    `content-type:application/json
host:email.${region}.amazonaws.com
x-amz-date:${amzDate}
`,
    signedHeaders,
    await sha256Hex(payload)
  ].join("\n");
  const scope = `${date}/${region}/ses/aws4_request`;
  const stringToSign = [
    "AWS4-HMAC-SHA256",
    amzDate,
    scope,
    await sha256Hex(canonicalRequest)
  ].join("\n");
  const kDate = await hmac(encoder.encode(`AWS4${secretAccessKey}`), date);
  const kRegion = await hmac(kDate, region);
  const kService = await hmac(kRegion, "ses");
  const signingKey = await hmac(kService, "aws4_request");
  const signature = Array.from(
    await hmac(signingKey, stringToSign),
    (byte) => byte.toString(16).padStart(2, "0")
  ).join("");
  return {
    Authorization: `AWS4-HMAC-SHA256 Credential=${accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
    "x-amz-date": amzDate
  };
}
__name(awsHeaders, "awsHeaders");

// src/worker.js
var CONTENT_TYPES = {
  html: "text/html; charset=utf-8",
  css: "text/css; charset=utf-8",
  js: "text/javascript; charset=utf-8",
  wasm: "application/wasm",
  png: "image/png",
  ico: "image/x-icon",
  json: "application/json",
  xml: "application/xml; charset=utf-8",
  pck: "application/octet-stream",
  // Chrome will not treat a page as installable unless its manifest arrives
  // with this exact type, so the extension has to be known here as well as in
  // the upload script.
  webmanifest: "application/manifest+json",
  webp: "image/webp"
};
function cacheControl(key) {
  if (key.endsWith(".png")) return "public, max-age=86400";
  if (key === "index.html") return "no-store";
  return "public, max-age=0, must-revalidate";
}
__name(cacheControl, "cacheControl");
async function splitPack(request, env, key) {
  if (!/^releases\/[a-zA-Z0-9_-]+\/index\.pck$/.test(key)) return null;
  const manifest = await env.SITE.get(`${key}.parts.json`, { onlyIf: request.headers });
  if (manifest === null) return null;
  const headers = new Headers({
    "Content-Type": "application/octet-stream",
    "Cache-Control": cacheControl(key),
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "require-corp",
    "Cross-Origin-Resource-Policy": "cross-origin",
    etag: manifest.httpEtag
  });
  if (!manifest.body) return new Response(null, { status: 304, headers });
  if (manifest.size > 8192) return new Response("Invalid pack manifest", { status: 502 });
  let spec;
  try {
    spec = await new Response(manifest.body).json();
  } catch {
    return new Response("Invalid pack manifest", { status: 502 });
  }
  if (!spec || typeof spec !== "object" || spec.version !== 1 || !Array.isArray(spec.parts) || spec.parts.length < 1 || spec.parts.length > 16 || !Number.isSafeInteger(spec.bytes) || spec.bytes < 1 || !/^[0-9a-f]{64}$/.test(spec.sha256 || "") || spec.parts.some((p, i) => !p || p.key !== `${key}.part${i}` || !Number.isSafeInteger(p.bytes) || p.bytes < 1 || p.bytes > 100 * 1024 * 1024) || spec.parts.reduce((sum, p) => sum + p.bytes, 0) !== spec.bytes) {
    return new Response("Invalid pack manifest", { status: 502 });
  }
  headers.set("Content-Length", String(spec.bytes));
  if (request.method === "HEAD") return new Response(null, { headers });
  let index = 0, reader = null, remaining = 0;
  const body = new ReadableStream({
    async pull(controller) {
      try {
        while (true) {
          if (reader === null) {
            if (index === spec.parts.length) {
              controller.close();
              return;
            }
            const part = spec.parts[index++];
            const object = await env.SITE.get(part.key);
            if (!object?.body || object.size !== part.bytes) throw new Error("Incomplete release pack");
            reader = object.body.getReader();
            remaining = part.bytes;
          }
          const next = await reader.read();
          if (next.done) {
            reader.releaseLock();
            reader = null;
            if (remaining !== 0) throw new Error("Truncated release pack");
            continue;
          }
          remaining -= next.value.byteLength;
          if (remaining < 0) throw new Error("Oversized release pack part");
          controller.enqueue(next.value);
          return;
        }
      } catch (error) {
        if (reader) await reader.cancel().catch(() => {
        });
        controller.error(error);
      }
    },
    async cancel(reason) {
      if (reader) await reader.cancel(reason);
    }
  });
  const output = typeof FixedLengthStream === "function" ? body.pipeThrough(new FixedLengthStream(spec.bytes)) : body;
  return new Response(output, { headers });
}
__name(splitPack, "splitPack");
var worker_default = {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.hostname === "www.waddlewars.io") {
      url.hostname = "waddlewars.io";
      return Response.redirect(url.toString(), 308);
    }
    if (url.pathname === "/api/feedback") {
      if (url.hostname !== "waddlewars.io") return new Response("Not found", { status: 404 });
      return handleFeedback(request, env);
    }
    let key = decodeURIComponent(url.pathname.replace(/^\/+/, ""));
    if (key === "" && url.hostname === "waddlewars.io") {
      key = "oauth-home.html";
    } else if (key === "" || key.endsWith("/")) {
      key += "index.html";
    }
    const object = await env.SITE.get(key, {
      onlyIf: request.headers
    });
    if (object === null) {
      const pack = await splitPack(request, env, key);
      if (pack) return pack;
      return new Response("Not found", { status: 404 });
    }
    const ext0 = key.split(".").pop().toLowerCase();
    if (!("body" in object) || object.body === void 0) {
      const notModified = new Headers();
      notModified.set("Cache-Control", cacheControl(key));
      notModified.set("Cross-Origin-Opener-Policy", "same-origin");
      notModified.set("Cross-Origin-Embedder-Policy", "require-corp");
      notModified.set("Cross-Origin-Resource-Policy", "cross-origin");
      notModified.set("etag", object.httpEtag);
      return new Response(null, { status: 304, headers: notModified });
    }
    const ext = ext0;
    const headers = new Headers();
    headers.set("Content-Type", CONTENT_TYPES[ext] || "application/octet-stream");
    headers.set("Cache-Control", cacheControl(key));
    headers.set("Cross-Origin-Opener-Policy", "same-origin");
    headers.set("Cross-Origin-Embedder-Policy", "require-corp");
    headers.set("Cross-Origin-Resource-Policy", "cross-origin");
    headers.set("etag", object.httpEtag);
    return new Response(object.body, { headers });
  }
};
export {
  worker_default as default
};
//# sourceMappingURL=worker.js.map

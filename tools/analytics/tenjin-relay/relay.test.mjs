import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";
import { receive } from "./relay.mjs";

const NOW = Date.UTC(2026, 10, 24, 12);
const reference = "opaque.synthetic-test.ABc0123-xyz_98";
const qaDigest = createHash("sha256").update(reference).digest("hex");
const fixture = {
  RELAY_MODE: "live",
  PIXEL_ID: "synthetic-pixel",
  CAPI_TOKEN: "synthetic-capi-fixture",
  IOS_CALLBACK_TOKEN: "i".repeat(43),
  ANDROID_CALLBACK_TOKEN: "a".repeat(43),
  IOS_CHANNEL: "fixture-channel",
  ANDROID_CHANNEL: "fixture-channel",
  IOS_CAMPAIGN_ID: "fixture-ios",
  ANDROID_CAMPAIGN_ID: "fixture-android",
  IOS_MATCH_TYPE: "fixture-ios-deterministic",
  ANDROID_MATCH_TYPE: "fixture-android-deterministic",
  IOS_BINDINGS_VERIFIED: "true",
  ANDROID_BINDINGS_VERIFIED: "true",
  IOS_LIVE_APPROVED: "true",
  ANDROID_LIVE_APPROVED: "true",
  QA_CLICK_DIGESTS: "b".repeat(64),
};

function input(platform = "ios") {
  return new URLSearchParams({
    ad_network: fixture[platform.toUpperCase() + "_CHANNEL"],
    tenjin_campaign_id: "fixture-" + platform,
    match_type: "fixture-" + platform + "-deterministic",
    is_conversion_integer: "1",
    is_organic: "0",
    is_impression: "0",
    click_id: reference,
    acquired_at_ms: String(NOW),
  });
}

function request(platform = "ios", params = input(platform), token = fixture[platform.toUpperCase() + "_CALLBACK_TOKEN"]) {
  return new Request("https://relay.invalid/install/" + platform + "?" + params, {
    headers: { Authorization: "Bearer " + token },
  });
}

const neverSend = () => assert.fail("unexpected outbound request");
function spy(response = Response.json({ accepted_events: 1 })) {
  const calls = [];
  const send = async (url, options) => {
    calls.push({ url: String(url), ...options });
    return response.clone();
  };
  return { calls, send };
}

test("default and unrecognized modes contact nobody; checked-in Worker exposes no route or logs", async () => {
  for (const RELAY_MODE of [undefined, "disabled", "enabled"]) {
    assert.equal((await receive(request(), { ...fixture, RELAY_MODE }, neverSend, NOW)).status, 404);
  }
  const config = readFileSync(new URL("./wrangler.toml", import.meta.url), "utf8");
  for (const off of ['RELAY_MODE = "disabled"', "workers_dev = false", "preview_urls = false", "enabled = false"]) {
    assert.ok(config.includes(off));
  }
  assert.doesNotMatch(config, /^\s*(routes?|triggers)\s*=/m);
});

const probeURL = "https://relay.invalid/verify/tenjin-transport";
const publicBasic = { Authorization: "Basic " + btoa("probe:public-check") };
const formHeaders = { "Content-Type": "application/x-www-form-urlencoded; charset=utf-8" };
const publicForm = "transport_probe=public-check";

test("disabled-mode diagnostics distinguish public Basic, form, both, and neither without delivering events", async () => {
  const disabled = { RELAY_MODE: "disabled" };
  for (const [options, status] of [
    [{}, 422], [{ headers: publicBasic }, 204], [{ method: "POST", headers: publicBasic }, 204],
    [{ method: "POST", headers: formHeaders, body: publicForm }, 202],
    [{ method: "POST", headers: { ...formHeaders, ...publicBasic }, body: publicForm }, 200],
  ]) {
    const response = await receive(new Request(probeURL, options), disabled, neverSend, NOW);
    assert.equal(response.status, status);
    assert.equal(await response.text(), "");
    assert.equal(response.headers.get("Cache-Control"), "no-store");
  }
  for (const RELAY_MODE of [undefined, "live", "validate_only"]) {
    const valid = new Request(probeURL, { headers: publicBasic });
    assert.equal((await receive(valid, { RELAY_MODE }, neverSend, NOW)).status, 404);
  }
});

test("the public diagnostic rejects unrelated input and accepts its exact form across chunk boundaries", async () => {
  const env = { RELAY_MODE: "disabled" };
  for (const [url, options] of [
    [probeURL + "?transport_probe=public-check", { headers: publicBasic }], [probeURL, { method: "PUT", headers: publicBasic }],
    [probeURL, { headers: { Authorization: "Basic wrong" } }],
    [probeURL, { method: "POST", headers: { ...publicBasic, ...formHeaders }, body: publicForm + "&other=1" }],
    [probeURL, { method: "POST", headers: formHeaders, body: publicForm.slice(0, -1) }],
    [probeURL, { method: "POST", headers: publicBasic, body: publicForm }],
    [probeURL, { method: "POST", headers: { ...formHeaders, "Content-Length": "50000" }, body: publicForm }],
    [probeURL, { method: "POST", headers: { ...formHeaders, Authorization: "Bearer wrong" }, body: publicForm }],
  ]) {
    const r = await receive(new Request(url, options), env, neverSend, NOW);
    assert.equal(r.status, 422);
    assert.equal(await r.text(), "");
    assert.equal(r.headers.get("Cache-Control"), "no-store");
  }
  const stream = new ReadableStream({
    start(controller) {
      for (const s of ["transport_", "probe=public-", "check"]) controller.enqueue(new TextEncoder().encode(s));
      controller.close();
    },
  });
  const valid = new Request(probeURL, { method: "POST", body: stream, duplex: "half", headers: formHeaders });
  assert.equal((await receive(valid, env, neverSend, NOW)).status, 202);
});

test("both platforms require isolated header capabilities and exact platform readbacks", async () => {
  for (const platform of ["ios", "android"]) {
    const other = platform === "ios" ? "android" : "ios";
    assert.equal((await receive(request(platform, input(platform), fixture[other.toUpperCase() + "_CALLBACK_TOKEN"]), fixture, neverSend, NOW)).status, 403);
    assert.equal((await receive(request(platform, input(other)), fixture, neverSend, NOW)).status, 204);
    for (const key of ["CALLBACK_TOKEN", "CAMPAIGN_ID", "MATCH_TYPE", "CHANNEL", "BINDINGS_VERIFIED", "LIVE_APPROVED"]) {
      const env = { ...fixture, [platform.toUpperCase() + "_" + key]: "" };
      assert.equal((await receive(request(platform), env, neverSend, NOW)).status, 503);
    }
  }
  for (const patch of [
    { IOS_CALLBACK_TOKEN: fixture.ANDROID_CALLBACK_TOKEN }, { IOS_CALLBACK_TOKEN: "short" },
    { CAPI_TOKEN: fixture.IOS_CALLBACK_TOKEN },
    { IOS_MATCH_TYPE: "probabilistic" }, { IOS_MATCH_TYPE: "some_modeled_result" },
    { CAPI_TOKEN: "" }, { PIXEL_ID: "" }, { QA_CLICK_DIGESTS: "invalid" },
  ]) assert.equal((await receive(request(), { ...fixture, ...patch }, neverSend, NOW)).status, 503);
});

test("only the intended HTTPS GET route can accept a callback; missing authentication is rejected", async () => {
  for (const [url, method] of [
    ["http://relay.invalid/install/ios", "GET"], ["https://relay.invalid/install/web", "GET"],
    ["https://relay.invalid/install/ios/extra", "GET"], ["https://relay.invalid/install/ios", "POST"],
  ]) assert.equal((await receive(new Request(url, { method }), fixture, neverSend, NOW)).status, 404);
  const unsigned = new Request("https://relay.invalid/install/ios?" + input());
  assert.equal((await receive(unsigned, fixture, neverSend, NOW)).status, 403);
});

const tenjinFixture = {
  ...fixture,
  IOS_CALLBACK_URL_TOKEN: "s".repeat(43),
  ANDROID_CALLBACK_URL_TOKEN: "d".repeat(43),
  IOS_QUERY_LOG_REDACTION_VERIFIED: "true",
  ANDROID_QUERY_LOG_REDACTION_VERIFIED: "true",
};

function tenjinRequest(platform, params = input(platform), token = tenjinFixture[platform.toUpperCase() + "_CALLBACK_URL_TOKEN"]) {
  const query = new URLSearchParams(params);
  query.append("token", token);
  return new Request("https://relay.invalid/install/" + platform + "?" + query);
}

function directPolicy(platform) {
  const prefix = platform.toUpperCase();
  return { ...tenjinFixture, [prefix + "_MATCH_TYPE"]: undefined, [prefix + "_DIRECT_CLICKS_SINCE_MS"]: String(NOW - 1000) };
}

function directInput(platform) {
  const params = input(platform);
  params.delete("match_type");
  return params;
}

test("a verified platform policy accepts only paid click first opens since that policy took effect", async () => {
  for (const platform of ["ios", "android"]) {
    const env = directPolicy(platform);
    const params = directInput(platform);
    const cutoff = Number(env[platform.toUpperCase() + "_DIRECT_CLICKS_SINCE_MS"]);
    const { calls, send } = spy();
    for (const timestamp of [cutoff - 1, cutoff, NOW]) {
      params.set("acquired_at_ms", String(timestamp));
      assert.equal((await receive(tenjinRequest(platform, params), env, send, NOW)).status, 204);
    }
    assert.deepEqual(calls.map(call => JSON.parse(call.body).events[0].timestamp_ms), [cutoff, NOW]);
    for (const [field, value] of [["ad_network", "other"], ["tenjin_campaign_id", "other"], ["is_organic", "1"],
      ["is_impression", "1"], ["is_impression", ""], ["is_conversion_integer", "0"]]) {
      const ineligible = new URLSearchParams(params);
      ineligible.set(field, value);
      assert.equal((await receive(tenjinRequest(platform, ineligible), env, neverSend, NOW)).status, 204);
    }
    const other = platform === "ios" ? "android" : "ios";
    assert.equal((await receive(tenjinRequest(other, directInput(other)), env, neverSend, NOW)).status, 400);
  }
});

test("a dated channel policy cannot be inferred, mixed with an exact-match policy, or applied early", async () => {
  const platform = "android";
  const env = directPolicy(platform);
  const request = tenjinRequest(platform, directInput(platform));
  for (const patch of [
    { ANDROID_DIRECT_CLICKS_SINCE_MS: "" }, { ANDROID_DIRECT_CLICKS_SINCE_MS: "true" },
    { ANDROID_DIRECT_CLICKS_SINCE_MS: "0000000000000" }, { ANDROID_DIRECT_CLICKS_SINCE_MS: "2026-11-25" },
    { ANDROID_MATCH_TYPE: "claimed-match" }, { ANDROID_BINDINGS_VERIFIED: "" },
    { ANDROID_CHANNEL: "" }, { ANDROID_LIVE_APPROVED: "" }, { ANDROID_CAMPAIGN_ID: "" },
  ]) assert.equal((await receive(request, { ...env, ...patch }, neverSend, NOW)).status, 503);
  const futureInput = directInput(platform);
  futureInput.set("acquired_at_ms", String(NOW + 1));
  assert.equal((await receive(tenjinRequest(platform, futureInput),
    { ...env, ANDROID_DIRECT_CLICKS_SINCE_MS: String(NOW + 1) }, neverSend, NOW)).status, 204);
});

test("policy callbacks reject unrequested match evidence, duplicates, missing fields and device fields", async () => {
  const platform = "ios";
  const env = directPolicy(platform);
  const sample = directInput(platform);
  for (const key of sample.keys()) {
    const missing = new URLSearchParams(sample);
    missing.delete(key);
    assert.equal((await receive(tenjinRequest(platform, missing), env, neverSend, NOW)).status, 400);
    const duplicate = new URLSearchParams(sample);
    duplicate.append(key, sample.get(key));
    assert.equal((await receive(tenjinRequest(platform, duplicate), env, neverSend, NOW)).status, 400);
  }
  for (const [key, value] of [["match_type", "probabilistic"], ["match_type", "view_through"],
    ["match_type", "{{ad_network_short_id_match_type}}"], ["gaid", "test"], ["idfa", "test"]]) {
    const extra = new URLSearchParams(sample);
    extra.append(key, value);
    assert.equal((await receive(tenjinRequest(platform, extra), env, neverSend, NOW)).status, 400);
  }
});

test("verified channel policy also preserves opaque click references and QA separation", async () => {
  const platform = "ios";
  const env = directPolicy(platform);
  const values = ["oppref_abc", "opaque.synthetic+a/b=%25&x"];
  const { calls, send } = spy();
  for (const value of values) {
    const params = directInput(platform);
    params.set("click_id", value);
    const incoming = tenjinRequest(platform, params);
    const withQA = { ...env, QA_CLICK_DIGESTS: createHash("sha256").update(value).digest("hex") };
    await receive(incoming, withQA, neverSend, NOW);
    await receive(incoming, { ...env, RELAY_MODE: "validate_only" }, neverSend, NOW);
    assert.equal((await receive(incoming, { ...withQA, RELAY_MODE: "validate_only" }, send, NOW)).status, 204);
  }
  const bodies = calls.map(call => JSON.parse(call.body));
  assert.deepEqual(bodies.map(body => body.events[0].oppref), values);
  assert.ok(bodies.every(body => body.validate_only && !("user" in body.events[0])));
});

test("each Tenjin URL capability authenticates only its own platform; no inbound secret travels upstream", async () => {
  for (const platform of ["ios", "android"]) {
    const env = { ...tenjinFixture, [platform.toUpperCase() + "_CALLBACK_TOKEN"]: undefined };
    const { calls, send } = spy();
    const valid = tenjinRequest(platform);
    const response = await receive(valid, env, send, NOW);
    assert.equal(response.status, 204);
    assert.equal(await response.text(), "");
    assert.equal(calls.length, 1);
    const [call] = calls;
    assert.equal(call.url, "https://bzr.openai.com/v1/events?pid=synthetic-pixel");
    assert.deepEqual(call.headers, {Authorization: "Bearer " + env.CAPI_TOKEN, "Content-Type": "application/json"});
    assert.equal(JSON.parse(call.body).events[0].oppref, reference);
    for (const inboundSecret of [tenjinFixture.IOS_CALLBACK_URL_TOKEN, tenjinFixture.ANDROID_CALLBACK_URL_TOKEN]) {
      assert.ok(!JSON.stringify(call).includes(inboundSecret));
      assert.ok(!JSON.stringify([...response.headers]).includes(inboundSecret));
    }
    const other = platform === "ios" ? "android" : "ios";
    const wrongPlatform = tenjinRequest(platform, input(platform), env[other.toUpperCase() + "_CALLBACK_URL_TOKEN"]);
    assert.equal((await receive(wrongPlatform, env, send, NOW)).status, 403);
    assert.equal(calls.length, 1);
  }
});

test("query credentials require explicit per-platform setup, reject ambiguous credentials and never authorize by fallback", async () => {
  for (const platform of ["ios", "android"]) {
    const prefix = platform.toUpperCase();
    const other = platform === "ios" ? "ANDROID" : "IOS";
    const valid = tenjinRequest(platform);
    const { calls, send } = spy();
    const duplicate = new URL(valid.url);
    duplicate.searchParams.append("token", tenjinFixture[prefix + "_CALLBACK_URL_TOKEN"]);
    const both = new Request(valid, { headers: { Authorization: "Bearer " + tenjinFixture[prefix + "_CALLBACK_TOKEN"] } });
    const cases = [
      [valid, { ...tenjinFixture, RELAY_MODE: "disabled" }, 404],
      [valid, fixture, 503],
      [valid, { ...tenjinFixture, [prefix + "_QUERY_LOG_REDACTION_VERIFIED"]: undefined }, 503],
      [valid, { ...tenjinFixture, [prefix + "_CALLBACK_URL_TOKEN"]: "too-short" }, 503],
      [valid, { ...tenjinFixture, [other + "_CALLBACK_URL_TOKEN"]: tenjinFixture[prefix + "_CALLBACK_URL_TOKEN"] }, 503],
      [valid, { ...tenjinFixture, [other + "_CALLBACK_TOKEN"]: tenjinFixture[prefix + "_CALLBACK_URL_TOKEN"] }, 503],
      [valid, { ...tenjinFixture, CAPI_TOKEN: tenjinFixture[prefix + "_CALLBACK_URL_TOKEN"] }, 503],
      [tenjinRequest(platform, input(platform), tenjinFixture[prefix + "_CALLBACK_TOKEN"]), tenjinFixture, 403],
      [request(platform, input(platform), tenjinFixture[prefix + "_CALLBACK_URL_TOKEN"]), tenjinFixture, 403],
      [tenjinRequest(platform, input(platform), ""), tenjinFixture, 403],
      [new Request(duplicate), tenjinFixture, 400],
      [both, tenjinFixture, 400],
    ];
    for (const [incoming, env, status] of cases) {
      const response = await receive(incoming, env, send, NOW);
      assert.equal(response.status, status);
      assert.equal(await response.text(), "");
    }
    assert.equal(calls.length, 0);
  }
});

test("provider credentials in click references are never forwarded from either transport", async () => {
  const { calls, send } = spy();
  for (const credential of [tenjinFixture.CAPI_TOKEN, tenjinFixture.IOS_CALLBACK_TOKEN, tenjinFixture.ANDROID_CALLBACK_TOKEN,
    tenjinFixture.IOS_CALLBACK_URL_TOKEN, tenjinFixture.ANDROID_CALLBACK_URL_TOKEN]) {
    const params = input();
    params.set("click_id", credential);
    for (const incoming of [tenjinRequest("ios", params), request("ios", params)]) {
      assert.equal((await receive(incoming, tenjinFixture, send, NOW)).status, 400);
    }
  }
  assert.equal(calls.length, 0);
});

test("URL-authenticated test installs remain validation-only; a later open never leaves the receiver", async () => {
  const { calls, send } = spy();
  for (const platform of ["ios", "android"]) {
    const live = { ...tenjinFixture, QA_CLICK_DIGESTS: qaDigest };
    const validation = { ...live, RELAY_MODE: "validate_only" };
    const valid = tenjinRequest(platform);
    assert.equal((await receive(valid, live, send, NOW)).status, 204);
    const later = input(platform);
    later.set("is_conversion_integer", "0");
    assert.equal((await receive(tenjinRequest(platform, later), validation, send, NOW)).status, 204);
    assert.equal((await receive(valid, validation, send, NOW)).status, 204);
  }
  assert.equal(calls.length, 2);
  assert.ok(calls.every(call => JSON.parse(call.body).validate_only === true));
});

test("organic, impression, modeled, unknown, other campaign and later opens have no side effects", async () => {
  for (const [key, value] of [
    ["ad_network", "another-channel"], ["tenjin_campaign_id", "other-advertiser"],
    ["is_conversion_integer", "0"], ["is_organic", "1"], ["is_impression", "1"],
    ["is_impression", ""], ["match_type", "modeled"], ["match_type", "unrecognized"],
  ]) {
    const params = input(); params.set(key, value);
    assert.equal((await receive(request("ios", params), fixture, neverSend, NOW)).status, 204);
  }
});

test("duplicate, missing, extra or private fields, empty or unresolved references and stale times are rejected", async () => {
  const invalid = [];
  for (const key of ["ip", "idfa", "gaid", "country", "email", "user_agent", "token", "authorization"]) {
    const params = input(); params.set(key, "do-not-forward"); invalid.push(params);
  }
  for (const value of ["", " ", "{{click_id}}", "%7B%7Boppref%7D%7D", "undefined", "null", "N/A",
    "jane@example.org", "192.0.2.101", "https://example.org", "1e7dcbd2-c33f-48a0-91ae-5b7ec09a0551"]) {
    const params = input(); params.set("click_id", value); invalid.push(params);
  }
  for (const value of ["12.5", "0", String(NOW - 7 * 86400000 - 1), String(NOW + 600001)]) {
    const params = input(); params.set("acquired_at_ms", value); invalid.push(params);
  }
  const duplicate = input(); duplicate.append("click_id", reference); invalid.push(duplicate);
  const missing = input(); missing.delete("match_type"); invalid.push(missing);
  for (const params of invalid) {
    assert.equal((await receive(request("ios", params), fixture, neverSend, NOW)).status, 400);
  }
});

test("test clicks can only reach validation; other clicks never reach validation", async () => {
  const env = { ...fixture, QA_CLICK_DIGESTS: qaDigest };
  const validation = { ...env, RELAY_MODE: "validate_only", IOS_LIVE_APPROVED: "" };
  const { calls, send } = spy();
  assert.equal((await receive(request(), env, neverSend, NOW)).status, 204);
  assert.equal((await receive(request(), { ...validation, QA_CLICK_DIGESTS: "" }, neverSend, NOW)).status, 204);
  assert.equal((await receive(request(), validation, send, NOW)).status, 204);
  assert.equal(JSON.parse(calls[0].body).validate_only, true);
  assert.equal((await receive(request(), { ...env, QA_CLICK_DIGESTS: "" }, send, NOW)).status, 204);
  assert.equal(JSON.parse(calls[1].body).validate_only, false);
});

test("forward only fixed-origin install evidence; retries and concurrent deliveries keep the same dedupe ID", async () => {
  const { calls, send } = spy();
  const params = input(); params.set("acquired_at_ms", String(NOW - 123));
  await Promise.all([receive(request(), fixture, send, NOW), receive(request("ios", params), fixture, send, NOW)]);
  await receive(request("android"), fixture, send, NOW);
  const events = calls.map(c => JSON.parse(c.body).events[0]);
  assert.equal(events[0].id, events[1].id);
  assert.notEqual(events[0].id, events[2].id);
  assert.match(events[0].id, /^[a-zA-Z0-9_-]+$/);
  assert.ok(!events[0].id.includes(reference));
  assert.deepEqual(events.slice(0, 2).map(event => event.timestamp_ms).sort(), [NOW - 123, NOW]);
  for (const event of events) {
    assert.deepEqual(event, { id: event.id, type: "app_installed", action_source: "mobile_app",
      timestamp_ms: event.timestamp_ms, oppref: reference, data: { type: "customer_action" } });
  }
  for (const c of calls) {
    assert.equal(c.url, "https://bzr.openai.com/v1/events?pid=synthetic-pixel");
    assert.equal(c.redirect, "error");
    assert.deepEqual(Object.keys(c.headers).sort(), ["Authorization", "Content-Type"]);
    assert.equal(c.headers.Authorization, "Bearer " + fixture.CAPI_TOKEN);
    assert.equal(JSON.parse(c.body).validate_only, false);
  }
});

test("upstream failures remain retryable and never expose sensitive upstream responses", async () => {
  for (const result of [new Error("sensitive"), new Response("sensitive", { status: 429 }), new Response("", { status: 500 }),
    new Response("bad JSON"), Response.json({ accepted_events: 0 }), Response.json({ accepted_events: "1" })]) {
    const send = async () => { if (result instanceof Error) throw result; return result; };
    const response = await receive(request(), fixture, send, NOW);
    assert.ok([502, 503].includes(response.status)); assert.equal(await response.text(), "");
  }
});

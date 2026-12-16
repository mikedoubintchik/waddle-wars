#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";

const [targetUrlPrefix, captureReqPath, outDir, portArg] = process.argv.slice(2);
const cdpPort = portArg || "9223";
if (!targetUrlPrefix || !captureReqPath || !outDir) {
  console.error("Usage: capture_qa_gallery.mjs <url_prefix> <capture-request.json> <originals_dir> [cdp_port]");
  process.exit(2);
}

const req = JSON.parse(fs.readFileSync(captureReqPath, "utf8"));
const routes = [...new Set(req.requests.map((r) => r.id))];
console.log(`Loaded ${routes.length} unique routes from ${captureReqPath}`);

const targets = await (await fetch(`http://127.0.0.1:${cdpPort}/json/list`)).json();
const pageTarget = targets.find(
  (t) => t.type === "page" && typeof t.url === "string" && (t.url.startsWith(targetUrlPrefix) || (cdpPort !== "9223" && t.url === "about:blank"))
);
if (!pageTarget || !pageTarget.webSocketDebuggerUrl) {
  console.error("Could not find dedicated QA tab starting with:", targetUrlPrefix);
  console.error("Available URLs:", targets.map((t) => `${t.type}:${t.url}`));
  process.exit(1);
}
console.log(`Attaching CDP ONLY to dedicated QA target ${pageTarget.id} (${pageTarget.url})`);

class CDPClient {
  constructor(wsUrl) {
    this.ws = new WebSocket(wsUrl);
    this.nextId = 1;
    this.pending = new Map();
    this.ready = new Promise((resolve, reject) => {
      this.ws.addEventListener("open", resolve, { once: true });
      this.ws.addEventListener("error", reject, { once: true });
    });
    this.ws.addEventListener("message", (ev) => {
      const msg = JSON.parse(ev.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { resolve, reject } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) reject(new Error(`${msg.error.message} (${msg.error.code})`));
        else resolve(msg.result);
      }
    });
  }
  async send(method, params = {}) {
    await this.ready;
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }
  async evalJS(expression) {
    const res = await this.send("Runtime.evaluate", {
      expression,
      returnByValue: true,
      awaitPromise: false,
    });
    if (res.exceptionDetails) {
      throw new Error(res.exceptionDetails.text || JSON.stringify(res.exceptionDetails));
    }
    return res.result ? res.result.value : undefined;
  }
  close() {
    this.ws.close();
  }
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const cdp = new CDPClient(pageTarget.webSocketDebuggerUrl);
await cdp.ready;
await cdp.send("Page.enable");
await cdp.send("Runtime.enable");
await cdp.send("Emulation.setFocusEmulationEnabled", { enabled: true });

async function waitForReady(expectedRoute, expectedSize, requireTouch, timeoutMs = 60000) {
  const start = Date.now();
  let lastState = null;
  while (Date.now() - start < timeoutMs) {
    try {
      const s = await cdp.evalJS("window.__wwQA ? window.__wwQA.read() : null");
      if (s) {
        lastState = s;
        if (s.status === "error" || s.error) {
          throw new Error(`QA error on route ${expectedRoute}: ${s.error || JSON.stringify(s)}`);
        }
        const okRoute = s.route === expectedRoute;
        const okStatus = s.status === "ready";
        const okFrames = Number(s.settled_frames || 0) >= 2;
        const okSize =
          Array.isArray(s.canvas_backing) &&
          s.canvas_backing[0] === expectedSize[0] &&
          s.canvas_backing[1] === expectedSize[1];
        const okTouch = requireTouch ? Number(s.touch_points || 0) > 0 : Number(s.touch_points || 0) === 0;
        if (okRoute && okStatus && okFrames && okSize && okTouch) {
          return s;
        }
      }
    } catch (e) {
      if (String(e.message || e).includes("QA error on route")) throw e;
    }
    await sleep(150);
  }
  throw new Error(`Timed out waiting for ${expectedRoute} (${JSON.stringify(expectedSize)}): last=${JSON.stringify(lastState)}`);
}

async function runPass(orientation, width, height, mobile, touch) {
  console.log(`\n=== Starting ${orientation} pass (${width}x${height}, touch=${touch}) ===`);
  const dir = path.join(outDir, orientation);
  fs.mkdirSync(dir, { recursive: true });

  await cdp.send("Emulation.setDeviceMetricsOverride", {
    width,
    height,
    deviceScaleFactor: 1,
    mobile,
  });
  await cdp.send(
    "Emulation.setTouchEmulationEnabled",
    touch ? { enabled: true, maxTouchPoints: 5 } : { enabled: false }
  );

  const bootUrl = `${targetUrlPrefix}&qa_route=main_menu`;
  await cdp.send("Page.navigate", { url: bootUrl });
  await sleep(1000);
  await waitForReady("main_menu", [width, height], touch, 90000);

  for (let i = 0; i < routes.length; i++) {
    const id = routes[i];
    if (i > 0 || (await cdp.evalJS("window.__wwQA?.read()?.route")) !== id) {
      await cdp.evalJS(`window.__wwQA.route(${JSON.stringify(id)})`);
    }
    const state = await waitForReady(id, [width, height], touch, 60000);
    await sleep(120);
    const finalState = await cdp.evalJS("window.__wwQA.read()");
    const shot = await cdp.send("Page.captureScreenshot", {
      format: "jpeg",
      quality: 92,
      fromSurface: true,
    });
    const imgPath = path.join(dir, `${id}.jpg`);
    const sidePath = path.join(dir, `${id}.json`);
    fs.writeFileSync(imgPath, Buffer.from(shot.data, "base64"));
    fs.writeFileSync(sidePath, JSON.stringify(finalState) + "\n");
    if ((i + 1) % 10 === 0 || i === routes.length - 1 || i === 0) {
      console.log(`  [${orientation}] ${i + 1}/${routes.length} ${id} (${finalState.canvas_backing.join("x")})`);
    }
  }
}

try {
  await runPass("desktop", 1600, 900, false, false);
  await runPass("mobile", 430, 932, true, true);
  await cdp.evalJS("window.__wwQA && window.__wwQA.stop()");
  console.log("ALL CAPTURES COMPLETED CLEANLY");
} finally {
  cdp.close();
}

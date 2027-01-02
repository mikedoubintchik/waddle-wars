/**
 * Waddle Wars "Beat My First Run" Viral Challenge Hub & Score-Card Generator.
 * Pure functions are exported for unit testing in Node; DOM wiring runs only
 * when loaded in a browser document.
 */

import { createPortalAdapter } from './portal-sdk-adapter.js';

export const PLAY_BASE_URL = 'https://play.waddlewars.io/';
export const DEFAULT_HUB_URL = 'https://waddlewars.io/waddle-challenge/index.html';

export const COURSES = Object.freeze([
  {
    id: 'ridge-trail',
    name: 'Ridge Trail',
    biome: 'Daylight Glacier',
    distanceM: 1200,
    accent: '#8fe0ff',
    skyTop: '#082036',
    skyBottom: '#174c72',
  },
  {
    id: 'switchback-trail',
    name: 'Switchback Trail',
    biome: 'Dusk Canyon',
    distanceM: 1200,
    accent: '#ffb36b',
    skyTop: '#161b33',
    skyBottom: '#43335c',
  },
  {
    id: 'ramp-trail',
    name: 'Ramp Trail',
    biome: 'Aurora Summit',
    distanceM: 1200,
    accent: '#7cf7c9',
    skyTop: '#071b2d',
    skyBottom: '#124e59',
  },
  {
    id: 'waddle-run',
    name: 'Waddle Run',
    biome: 'Endless Avalanche',
    distanceM: 1500,
    accent: '#a8eaff',
    skyTop: '#061524',
    skyBottom: '#113c5c',
  },
]);

export const SKINS = Object.freeze([
  { id: 'body_classic', label: 'Classic Emperor', primary: '#1d2d44', belly: '#f4f9ff', beak: '#ff9f1c' },
  { id: 'body_adelie', label: 'Adelie Scout', primary: '#16253b', belly: '#e9f4ff', beak: '#ff7b54' },
  { id: 'body_chinstrap', label: 'Chinstrap Dash', primary: '#243b55', belly: '#f8fcff', beak: '#ffb703' },
  { id: 'body_gentoo', label: 'Gentoo Glide', primary: '#1b3a4b', belly: '#f2f9ff', beak: '#fb8500' },
  { id: 'body_macaroni', label: 'Macaroni Crest', primary: '#232946', belly: '#fff7e8', beak: '#ffd166' },
  { id: 'body_midnight', label: 'Midnight Frost', primary: '#0f172a', belly: '#cfe8ff', beak: '#38bdf8' },
  { id: 'body_rockhopper', label: 'Rockhopper Bolt', primary: '#2b2d42', belly: '#edf2f4', beak: '#ef476f' },
  { id: 'body_snowy', label: 'Snowy Alpine', primary: '#476a85', belly: '#ffffff', beak: '#ffbe0b' },
]);

export const DEFAULT_CHALLENGE = Object.freeze({
  challenger: 'FrostyRunner',
  course: 'ridge-trail',
  timeMs: 44820,
  seed: '20270102',
  skin: 'body_classic',
});

const COURSE_MAP = new Map(COURSES.map((c) => [c.id, c]));
const SKIN_MAP = new Map(SKINS.map((s) => [s.id, s]));

/**
 * Strip HTML tags, dangerous URI schemes, event handlers, control characters,
 * and angle brackets iteratively for defense-in-depth against nested payloads.
 */
export function sanitizeText(raw, maxLen = 24, fallback = 'Penguin') {
  if (raw === null || raw === undefined) return fallback;
  let text = String(raw);
  let prev;
  do {
    prev = text;
    text = text.replace(/<[^<>]*>/g, '');
    text = text.replace(/(?:javascript|vbscript|data)\s*:/gi, '');
    text = text.replace(/\bon[a-z]+\s*=/gi, '');
  } while (text !== prev);
  // Strip control characters and unsafe HTML metacharacters.
  text = text.replace(/[\u0000-\u001f\u007f<>"'`\\]/g, '');
  text = text.replace(/\s+/g, ' ').trim();
  if (!text) return fallback;
  return text.slice(0, maxLen).trim() || fallback;
}

/**
 * Normalize deterministic course seed to alphanumeric/numeric characters.
 */
export function sanitizeSeed(raw, fallback = DEFAULT_CHALLENGE.seed) {
  if (raw === null || raw === undefined) return String(fallback);
  const cleaned = String(raw)
    .replace(/[^a-zA-Z0-9_-]/g, '')
    .slice(0, 18);
  return cleaned || String(fallback);
}

/**
 * Compute deterministic FNV-1a 31-bit daily trail seed (matches daily-trail.html).
 */
export function computeDailySeed(dateInput = new Date()) {
  const date = dateInput instanceof Date ? dateInput : new Date(dateInput);
  const day = Number.isNaN(date.getTime())
    ? '2027-01-02'
    : date.toISOString().slice(0, 10);
  const id = `runner-daily-v2:${day}`;
  let seed = 2166136261n & 0x7fffffffn;
  const bytes = new TextEncoder().encode(id);
  for (const byte of bytes) {
    seed = ((seed ^ BigInt(byte)) * 16777619n) & 0x7fffffffn;
  }
  return String(Number(seed));
}

/**
 * Parse a time input ("42.85", "00:42.85", "1:08.4", or numeric ms/seconds) into clamped ms.
 */
export function parseTimeToMs(input, fallbackMs = DEFAULT_CHALLENGE.timeMs) {
  const MIN_MS = 1000;
  const MAX_MS = 3599990;

  if (typeof input === 'number' && Number.isFinite(input)) {
    const ms = input >= 1000 ? Math.round(input) : Math.round(input * 1000);
    return clamp(ms, MIN_MS, MAX_MS);
  }

  if (typeof input !== 'string') return fallbackMs;
  const trimmed = input.trim();
  if (!trimmed) return fallbackMs;

  // Format mm:ss.cc or m:ss or mm:ss.mmm
  const colonMatch = /^(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?$/.exec(trimmed);
  if (colonMatch) {
    const mins = Number(colonMatch[1]);
    const secs = Number(colonMatch[2]);
    if (secs >= 60) return fallbackMs;
    const fracRaw = colonMatch[3] || '0';
    const fracMs =
      fracRaw.length === 1
        ? Number(fracRaw) * 100
        : fracRaw.length === 2
          ? Number(fracRaw) * 10
          : Number(fracRaw);
    return clamp(mins * 60000 + secs * 1000 + fracMs, MIN_MS, MAX_MS);
  }

  // Raw seconds float like "44.82" or integer milliseconds like "44820"
  const numMatch = /^(\d+(?:\.\d{1,3})?)$/.exec(trimmed);
  if (numMatch) {
    const val = Number(numMatch[1]);
    if (!Number.isFinite(val)) return fallbackMs;
    const hasDecimal = trimmed.includes('.');
    const ms = !hasDecimal && val >= 1000 ? Math.round(val) : Math.round(val * 1000);
    return clamp(ms, MIN_MS, MAX_MS);
  }

  return fallbackMs;
}

/**
 * Format milliseconds into MM:SS.CC (e.g. 44820 -> "00:44.82").
 */
export function formatTimeMs(ms) {
  const safeMs = clamp(Math.round(Number(ms) || DEFAULT_CHALLENGE.timeMs), 1000, 3599990);
  const totalCentis = Math.floor(safeMs / 10);
  const centis = totalCentis % 100;
  const totalSeconds = Math.floor(totalCentis / 100);
  const seconds = totalSeconds % 60;
  const minutes = Math.floor(totalSeconds / 60);
  return `${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}.${String(centis).padStart(2, '0')}`;
}

export function getCourseMeta(courseId) {
  const key = String(courseId || '').trim().toLowerCase();
  return COURSE_MAP.get(key) || COURSES[0];
}

export function getSkinMeta(skinId) {
  const key = String(skinId || '').trim().toLowerCase();
  return SKIN_MAP.get(key) || SKINS[0];
}

export function normalizeChallenge(raw = {}) {
  const course = getCourseMeta(raw.course);
  const skin = getSkinMeta(raw.skin);
  const timeMs = parseTimeToMs(raw.timeMs ?? raw.time, DEFAULT_CHALLENGE.timeMs);
  return {
    challenger: sanitizeText(raw.challenger, 24, DEFAULT_CHALLENGE.challenger),
    course: course.id,
    timeMs,
    timeFormatted: formatTimeMs(timeMs),
    seed: sanitizeSeed(raw.seed, DEFAULT_CHALLENGE.seed),
    skin: skin.id,
  };
}

/**
 * Format clean headline & pace stats for UI and Canvas score cards.
 */
export function formatScoreSummary(challengeInput) {
  const c = normalizeChallenge(challengeInput);
  const course = getCourseMeta(c.course);
  const skin = getSkinMeta(c.skin);
  const seconds = c.timeMs / 1000;
  const speedMps = (course.distanceM / seconds).toFixed(1);
  return {
    headline: `Beat ${c.challenger}'s ${c.timeFormatted}`,
    courseLabel: `${course.name} (${course.distanceM.toLocaleString('en-US')} m)`,
    biome: course.biome,
    skinLabel: skin.label,
    paceLabel: `${speedMps} m/s avg pace`,
    seedLabel: `#${c.seed}`,
  };
}

/**
 * Encode challenge state into a compact URL-safe token for ?challenge=...
 */
export function encodeChallengeToken(challengeInput) {
  const c = normalizeChallenge(challengeInput);
  const payload = JSON.stringify({
    v: 1,
    n: c.challenger,
    c: c.course,
    t: c.timeMs,
    s: c.seed,
    k: c.skin,
  });
  return base64UrlEncode(payload);
}

/**
 * Decode compact challenge token safely. Returns null on malformed input.
 */
export function decodeChallengeToken(token) {
  if (!token || typeof token !== 'string' || token.length > 512) return null;
  try {
    const json = base64UrlDecode(token);
    const parsed = JSON.parse(json);
    if (!parsed || typeof parsed !== 'object') return null;
    return normalizeChallenge({
      challenger: parsed.n,
      course: parsed.c,
      timeMs: parsed.t,
      seed: parsed.s,
      skin: parsed.k,
    });
  } catch {
    return null;
  }
}

/**
 * Parse deterministic URL query params (?challenger=...&course=...&time=...&seed=...&skin=...)
 * or compact ?challenge=<token>.
 */
export function parseChallengeFromSearch(searchString = '') {
  const params = new URLSearchParams(String(searchString || ''));
  const tokenParam = params.get('challenge');
  const hasExplicit =
    params.has('challenger') ||
    params.has('course') ||
    params.has('time') ||
    params.has('seed') ||
    params.has('skin');

  if (tokenParam && !hasExplicit) {
    const decoded = decodeChallengeToken(tokenParam);
    if (decoded) {
      return { ...decoded, isIncomingChallenge: true };
    }
  }

  const base = tokenParam ? decodeChallengeToken(tokenParam) || DEFAULT_CHALLENGE : DEFAULT_CHALLENGE;
  const merged = normalizeChallenge({
    challenger: params.has('challenger') ? params.get('challenger') : base.challenger,
    course: params.has('course') ? params.get('course') : base.course,
    time: params.has('time') ? params.get('time') : base.timeMs,
    seed: params.has('seed') ? params.get('seed') : base.seed,
    skin: params.has('skin') ? params.get('skin') : base.skin,
  });

  return {
    ...merged,
    isIncomingChallenge: Boolean(hasExplicit || tokenParam),
  };
}

/**
 * Build deterministic shareable Beat-My-Run hub URL.
 */
export function buildChallengeUrl(challengeInput, baseUrl = DEFAULT_HUB_URL) {
  const c = normalizeChallenge(challengeInput);
  const url = new URL(baseUrl);
  url.search = '';
  url.searchParams.set('challenger', c.challenger);
  url.searchParams.set('course', c.course);
  url.searchParams.set('time', c.timeFormatted);
  url.searchParams.set('seed', c.seed);
  url.searchParams.set('skin', c.skin);
  return url.toString();
}

/**
 * Build 1-tap "Accept Challenge -> Play Waddle Wars" destination URL.
 */
export function buildPlayUrl(challengeInput, playBaseUrl = PLAY_BASE_URL) {
  const c = normalizeChallenge(challengeInput);
  const token = encodeChallengeToken(c);
  const url = new URL(playBaseUrl);
  url.search = '';
  url.searchParams.set('challenge', token);
  url.searchParams.set('challenger', c.challenger);
  url.searchParams.set('course', c.course);
  url.searchParams.set('time', c.timeFormatted);
  url.searchParams.set('seed', c.seed);
  url.searchParams.set('skin', c.skin);
  return url.toString();
}

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

function base64UrlEncode(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  const base64 =
    typeof btoa === 'function'
      ? btoa(binary)
      : Buffer.from(bytes).toString('base64');
  return base64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function base64UrlDecode(token) {
  const padded = token.replace(/-/g, '+').replace(/_/g, '/');
  const padLen = (4 - (padded.length % 4)) % 4;
  const full = padded + '='.repeat(padLen);
  if (typeof atob === 'function') {
    const binary = atob(full);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) {
      bytes[i] = binary.charCodeAt(i);
    }
    return new TextDecoder().decode(bytes);
  }
  return Buffer.from(full, 'base64').toString('utf8');
}

/**
 * Draw crisp 1200x630 Alpine 3D-inspired Score-Card PNG onto an HTML5 canvas.
 */
export function renderScoreCardCanvas(canvas, challengeInput) {
  if (!canvas || typeof canvas.getContext !== 'function') return false;
  const ctx = canvas.getContext('2d');
  if (!ctx) return false;

  const W = 1200;
  const H = 630;
  canvas.width = W;
  canvas.height = H;

  const c = normalizeChallenge(challengeInput);
  const course = getCourseMeta(c.course);
  const skin = getSkinMeta(c.skin);
  const summary = formatScoreSummary(c);

  // Alpine sky gradient
  const sky = ctx.createLinearGradient(0, 0, W, H);
  sky.addColorStop(0, course.skyTop);
  sky.addColorStop(0.55, course.skyBottom);
  sky.addColorStop(1, '#06131f');
  ctx.fillStyle = sky;
  ctx.fillRect(0, 0, W, H);

  // Aurora ribbon glow
  const aurora = ctx.createRadialGradient(880, 120, 40, 880, 120, 460);
  aurora.addColorStop(0, `${course.accent}55`);
  aurora.addColorStop(0.5, `${course.accent}18`);
  aurora.addColorStop(1, 'rgba(7, 23, 37, 0)');
  ctx.fillStyle = aurora;
  ctx.fillRect(0, 0, W, H);

  // Distant mountain silhouette
  ctx.fillStyle = 'rgba(8, 25, 42, 0.72)';
  ctx.beginPath();
  ctx.moveTo(0, 460);
  ctx.lineTo(170, 310);
  ctx.lineTo(340, 415);
  ctx.lineTo(540, 265);
  ctx.lineTo(740, 395);
  ctx.lineTo(950, 240);
  ctx.lineTo(1200, 375);
  ctx.lineTo(1200, H);
  ctx.lineTo(0, H);
  ctx.closePath();
  ctx.fill();

  // Foreground snow ridge
  ctx.fillStyle = 'rgba(13, 41, 64, 0.92)';
  ctx.beginPath();
  ctx.moveTo(0, 515);
  ctx.lineTo(290, 435);
  ctx.lineTo(610, 490);
  ctx.lineTo(910, 410);
  ctx.lineTo(1200, 480);
  ctx.lineTo(1200, H);
  ctx.lineTo(0, H);
  ctx.closePath();
  ctx.fill();

  // Subtle snow flakes deterministic from seed
  let rng = Number(c.seed.replace(/\D/g, '').slice(0, 8) || 20270102);
  ctx.fillStyle = 'rgba(220, 245, 255, 0.35)';
  for (let i = 0; i < 42; i += 1) {
    rng = (rng * 1664525 + 1013904223) >>> 0;
    const x = rng % W;
    rng = (rng * 1664525 + 1013904223) >>> 0;
    const y = rng % 420;
    const r = 1.5 + (rng % 3);
    ctx.beginPath();
    ctx.arc(x, y, r, 0, Math.PI * 2);
    ctx.fill();
  }

  // Main frosted glass frame
  roundRect(ctx, 48, 44, W - 96, H - 88, 30);
  ctx.fillStyle = 'rgba(7, 23, 37, 0.72)';
  ctx.fill();
  ctx.lineWidth = 2;
  ctx.strokeStyle = 'rgba(168, 234, 255, 0.28)';
  ctx.stroke();

  // Left column text stays strictly inside x=88..808 so it never collides
  // with the penguin halo starting at x=841 (cx=975, outer radius=134).
  const LEFT_MAX_WIDTH = 720;

  // Top kicker badge sized dynamically to measured text width
  const kickerText = 'WADDLE WARS  |  BEAT MY FIRST RUN';
  ctx.font = '800 18px Inter, -apple-system, BlinkMacSystemFont, sans-serif';
  const measuredKicker =
    typeof ctx.measureText === 'function' ? ctx.measureText(kickerText).width : 372;
  const kickerPillWidth = Math.min(LEFT_MAX_WIDTH, Math.max(410, Math.ceil(measuredKicker) + 48));
  roundRect(ctx, 88, 84, kickerPillWidth, 42, 21);
  ctx.fillStyle = 'rgba(143, 224, 255, 0.14)';
  ctx.fill();
  ctx.strokeStyle = `${course.accent}88`;
  ctx.lineWidth = 1.5;
  ctx.stroke();

  ctx.fillStyle = course.accent;
  ctx.fillText(kickerText, 112, 111, kickerPillWidth - 48);

  // Challenger callout
  ctx.fillStyle = '#c9e2f2';
  ctx.font = '700 26px Inter, -apple-system, BlinkMacSystemFont, sans-serif';
  ctx.fillText(`CHALLENGER: ${c.challenger.toUpperCase()}`, 88, 178, LEFT_MAX_WIDTH);

  // Giant finish time
  ctx.fillStyle = '#ffffff';
  ctx.font = '900 116px Inter, -apple-system, BlinkMacSystemFont, sans-serif';
  ctx.fillText(c.timeFormatted, 84, 294, LEFT_MAX_WIDTH);

  // Subtitle / pace line
  ctx.fillStyle = course.accent;
  ctx.font = '800 26px Inter, -apple-system, BlinkMacSystemFont, sans-serif';
  ctx.fillText(`${summary.courseLabel}  |  ${summary.paceLabel}`, 88, 346, LEFT_MAX_WIDTH);

  // Stat pills row
  const stats = [
    { k: 'BIOME', v: course.biome },
    { k: 'COURSE SEED', v: `#${c.seed}` },
    { k: 'PENGUIN SKIN', v: skin.label },
  ];
  let statX = 88;
  for (const stat of stats) {
    roundRect(ctx, statX, 386, 232, 92, 18);
    ctx.fillStyle = 'rgba(12, 36, 56, 0.88)';
    ctx.fill();
    ctx.strokeStyle = 'rgba(168, 234, 255, 0.2)';
    ctx.lineWidth = 1.5;
    ctx.stroke();

    ctx.fillStyle = '#8fe0ff';
    ctx.font = '800 14px Inter, -apple-system, BlinkMacSystemFont, sans-serif';
    ctx.fillText(stat.k, statX + 18, 418, 196);

    ctx.fillStyle = '#f4f9ff';
    ctx.font = '800 21px Inter, -apple-system, BlinkMacSystemFont, sans-serif';
    ctx.fillText(stat.v, statX + 18, 454, 196);

    statX += 248;
  }

  // Right-side stylized Alpine penguin emblem
  drawPenguinEmblem(ctx, 975, 292, 118, skin, course.accent);

  // Footer CTA strip
  ctx.fillStyle = '#9fc0d6';
  ctx.font = '700 21px Inter, -apple-system, BlinkMacSystemFont, sans-serif';
  ctx.fillText(
    'Accept this run in your browser or mobile app -> play.waddlewars.io',
    88,
    540,
    W - 176
  );

  return true;
}

function drawPenguinEmblem(ctx, cx, cy, radius, skin, accent) {
  // Outer icy halo
  ctx.save();
  ctx.beginPath();
  ctx.arc(cx, cy, radius + 16, 0, Math.PI * 2);
  ctx.fillStyle = 'rgba(143, 224, 255, 0.1)';
  ctx.fill();
  ctx.lineWidth = 3;
  ctx.strokeStyle = `${accent}99`;
  ctx.stroke();

  // Inner badge disc
  ctx.beginPath();
  ctx.arc(cx, cy, radius, 0, Math.PI * 2);
  ctx.fillStyle = '#0a2236';
  ctx.fill();

  // Penguin body
  ctx.beginPath();
  ctx.ellipse(cx, cy + 16, radius * 0.52, radius * 0.64, 0, 0, Math.PI * 2);
  ctx.fillStyle = skin.primary;
  ctx.fill();

  // Penguin belly
  ctx.beginPath();
  ctx.ellipse(cx, cy + 26, radius * 0.34, radius * 0.46, 0, 0, Math.PI * 2);
  ctx.fillStyle = skin.belly;
  ctx.fill();

  // Head
  ctx.beginPath();
  ctx.arc(cx, cy - 34, radius * 0.36, 0, Math.PI * 2);
  ctx.fillStyle = skin.primary;
  ctx.fill();

  // Eyes
  ctx.fillStyle = '#ffffff';
  ctx.beginPath();
  ctx.arc(cx - 14, cy - 40, 8, 0, Math.PI * 2);
  ctx.arc(cx + 14, cy - 40, 8, 0, Math.PI * 2);
  ctx.fill();

  ctx.fillStyle = '#06131f';
  ctx.beginPath();
  ctx.arc(cx - 12, cy - 40, 4, 0, Math.PI * 2);
  ctx.arc(cx + 16, cy - 40, 4, 0, Math.PI * 2);
  ctx.fill();

  // Beak
  ctx.fillStyle = skin.beak;
  ctx.beginPath();
  ctx.moveTo(cx - 11, cy - 26);
  ctx.lineTo(cx + 11, cy - 26);
  ctx.lineTo(cx, cy - 11);
  ctx.closePath();
  ctx.fill();

  // Scarf accent
  ctx.fillStyle = accent;
  roundRect(ctx, cx - 38, cy - 6, 76, 14, 7);
  ctx.fill();
  ctx.restore();
}

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.quadraticCurveTo(x + w, y, x + w, y + r);
  ctx.lineTo(x + w, y + h - r);
  ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h);
  ctx.lineTo(x + r, y + h);
  ctx.quadraticCurveTo(x, y + h, x, y + h - r);
  ctx.lineTo(x, y + r);
  ctx.quadraticCurveTo(x, y, x + r, y);
  ctx.closePath();
}

/**
 * Mount interactive Challenge Hub DOM behaviors when running in a browser.
 */
export function initChallengeHub(doc = typeof document !== 'undefined' ? document : null) {
  if (!doc) return null;

  const search = typeof window !== 'undefined' ? window.location.search : '';
  const initial = parseChallengeFromSearch(search);

  let state = {
    challenger: initial.challenger,
    course: initial.course,
    timeMs: initial.timeMs,
    seed: initial.seed,
    skin: initial.skin,
  };

  let muted = false;
  let paused = false;

  const portal = createPortalAdapter({
    onAudioMuteChange: (nextMuted) => {
      muted = nextMuted;
      updatePortalBadge();
    },
    onPauseChange: (nextPaused) => {
      paused = nextPaused;
      updatePortalBadge();
    },
  });

  // Restore saved player name if visiting without incoming params
  if (!initial.isIncomingChallenge) {
    const savedName = portal.storage.getItem('last_challenger');
    if (savedName) {
      state.challenger = sanitizeText(savedName, 24, state.challenger);
    }
  }

  const els = {
    form: doc.getElementById('challenge-form'),
    modeKicker: doc.getElementById('challenge-kicker'),
    headline: doc.getElementById('challenge-headline'),
    subcopy: doc.getElementById('challenge-subcopy'),
    heroTime: doc.getElementById('hero-time'),
    heroCourse: doc.getElementById('hero-course'),
    heroSeed: doc.getElementById('hero-seed'),
    heroSkin: doc.getElementById('hero-skin'),
    heroPace: doc.getElementById('hero-pace'),
    acceptCta: doc.getElementById('accept-cta'),
    copyBtnHero: doc.getElementById('copy-link-hero'),
    downloadBtnHero: doc.getElementById('download-png-hero'),
    copyBtnBuilder: doc.getElementById('copy-link-builder'),
    downloadBtnBuilder: doc.getElementById('download-png-builder'),
    shareUrlInput: doc.getElementById('share-url-output'),
    statusToast: doc.getElementById('action-status'),
    canvas: doc.getElementById('score-card-canvas'),
    inputChallenger: doc.getElementById('input-challenger'),
    inputCourse: doc.getElementById('input-course'),
    inputTime: doc.getElementById('input-time'),
    inputSeed: doc.getElementById('input-seed'),
    inputSkin: doc.getElementById('input-skin'),
    skinPicker: doc.getElementById('skin-picker'),
    rollSeedBtn: doc.getElementById('roll-seed-btn'),
    portalBadge: doc.getElementById('portal-status-pill'),
    storageBadge: doc.getElementById('storage-status-pill'),
    testBreakBtn: doc.getElementById('test-portal-break-btn'),
  };

  function updatePortalBadge() {
    if (els.portalBadge) {
      const label = portal.provider.toUpperCase();
      const flags = [];
      if (muted) flags.push('Audio Muted');
      if (paused) flags.push('Paused');
      els.portalBadge.textContent = flags.length
        ? `Portal: ${label} (${flags.join(', ')})`
        : `Portal: ${label}`;
    }
    if (els.storageBadge) {
      els.storageBadge.textContent =
        portal.storage.mode === 'localStorage'
          ? 'Storage: Browser Local'
          : 'Storage: Safe Iframe Memory';
    }
  }

  function showStatus(message) {
    if (!els.statusToast) return;
    els.statusToast.textContent = message;
    els.statusToast.dataset.visible = 'true';
  }

  function currentHubBaseUrl() {
    if (typeof window !== 'undefined' && window.location && /^https?:/.test(window.location.protocol)) {
      return `${window.location.origin}${window.location.pathname}`;
    }
    return DEFAULT_HUB_URL;
  }

  function syncUi({ updateInputs = false } = {}) {
    const normalized = normalizeChallenge(state);
    const summary = formatScoreSummary(normalized);
    const shareUrl = buildChallengeUrl(normalized, currentHubBaseUrl());
    const playUrl = buildPlayUrl(normalized, PLAY_BASE_URL);

    if (els.modeKicker) {
      els.modeKicker.textContent = initial.isIncomingChallenge
        ? 'Incoming Beat-My-Run Challenge'
        : 'Beat My First Run Challenge Hub';
    }
    if (els.headline) {
      els.headline.textContent = `Can you beat ${normalized.challenger}'s ${normalized.timeFormatted}?`;
    }
    if (els.subcopy) {
      els.subcopy.textContent = `Drop into ${summary.courseLabel} on deterministic seed #${normalized.seed}. Same glacier layout, same hazards, instant rematch.`;
    }
    if (els.heroTime) els.heroTime.textContent = normalized.timeFormatted;
    if (els.heroCourse) els.heroCourse.textContent = summary.courseLabel;
    if (els.heroSeed) els.heroSeed.textContent = `#${normalized.seed}`;
    if (els.heroSkin) els.heroSkin.textContent = summary.skinLabel;
    if (els.heroPace) els.heroPace.textContent = summary.paceLabel;
    if (els.acceptCta) els.acceptCta.setAttribute('href', playUrl);
    if (els.shareUrlInput) els.shareUrlInput.value = shareUrl;

    if (updateInputs) {
      if (els.inputChallenger) els.inputChallenger.value = normalized.challenger;
      if (els.inputCourse) els.inputCourse.value = normalized.course;
      if (els.inputTime) els.inputTime.value = normalized.timeFormatted;
      if (els.inputSeed) els.inputSeed.value = normalized.seed;
      if (els.inputSkin) els.inputSkin.value = normalized.skin;
    }

    if (els.skinPicker) {
      for (const btn of els.skinPicker.querySelectorAll('[data-skin-id]')) {
        const active = btn.getAttribute('data-skin-id') === normalized.skin;
        btn.setAttribute('aria-pressed', active ? 'true' : 'false');
        btn.classList.toggle('is-active', active);
      }
    }

    if (els.canvas) {
      renderScoreCardCanvas(els.canvas, normalized);
    }
  }

  async function copyShareUrl() {
    const normalized = normalizeChallenge(state);
    const shareUrl = buildChallengeUrl(normalized, currentHubBaseUrl());
    try {
      if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
        await navigator.clipboard.writeText(shareUrl);
      } else if (els.shareUrlInput) {
        els.shareUrlInput.select();
        doc.execCommand('copy');
      }
      portal.happyTime();
      showStatus('Challenge link copied. Send it to a friend to beat your run.');
    } catch {
      showStatus('Select the link box to copy your challenge URL.');
    }
  }

  function downloadScoreCardPng() {
    if (!els.canvas) return;
    const normalized = normalizeChallenge(state);
    renderScoreCardCanvas(els.canvas, normalized);
    const slug = normalized.challenger.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'penguin';
    const link = doc.createElement('a');
    link.download = `waddle-wars-challenge-${slug}-${normalized.seed}.png`;
    link.href = els.canvas.toDataURL('image/png');
    doc.body.appendChild(link);
    link.click();
    link.remove();
    portal.happyTime();
    showStatus('Downloaded 1200x630 score-card PNG.');
  }

  // Populate course dropdown and skin swatches
  if (els.inputCourse && els.inputCourse.options.length === 0) {
    for (const course of COURSES) {
      const opt = doc.createElement('option');
      opt.value = course.id;
      opt.textContent = `${course.name} (${course.biome})`;
      els.inputCourse.appendChild(opt);
    }
  }

  if (els.skinPicker && els.skinPicker.children.length === 0) {
    for (const skin of SKINS) {
      const btn = doc.createElement('button');
      btn.type = 'button';
      btn.className = 'skin-chip';
      btn.setAttribute('data-skin-id', skin.id);
      btn.setAttribute('aria-pressed', 'false');

      const dot = doc.createElement('span');
      dot.className = 'skin-swatch';
      dot.style.background = `linear-gradient(135deg, ${skin.primary} 55%, ${skin.beak} 100%)`;

      const label = doc.createElement('span');
      label.textContent = skin.label;

      btn.appendChild(dot);
      btn.appendChild(label);
      btn.addEventListener('click', () => {
        state.skin = skin.id;
        if (els.inputSkin) els.inputSkin.value = skin.id;
        syncUi();
      });
      els.skinPicker.appendChild(btn);
    }
  }

  if (els.form) {
    els.form.addEventListener('submit', (e) => e.preventDefault());
  }

  if (els.inputChallenger) {
    els.inputChallenger.addEventListener('input', (e) => {
      state.challenger = sanitizeText(e.target.value, 24, DEFAULT_CHALLENGE.challenger);
      portal.storage.setItem('last_challenger', state.challenger);
      syncUi();
    });
  }

  if (els.inputCourse) {
    els.inputCourse.addEventListener('change', (e) => {
      state.course = getCourseMeta(e.target.value).id;
      syncUi();
    });
  }

  if (els.inputTime) {
    els.inputTime.addEventListener('input', (e) => {
      state.timeMs = parseTimeToMs(e.target.value, state.timeMs);
      syncUi();
    });
  }

  if (els.inputSeed) {
    els.inputSeed.addEventListener('input', (e) => {
      state.seed = sanitizeSeed(e.target.value, DEFAULT_CHALLENGE.seed);
      syncUi();
    });
  }

  for (const presetBtn of doc.querySelectorAll('[data-time-preset]')) {
    presetBtn.addEventListener('click', () => {
      const preset = presetBtn.getAttribute('data-time-preset');
      state.timeMs = parseTimeToMs(preset, state.timeMs);
      if (els.inputTime) els.inputTime.value = formatTimeMs(state.timeMs);
      syncUi();
    });
  }

  if (els.rollSeedBtn) {
    els.rollSeedBtn.addEventListener('click', () => {
      state.seed = computeDailySeed(new Date());
      if (els.inputSeed) els.inputSeed.value = state.seed;
      syncUi();
      showStatus(`Loaded today's deterministic seed #${state.seed}.`);
    });
  }

  if (els.acceptCta) {
    els.acceptCta.addEventListener('click', () => {
      portal.gameplayStart();
    });
  }

  if (els.copyBtnHero) els.copyBtnHero.addEventListener('click', copyShareUrl);
  if (els.copyBtnBuilder) els.copyBtnBuilder.addEventListener('click', copyShareUrl);
  if (els.downloadBtnHero) els.downloadBtnHero.addEventListener('click', downloadScoreCardPng);
  if (els.downloadBtnBuilder) els.downloadBtnBuilder.addEventListener('click', downloadScoreCardPng);

  if (els.testBreakBtn) {
    els.testBreakBtn.addEventListener('click', async () => {
      const res = await portal.commercialBreak({ type: 'midgame' });
      showStatus(
        res.shown
          ? `Portal break completed on ${res.provider}. Audio and controls restored.`
          : `Portal break simulated (${res.provider}). Audio mute and pause hooks verified.`
      );
    });
  }

  portal.init().then(updatePortalBadge);
  updatePortalBadge();
  syncUi({ updateInputs: true });

  return { portal, getState: () => normalizeChallenge(state) };
}

if (typeof document !== 'undefined') {
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', () => initChallengeHub(document));
  } else {
    initChallengeHub(document);
  }
}

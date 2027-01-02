import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
  DEFAULT_CHALLENGE,
  sanitizeText,
  sanitizeSeed,
  parseTimeToMs,
  formatTimeMs,
  formatScoreSummary,
  encodeChallengeToken,
  decodeChallengeToken,
  parseChallengeFromSearch,
  buildChallengeUrl,
  buildPlayUrl,
  computeDailySeed,
  renderScoreCardCanvas,
} from './challenge.js';

import {
  createPortalAdapter,
  createSafeStorage,
  detectPortalProvider,
} from './portal-sdk-adapter.js';

import {
  REQUIRED_LOCALES,
  validateMetadataBundle,
} from '../docs/aso-10-locales-2027-01-02/validate_metadata.mjs';

test('challenge URL encode/decode round-trip is deterministic', () => {
  const input = {
    challenger: 'GlacierMike',
    course: 'ramp-trail',
    timeMs: 39450,
    seed: '99887766',
    skin: 'body_midnight',
  };

  const urlStr = buildChallengeUrl(input, 'https://waddlewars.io/waddle-challenge/index.html');
  const url = new URL(urlStr);
  const parsed = parseChallengeFromSearch(url.search);

  assert.equal(parsed.isIncomingChallenge, true);
  assert.equal(parsed.challenger, 'GlacierMike');
  assert.equal(parsed.course, 'ramp-trail');
  assert.equal(parsed.timeMs, 39450);
  assert.equal(parsed.timeFormatted, '00:39.45');
  assert.equal(parsed.seed, '99887766');
  assert.equal(parsed.skin, 'body_midnight');

  const token = encodeChallengeToken(input);
  const fromToken = decodeChallengeToken(token);
  assert.deepEqual(fromToken, {
    challenger: 'GlacierMike',
    course: 'ramp-trail',
    timeMs: 39450,
    timeFormatted: '00:39.45',
    seed: '99887766',
    skin: 'body_midnight',
  });

  const playUrl = new URL(buildPlayUrl(input));
  assert.equal(playUrl.origin, 'https://play.waddlewars.io');
  assert.equal(playUrl.searchParams.get('challenge'), token);
  assert.equal(playUrl.searchParams.get('course'), 'ramp-trail');
  assert.equal(playUrl.searchParams.get('seed'), '99887766');
});

test('XSS payloads and invalid parameters are sanitized safely', () => {
  const maliciousSearch =
    '?challenger=%3Cscript%3Ealert(1)%3C%2Fscript%3E%3Cimg%20onerror%3Dalert(2)%3Ejavascript%3Aevil&course=../../etc&time=-999&seed=abc%3C%3E!%40%23&skin=bad_skin';
  const parsed = parseChallengeFromSearch(maliciousSearch);

  assert.equal(parsed.isIncomingChallenge, true);
  assert.ok(!parsed.challenger.includes('<'));
  assert.ok(!parsed.challenger.includes('>'));
  assert.ok(!parsed.challenger.toLowerCase().includes('script'));
  assert.ok(!parsed.challenger.toLowerCase().includes('javascript:'));
  assert.ok(parsed.challenger.length <= 24);
  assert.equal(parsed.course, 'ridge-trail');
  assert.equal(parsed.skin, 'body_classic');
  assert.equal(parsed.seed, 'abc');
  assert.equal(parsed.timeMs, DEFAULT_CHALLENGE.timeMs);

  assert.equal(sanitizeText('<b>"onclick=x"</b>', 24, 'Fallback'), 'x');
  assert.equal(sanitizeText('   <script></script>   ', 24, 'Fallback'), 'Fallback');
  // Nested URI schemes and nested tags must be stripped iteratively.
  assert.equal(sanitizeText('javajavascript:script:alert(1)', 24, 'Fallback'), 'alert(1)');
  assert.equal(sanitizeText('<scr<script>ipt>Runner', 24, 'Fallback'), 'Runner');
  assert.equal(sanitizeText('dadata:ta:Penguin', 24, 'Fallback'), 'Penguin');
  assert.equal(sanitizeSeed('!!!', '20270102'), '20270102');
  assert.equal(decodeChallengeToken('not-valid-base64!!!'), null);
});

test('score-card canvas constrains all text within kicker pill and clear of penguin halo', () => {
  const fillTextCalls = [];
  const ctx = {
    fillStyle: '',
    strokeStyle: '',
    lineWidth: 1,
    font: '',
    createLinearGradient: () => ({ addColorStop() {} }),
    createRadialGradient: () => ({ addColorStop() {} }),
    fillRect() {},
    beginPath() {},
    moveTo() {},
    lineTo() {},
    quadraticCurveTo() {},
    closePath() {},
    fill() {},
    stroke() {},
    arc() {},
    ellipse() {},
    save() {},
    restore() {},
    measureText(str) {
      return { width: String(str).length * 12 };
    },
    fillText(text, x, y, maxWidth) {
      fillTextCalls.push({ text, x, y, maxWidth });
    },
  };
  const canvas = {
    width: 0,
    height: 0,
    getContext: (kind) => (kind === '2d' ? ctx : null),
  };

  const rendered = renderScoreCardCanvas(canvas, {
    challenger: 'WWWWWWWWWWWWWWWWWWWWWWWW',
    course: 'switchback-trail',
    timeMs: 48000,
    seed: '20270102',
    skin: 'body_rockhopper',
  });
  assert.equal(rendered, true);
  assert.equal(canvas.width, 1200);
  assert.equal(canvas.height, 630);
  assert.ok(fillTextCalls.length >= 9);

  for (const call of fillTextCalls) {
    assert.equal(typeof call.maxWidth, 'number', `missing maxWidth for "${call.text}"`);
    assert.ok(call.maxWidth > 0);
    // All left-column elements above footer must stay clear of penguin halo at x=841
    if (call.y < 500) {
      assert.ok(
        call.x + call.maxWidth <= 830,
        `text "${call.text}" at x=${call.x} with maxWidth=${call.maxWidth} collides with halo at 841`
      );
    }
  }

  // CSP hygiene: index.html must not contain inline onsubmit handlers
  const here = path.dirname(fileURLToPath(import.meta.url));
  const html = fs.readFileSync(path.join(here, 'index.html'), 'utf8');
  assert.ok(!/\bonsubmit\s*=/i.test(html), 'web-challenge/index.html must not use inline onsubmit');
});

test('score and time formatting clamps and formats consistently', () => {
  assert.equal(parseTimeToMs('00:42.80'), 42800);
  assert.equal(parseTimeToMs('1:05.5'), 65500);
  assert.equal(parseTimeToMs('44.82'), 44820);
  assert.equal(parseTimeToMs('44820'), 44820);
  assert.equal(parseTimeToMs('0.1'), 1000);
  assert.equal(parseTimeToMs('99:59.99'), 3599990);

  assert.equal(formatTimeMs(42800), '00:42.80');
  assert.equal(formatTimeMs(65500), '01:05.50');

  const summary = formatScoreSummary({
    challenger: 'SnowScout',
    course: 'switchback-trail',
    timeMs: 48000,
    seed: '777',
    skin: 'body_gentoo',
  });
  assert.equal(summary.headline, "Beat SnowScout's 00:48.00");
  assert.equal(summary.courseLabel, 'Switchback Trail (1,200 m)');
  assert.equal(summary.paceLabel, '25.0 m/s avg pace');
  assert.equal(summary.skinLabel, 'Gentoo Glide');

  assert.match(computeDailySeed('2027-01-02T12:00:00Z'), /^\d+$/);
});

test('portal SDK adapter supports CrazyGames SDK v3 with audio mute/pause hooks', async () => {
  const calls = [];
  const muteEvents = [];
  const pauseEvents = [];

  const env = {
    CrazyGames: {
      SDK: {
        init: async () => calls.push('cg:init'),
        game: {
          gameplayStart: () => calls.push('cg:start'),
          gameplayStop: () => calls.push('cg:stop'),
          happytime: () => calls.push('cg:happy'),
        },
        ad: {
          requestAd: (type, cbs) => {
            calls.push(`cg:ad:${type}`);
            cbs.adStarted?.();
            cbs.adFinished?.();
          },
        },
      },
    },
  };

  assert.equal(detectPortalProvider(env), 'crazygames');
  const adapter = createPortalAdapter({
    env,
    onAudioMuteChange: (m) => muteEvents.push(m),
    onPauseChange: (p) => pauseEvents.push(p),
  });

  const initRes = await adapter.init();
  assert.equal(initRes.provider, 'crazygames');
  assert.equal(initRes.initialized, true);

  assert.equal(adapter.gameplayStart(), true);
  assert.equal(adapter.happyTime(), true);

  const adRes = await adapter.commercialBreak({ type: 'midgame' });
  assert.equal(adRes.shown, true);
  assert.equal(adRes.provider, 'crazygames');
  assert.deepEqual(muteEvents, [true, false]);
  assert.deepEqual(pauseEvents, [true, false]);
  assert.deepEqual(calls, ['cg:init', 'cg:start', 'cg:happy', 'cg:stop', 'cg:ad:midgame']);
});

test('portal SDK adapter supports Poki SDK and restores audio on ad failure', async () => {
  const calls = [];
  const muteEvents = [];
  const pauseEvents = [];

  const env = {
    PokiSDK: {
      init: async () => calls.push('poki:init'),
      gameplayStart: () => calls.push('poki:start'),
      gameplayStop: () => calls.push('poki:stop'),
      commercialBreak: async (onStart) => {
        calls.push('poki:break');
        onStart?.();
        throw new Error('adblock');
      },
    },
  };

  assert.equal(detectPortalProvider(env), 'poki');
  const adapter = createPortalAdapter({
    env,
    onAudioMuteChange: (m) => muteEvents.push(m),
    onPauseChange: (p) => pauseEvents.push(p),
  });

  await adapter.init();
  adapter.gameplayStart();
  const res = await adapter.commercialBreak();

  assert.equal(res.shown, false);
  assert.equal(res.error, 'adblock');
  assert.deepEqual(muteEvents, [true, false]);
  assert.deepEqual(pauseEvents, [true, false]);
  assert.deepEqual(calls, ['poki:init', 'poki:start', 'poki:stop', 'poki:break']);
});

test('portal SDK adapter supports GamePix runtime', async () => {
  const calls = [];
  const muteEvents = [];
  const pauseEvents = [];

  const env = {
    GamePix: {
      gameplayStart: () => calls.push('gpx:start'),
      gameplayStop: () => calls.push('gpx:stop'),
      happyMoment: () => calls.push('gpx:happy'),
      interstitialAd: async () => {
        calls.push('gpx:ad');
        return { success: true };
      },
    },
  };

  assert.equal(detectPortalProvider(env), 'gamepix');
  const adapter = createPortalAdapter({
    env,
    onAudioMuteChange: (m) => muteEvents.push(m),
    onPauseChange: (p) => pauseEvents.push(p),
  });

  await adapter.init();
  adapter.gameplayStart();
  assert.equal(adapter.happyTime(), true);
  const res = await adapter.commercialBreak();
  assert.equal(res.shown, true);
  assert.equal(res.provider, 'gamepix');
  assert.deepEqual(muteEvents, [true, false]);
  assert.deepEqual(pauseEvents, [true, false]);
  assert.deepEqual(calls, ['gpx:start', 'gpx:happy', 'gpx:stop', 'gpx:ad']);
});

test('portal SDK adapter supports standalone fallback and cookie-blocked iframe storage', async () => {
  const muteEvents = [];
  const pauseEvents = [];

  const blockedStorage = {
    getItem() {
      throw new DOMException('Blocked by third-party cookie policy', 'SecurityError');
    },
    setItem() {
      throw new DOMException('Blocked by third-party cookie policy', 'SecurityError');
    },
    removeItem() {
      throw new DOMException('Blocked by third-party cookie policy', 'SecurityError');
    },
  };

  const safe = createSafeStorage({ storage: blockedStorage });
  assert.equal(safe.mode, 'memory');
  safe.setItem('pb', '00:41.10');
  assert.equal(safe.getItem('pb'), '00:41.10');
  safe.removeItem('pb');
  assert.equal(safe.getItem('pb'), null);

  const adapter = createPortalAdapter({
    env: {},
    storage: blockedStorage,
    onAudioMuteChange: (m) => muteEvents.push(m),
    onPauseChange: (p) => pauseEvents.push(p),
  });

  assert.equal(adapter.provider, 'standalone');
  const initRes = await adapter.init();
  assert.equal(initRes.storageMode, 'memory');
  adapter.gameplayStart();
  const res = await adapter.commercialBreak();
  assert.equal(res.shown, false);
  assert.equal(res.reason, 'standalone');
  assert.deepEqual(muteEvents, [true, false]);
  assert.deepEqual(pauseEvents, [true, false]);
});

test('10-language App Store metadata strictly satisfies Apple Connect limits', () => {
  const here = path.dirname(fileURLToPath(import.meta.url));
  const metaPath = path.join(here, '../docs/aso-10-locales-2027-01-02/metadata-10-locales.json');
  const bundle = JSON.parse(fs.readFileSync(metaPath, 'utf8'));

  assert.equal(Object.keys(bundle.locales).length, REQUIRED_LOCALES.length);
  const errors = validateMetadataBundle(bundle);
  assert.deepEqual(errors, []);
});

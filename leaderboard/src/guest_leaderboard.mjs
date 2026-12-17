// Guest credentials grant leaderboard access only. They are not Clerk subjects,
// account credentials, cloud-save identities, or transferable account claims.
import { CommerceError, sha256 } from './commerce_providers.mjs';

const hex = (bytes) => Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
const randomHex = (length) => hex(crypto.getRandomValues(new Uint8Array(length)));
const TOKEN = /^wwg_[0-9a-f]{64}$/;

// 64 curated wholesome arctic/penguin adjectives (<= 8 chars each) and 64 nouns
// (<= 9 chars each) yield 4,096 clean PascalCase handles <= 17 chars (<= 19 with
// a 2-digit collision suffix), fitting cleanly inside 20-char leaderboard rows.
const PENGUIN_ADJECTIVES = [
  'Chilly', 'Slippery', 'Frosty', 'Wobbly', 'Fluffy', 'Breezy', 'Sneaky', 'Jolly',
  'Zippy', 'Peppy', 'Plump', 'Crispy', 'Salty', 'Snowy', 'Glacial', 'Bouncy',
  'Cozy', 'Dapper', 'Goofy', 'Spicy', 'Chunky', 'Nifty', 'Zesty', 'Mighty',
  'Swift', 'Bubbly', 'Turbo', 'Lucky', 'Sir', 'Captain', 'Royal', 'Tiny',
  'Mega', 'Chill', 'Slick', 'Perky', 'Sparky', 'Toasty', 'Swanky', 'Puffy',
  'Arctic', 'Polar', 'Fuzzy', 'Snappy', 'Snuggly', 'Dizzy', 'Fizzy', 'Cheery',
  'Bumpy', 'Squishy', 'Crumbly', 'Swirly', 'Twirly', 'Sparkly', 'Nimble', 'Brisk',
  'Plucky', 'Feisty', 'Spiffy', 'Groovy', 'Sunny', 'Cosmic', 'Hyper', 'Super',
];

const PENGUIN_NOUNS = [
  'Waddles', 'Nugget', 'Tux', 'Beak', 'Flipper', 'Pebble', 'Sardine', 'Krill',
  'Igloo', 'Belly', 'Slide', 'Noodle', 'Comet', 'Bandit', 'Scout', 'Wizard',
  'Muffin', 'Toast', 'Bean', 'Torpedo', 'Pudding', 'Waffle', 'Popsicle', 'Snowball',
  'Drift', 'Glider', 'Truffle', 'Biscuit', 'Pancake', 'Pickles', 'Sprinkles', 'Socks',
  'Mittens', 'Scarf', 'Goggles', 'Chomp', 'Squawk', 'Splash', 'Rocket', 'Puffin',
  'Blizzard', 'Flurry', 'Icicle', 'Slushy', 'Tuxedo', 'Sprout', 'Pretzel', 'Snowcone',
  'Toboggan', 'Iceberg', 'Snorkel', 'Dumpling', 'Cupcake', 'Anchovy', 'Narwhal', 'Sledder',
  'Snowshoe', 'Skater', 'Flapjack', 'Bloop', 'Boop', 'Honk', 'Zoomer', 'Dash',
];

function generatePenguinName(guestId, attempt = 0) {
  const rawHex = String(guestId || '').replace(/^guest_/, '').replace(/[^0-9a-fA-F]/g, '');
  const padded = rawHex.padEnd(16, '0');
  const a0 = parseInt(padded.slice(0, 8), 16) >>> 0;
  const b0 = parseInt(padded.slice(8, 16), 16) >>> 0;
  const adjCount = PENGUIN_ADJECTIVES.length;
  const nounCount = PENGUIN_NOUNS.length;
  const basePair = (a0 % adjCount) * nounCount + (b0 % nounCount);
  if (attempt < 32) {
    const pairIndex = (basePair + attempt * 97) % (adjCount * nounCount);
    const adj = PENGUIN_ADJECTIVES[Math.floor(pairIndex / nounCount)];
    const noun = PENGUIN_NOUNS[pairIndex % nounCount];
    return `${adj}${noun}`;
  }
  const suffix = 10 + ((attempt - 32) % 90);
  const adj = PENGUIN_ADJECTIVES[a0 % adjCount];
  const noun = PENGUIN_NOUNS[b0 % nounCount];
  return `${adj}${noun}${suffix}`;
}

async function isNameTaken(env, name) {
  const taken = await env.DB.prepare(
    'SELECT 1 FROM leaderboard_guests WHERE name = ?1 UNION ALL SELECT 1 FROM scores WHERE name = ?1 LIMIT 1',
  ).bind(name).first();
  return Boolean(taken);
}

async function pickUniquePenguinName(env, guestId) {
  for (let attempt = 0; attempt < 122; attempt += 1) {
    const candidate = generatePenguinName(guestId, attempt);
    if (!(await isNameTaken(env, candidate))) return candidate;
  }
  return generatePenguinName(guestId, 32 + (crypto.getRandomValues(new Uint8Array(1))[0] % 90));
}

async function limitGuestWrite(env, request, operation) {
  if (typeof env.GUEST_RATE_LIMITER?.limit !== 'function') {
    throw new CommerceError('guest_rate_limiter_unavailable', 503);
  }
  // Only Cloudflare's peer header is trusted; never fall back to a client-supplied
  // forwarding chain. Raw addresses are neither stored nor sent to the limiter.
  const ip = request.headers.get('CF-Connecting-IP')?.trim();
  if (!ip || ip.length > 64) throw new CommerceError('guest_ip_unavailable', 503);
  const bucket = await sha256(`waddle-wars:guest-rate:v1:${ip}`);
  let result;
  try {
    result = await env.GUEST_RATE_LIMITER.limit({ key: `guest:${operation}:${bucket}` });
  } catch {
    throw new CommerceError('guest_rate_limiter_unavailable', 503);
  }
  if (!result || typeof result.success !== 'boolean') {
    throw new CommerceError('guest_rate_limiter_unavailable', 503);
  }
  if (!result.success) throw new CommerceError('guest_rate_limited', 429);
}

export async function registerGuest(env, request) {
  await limitGuestWrite(env, request, 'register');
  const token = `wwg_${randomHex(32)}`;
  const guestId = `guest_${randomHex(16)}`;
  const name = await pickUniquePenguinName(env, guestId);
  const tokenHash = await sha256(token);
  await env.DB.prepare(
    'INSERT INTO leaderboard_guests (guest_id, token_sha256, name) VALUES (?1, ?2, ?3)',
  ).bind(guestId, tokenHash, name).run();
  // Do not inspect or adopt any caller-supplied name, account ID, or credential.
  return { guest_id: guestId, name, token };
}

export async function guestScoreIdentity(env, request, { write = false } = {}) {
  const auth = request.headers.get('Authorization') || '';
  if (!auth.startsWith('Bearer wwg_')) return null;
  if (write) await limitGuestWrite(env, request, 'score');
  const token = auth.slice(7);
  if (!TOKEN.test(token)) throw new CommerceError('guest_token_invalid', 401);
  const tokenHash = await sha256(token);
  const guest = await env.DB.prepare(
    'SELECT guest_id, name FROM leaderboard_guests WHERE token_sha256 = ?1',
  ).bind(tokenHash).first();
  if (!guest) throw new CommerceError('guest_token_invalid', 401);
  return { guest_id: guest.guest_id, sub: `guest:${guest.guest_id}`,
    name: guest.name, token_sha256: tokenHash };
}

export async function deleteGuest(env, request) {
  const guest = await guestScoreIdentity(env, request);
  if (!guest) throw new CommerceError('guest_token_invalid', 401);
  await limitGuestWrite(env, request, 'delete');
  // D1 batch is transactional. Guarded score inserts cannot resurrect a record
  // after this batch retires its guest credential, even with an in-flight POST.
  await env.DB.batch([
    env.DB.prepare('DELETE FROM scores WHERE user_id = ?1').bind(guest.sub),
    env.DB.prepare('DELETE FROM leaderboard_guests WHERE guest_id = ?1 AND token_sha256 = ?2')
      .bind(guest.guest_id, guest.token_sha256),
  ]);
  return { ok: true };
}

// Guest credentials grant leaderboard access only. They are not Clerk subjects,
// account credentials, cloud-save identities, or transferable account claims.
import { CommerceError, sha256 } from './commerce_providers.mjs';

const hex = (bytes) => Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
const randomHex = (length) => hex(crypto.getRandomValues(new Uint8Array(length)));
const TOKEN = /^wwg_[0-9a-f]{64}$/;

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
  const name = `Penguin-${guestId.slice(6, 18).toUpperCase()}`;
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

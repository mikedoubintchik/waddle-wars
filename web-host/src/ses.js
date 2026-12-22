const encoder = new TextEncoder();

export const ALLOWED_ORIGINS = new Set([
  'https://waddlewars.io',
  'https://play.waddlewars.io',
  'https://waddlewars.ninjaconsulting.ai',
]);

export async function sha256Hex(value) {
  const bytes = typeof value === 'string' ? encoder.encode(value) : value;
  return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes)),
    byte => byte.toString(16).padStart(2, '0')).join('');
}

async function hmac(keyBytes, value) {
  const key = await crypto.subtle.importKey('raw', keyBytes,
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', key, encoder.encode(value)));
}

async function awsHeaders({ accessKeyId, secretAccessKey, region, payload }) {
  const now = new Date();
  const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, '');
  const date = amzDate.slice(0, 8);
  const signedHeaders = 'content-type;host;x-amz-date';
  const canonicalRequest = [
    'POST', '/v2/email/outbound-emails', '',
    `content-type:application/json\nhost:email.${region}.amazonaws.com\nx-amz-date:${amzDate}\n`,
    signedHeaders, await sha256Hex(payload),
  ].join('\n');
  const scope = `${date}/${region}/ses/aws4_request`;
  const stringToSign = ['AWS4-HMAC-SHA256', amzDate, scope,
    await sha256Hex(canonicalRequest)].join('\n');
  const kDate = await hmac(encoder.encode(`AWS4${secretAccessKey}`), date);
  const kRegion = await hmac(kDate, region);
  const kService = await hmac(kRegion, 'ses');
  const signingKey = await hmac(kService, 'aws4_request');
  const signature = Array.from(await hmac(signingKey, stringToSign),
    byte => byte.toString(16).padStart(2, '0')).join('');
  return {
    Authorization: `AWS4-HMAC-SHA256 Credential=${accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
    'x-amz-date': amzDate,
  };
}

/** Send a transactional email via AWS SES v2 REST API using SigV4. */
export async function sendSesEmail(env, { to, subject, text, html, replyTo, fromName, headers: customHeaders }) {
  const region = env.AWS_REGION || 'us-east-1';
  const rawFrom = (env.SES_FROM_EMAIL || 'support@waddlewars.io').trim();
  const cleanName = typeof fromName === 'string'
    ? fromName.replace(/[\r\n"<>]+/g, ' ').trim()
    : '';
  const from = cleanName && !rawFrom.includes('<') ? `${cleanName} <${rawFrom}>` : rawFrom;
  const body = { Text: { Data: text, Charset: 'UTF-8' } };
  if (typeof html === 'string' && html.length > 0) {
    body.Html = { Data: html, Charset: 'UTF-8' };
  }
  const simple = {
    Subject: { Data: subject, Charset: 'UTF-8' },
    Body: body,
  };
  if (Array.isArray(customHeaders) && customHeaders.length > 0) {
    simple.Headers = customHeaders;
  }
  const payload = JSON.stringify({
    FromEmailAddress: from,
    Destination: { ToAddresses: [to] },
    ...(replyTo ? { ReplyToAddresses: [replyTo] } : {}),
    Content: { Simple: simple },
  });
  const endpoint = `https://email.${region}.amazonaws.com/v2/email/outbound-emails`;
  const headers = await awsHeaders({
    accessKeyId: env.AWS_ACCESS_KEY_ID,
    secretAccessKey: env.AWS_SECRET_ACCESS_KEY,
    region,
    payload,
  });
  const response = await fetch(endpoint, {
    method: 'POST',
    headers: { ...headers, 'content-type': 'application/json' },
    body: payload,
  });
  if (!response.ok) throw new Error(`SES ${response.status}`);
}

import { createClient } from 'npm:@supabase/supabase-js@2';
import { importPKCS8, SignJWT } from 'npm:jose@5';

// This endpoint is called only by trusted backend jobs. It deliberately sends
// generic content; the authenticated app loads the underlying records itself.
const notification = { title: 'CareerDesk', body: 'You have a new CareerDesk update.' };
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const reply = (status: number, body: unknown) => Response.json(body, { status });

type Device = { installation_id: string; token: string; platform: 'android' | 'ios' };
type Delivery = 'sent' | 'expired' | 'failed';

async function sameSecret(actual: string, expected: string) {
  const encoder = new TextEncoder();
  const [a, b] = await Promise.all([actual, expected].map(value => crypto.subtle.digest('SHA-256', encoder.encode(value))));
  const left = new Uint8Array(a), right = new Uint8Array(b);
  return left.reduce((difference, byte, index) => difference | (byte ^ right[index]), 0) === 0;
}

async function firebaseCredentials() {
  const raw = Deno.env.get('FCM_SERVICE_ACCOUNT_JSON');
  if (!raw) throw Error('FCM is not configured.');
  const account = JSON.parse(raw);
  if (!account.client_email || !account.private_key || !account.project_id) throw Error('FCM service account is incomplete.');
  const key = await importPKCS8(account.private_key, 'RS256');
  const assertion = await new SignJWT({ scope: 'https://www.googleapis.com/auth/firebase.messaging' })
    .setProtectedHeader({ alg: 'RS256' }).setIssuer(account.client_email)
    .setAudience('https://oauth2.googleapis.com/token').setIssuedAt().setExpirationTime('1h').sign(key);
  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw Error('FCM authentication failed.');
  const { access_token } = await response.json();
  if (!access_token) throw Error('FCM authentication failed.');
  return { project: account.project_id, accessToken: access_token };
}

async function appleCredentials() {
  const keyId = Deno.env.get('APNS_KEY_ID'), teamId = Deno.env.get('APNS_TEAM_ID'),
    privateKey = Deno.env.get('APNS_PRIVATE_KEY'), topic = Deno.env.get('APNS_BUNDLE_ID'),
    environment = Deno.env.get('APNS_ENVIRONMENT');
  if (!keyId || !teamId || !privateKey || !topic || !['sandbox', 'production'].includes(environment || '')) throw Error('APNs is not configured.');
  const key = await importPKCS8(privateKey.replaceAll('\\n', '\n'), 'ES256');
  const jwt = await new SignJWT({}).setProtectedHeader({ alg: 'ES256', kid: keyId }).setIssuer(teamId).setIssuedAt().sign(key);
  const origin = environment === 'sandbox' ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com';
  return { jwt, origin, topic };
}

async function sendFirebase(device: Device, credentials: Awaited<ReturnType<typeof firebaseCredentials>>): Promise<Delivery> {
  const response = await fetch(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(credentials.project)}/messages:send`, {
    method: 'POST', headers: { Authorization: `Bearer ${credentials.accessToken}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message: { token: device.token, notification, android: { priority: 'high' } } }),
    signal: AbortSignal.timeout(15000),
  });
  if (response.ok) return 'sent';
  const result = await response.json().catch(() => null);
  return result?.error?.details?.some((detail: { errorCode?: string }) => detail.errorCode === 'UNREGISTERED') ? 'expired' : 'failed';
}

async function sendApple(device: Device, credentials: Awaited<ReturnType<typeof appleCredentials>>): Promise<Delivery> {
  const response = await fetch(`${credentials.origin}/3/device/${encodeURIComponent(device.token)}`, {
    method: 'POST', headers: { Authorization: `bearer ${credentials.jwt}`, 'Content-Type': 'application/json',
      'apns-topic': credentials.topic, 'apns-push-type': 'alert', 'apns-priority': '10' },
    body: JSON.stringify({ aps: { alert: notification, sound: 'default' } }), signal: AbortSignal.timeout(15000),
  });
  return response.ok ? 'sent' : response.status === 410 ? 'expired' : 'failed';
}

Deno.serve(async request => {
  if (request.method !== 'POST') return reply(405, { error: 'POST required.' });
  const url = Deno.env.get('SUPABASE_URL'), serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !serviceKey) return reply(503, { error: 'Push dispatch is not configured.' });
  if (!await sameSecret(request.headers.get('Authorization') || '', `Bearer ${serviceKey}`)) return reply(403, { error: 'Backend authorization required.' });
  const body = await request.json().catch(() => null);
  if (!body || typeof body.user_id !== 'string' || !uuid.test(body.user_id)) return reply(400, { error: 'A valid recipient user ID is required.' });
  const db = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const result = await db.from('mobile_notification_devices').select('installation_id,token,platform').eq('user_id', body.user_id);
  if (result.error) return reply(503, { error: 'Could not load recipient installations.' });
  const devices = result.data as Device[];
  const counts = { sent: 0, expired: 0, failed: 0 };
  let firebase: ReturnType<typeof firebaseCredentials> | undefined;
  let apple: ReturnType<typeof appleCredentials> | undefined;
  for (const device of devices) {
    let delivery: Delivery;
    try {
      delivery = device.platform === 'android'
        ? await sendFirebase(device, await (firebase ??= firebaseCredentials()))
        : await sendApple(device, await (apple ??= appleCredentials()));
    } catch { delivery = 'failed'; }
    if (delivery === 'expired') {
      const deletion = await db.from('mobile_notification_devices').delete().eq('user_id', body.user_id)
        .eq('installation_id', device.installation_id).eq('token', device.token);
      if (deletion.error) delivery = 'failed';
    }
    counts[delivery]++;
  }
  return reply(counts.failed ? (counts.sent ? 207 : 502) : 200, counts);
});

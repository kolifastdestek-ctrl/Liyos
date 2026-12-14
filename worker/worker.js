// Liyos bildirim aracısı (Cloudflare Worker, ücretsiz plan).
// Uygulama buraya "şu cihaza bildirim gönder" der, Worker Google FCM'e iletir.
// Gizli ayarlar: SERVICE_ACCOUNT (Firebase hizmet hesabı JSON'u), API_KEY (uygulama ile ortak anahtar)

let cached = { token: null, exp: 0 };

function b64url(buf) {
  let s = '';
  const bytes = new Uint8Array(buf);
  for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function strB64url(str) {
  return b64url(new TextEncoder().encode(str));
}

async function getAccessToken(sa) {
  const now = Math.floor(Date.now() / 1000);
  if (cached.token && cached.exp - 120 > now) return cached.token;

  const header = { alg: 'RS256', typ: 'JWT' };
  const claim = {
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  };
  const unsigned = strB64url(JSON.stringify(header)) + '.' + strB64url(JSON.stringify(claim));

  const pem = sa.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/, '')
    .replace(/-----END PRIVATE KEY-----/, '')
    .replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    der,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(unsigned));
  const jwt = unsigned + '.' + b64url(sig);

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: 'grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=' + jwt,
  });
  const json = await res.json();
  if (!json.access_token) throw new Error('token alinamadi: ' + JSON.stringify(json));
  cached = { token: json.access_token, exp: now + (json.expires_in || 3600) };
  return cached.token;
}

async function sendOne(projectId, access, token, b) {
  const isCall = b.kind === 'call';
  const notification = {
    channel_id: isCall ? 'aramalar' : 'mesajlar',
    sound: 'default',
    icon: 'ic_stat_liyos',
  };
  if (b.tag) notification.tag = String(b.tag);
  const body = {
    message: {
      token,
      notification: { title: String(b.title || 'Liyos'), body: String(b.body || '') },
      android: {
        priority: 'HIGH',
        ttl: isCall ? '45s' : '86400s',
        notification,
      },
      data: { kind: String(b.kind || 'msg'), chat: String(b.chat || '') },
    },
  };
  const res = await fetch('https://fcm.googleapis.com/v1/projects/' + projectId + '/messages:send', {
    method: 'POST',
    headers: { authorization: 'Bearer ' + access, 'content-type': 'application/json' },
    body: JSON.stringify(body),
  });
  return res.status;
}

export default {
  async fetch(request, env) {
    if (request.method !== 'POST') return new Response('Liyos bildirim aracisi calisiyor');
    if (!env.API_KEY || request.headers.get('x-key') !== env.API_KEY) {
      return new Response('yetkisiz', { status: 401 });
    }
    let b;
    try {
      b = await request.json();
    } catch (_) {
      return new Response('hatali istek', { status: 400 });
    }
    const tokens = Array.isArray(b.tokens) ? b.tokens.filter((t) => typeof t === 'string').slice(0, 20) : [];
    if (tokens.length === 0) return new Response('[]', { status: 200 });
    try {
      const sa = JSON.parse(env.SERVICE_ACCOUNT);
      const access = await getAccessToken(sa);
      const codes = await Promise.all(tokens.map((t) => sendOne(sa.project_id, access, t, b)));
      return new Response(JSON.stringify(codes), { headers: { 'content-type': 'application/json' } });
    } catch (e) {
      return new Response('hata: ' + e.message, { status: 500 });
    }
  },
};

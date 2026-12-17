import crypto from 'node:crypto';

export const config = {
  api: {
    bodyParser: false,
  },
};

const APP_ID = 'io.github.bravinevans.eighthpage';
const PKCS8_ED25519_PREFIX = Buffer.from('302e020100300506032b657004220420', 'hex');

const VALID_PRICE_IDS = new Set([
  'pri_01m9zgvh2cx7khze6t5xvfxm2c', // $29 Individual (1 seat)
  'pri_01m9zgxg32stc7pg2vk5er738a', // $28 Writers' Room (2-4 seats)
  'pri_01m9zgz3w9ma3t9hak9j6t04e4', // $27 Production Team (5-50 seats)
]);

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

async function readRawBody(req) {
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(typeof chunk === 'string' ? Buffer.from(chunk) : chunk);
  }
  return Buffer.concat(chunks).toString('utf8');
}

function verifyPaddleSignature(rawBody, signatureHeader, secret) {
  const header = Array.isArray(signatureHeader) ? signatureHeader[0] : signatureHeader;
  const cleanSecret = String(secret || '').trim();
  if (!header || !cleanSecret) return { ok: false, reason: 'missing_header_or_secret' };

  let ts = '';
  const h1Values = [];
  for (const segment of String(header).split(';')) {
    const idx = segment.indexOf('=');
    if (idx <= 0) continue;
    const key = segment.slice(0, idx).trim();
    const val = segment.slice(idx + 1).trim();
    if (key === 'ts') ts = val;
    if (key === 'h1' && val) h1Values.push(val);
  }

  if (!ts || h1Values.length === 0) return { ok: false, reason: 'bad_signature_parts' };

  const ageSeconds = Math.abs(Math.floor(Date.now() / 1000) - Number(ts));
  if (!Number.isFinite(ageSeconds) || ageSeconds > 300) {
    return { ok: false, reason: `ts_drift_${ageSeconds}` };
  }

  const expectedHex = crypto
    .createHmac('sha256', cleanSecret)
    .update(`${ts}:${rawBody}`)
    .digest('hex');
  const expectedBuf = Buffer.from(expectedHex, 'hex');

  for (const h1 of h1Values) {
    if (h1.length !== expectedHex.length || !/^[0-9a-f]+$/i.test(h1)) continue;
    const receivedBuf = Buffer.from(h1, 'hex');
    if (expectedBuf.length === receivedBuf.length && crypto.timingSafeEqual(expectedBuf, receivedBuf)) {
      return { ok: true };
    }
  }

  return { ok: false, reason: 'hmac_mismatch' };
}

function loadEd25519PrivateKey(rawSeed) {
  const normalized = rawSeed.trim().replace(/-/g, '+').replace(/_/g, '/');
  const seed = Buffer.from(normalized, 'base64');
  if (seed.length !== 32) {
    throw new Error('ED25519_PRIVATE_KEY must decode to 32 bytes');
  }
  return crypto.createPrivateKey({
    key: Buffer.concat([PKCS8_ED25519_PREFIX, seed]),
    format: 'der',
    type: 'pkcs8',
  });
}

function signLicenseKey(privateKey, licensee) {
  const payload = JSON.stringify({
    app: APP_ID,
    tier: 'pro',
    licensee,
  });
  const payloadBytes = Buffer.from(payload, 'utf8');
  const signatureBytes = crypto.sign(null, payloadBytes, privateKey);
  return `${payloadBytes.toString('base64url')}.${signatureBytes.toString('base64url')}`;
}

function fallbackNameFromEmail(email) {
  const local = String(email || '').split('@')[0] || 'EighthPage Writer';
  const cleaned = local.replace(/[._-]+/g, ' ').trim();
  if (!cleaned) return 'EighthPage Writer';
  return cleaned.replace(/\b\w/g, (ch) => ch.toUpperCase());
}

async function resolveBuyer(data, paddleApiKey) {
  let email = (data.customer?.email || data.custom_data?.email || '').trim();
  let name = (data.customer?.name || data.custom_data?.name || '').trim();

  if ((!email || !name) && data.customer_id && paddleApiKey) {
    const resp = await fetch(`https://api.paddle.com/customers/${encodeURIComponent(data.customer_id)}`, {
      headers: {
        Authorization: `Bearer ${paddleApiKey}`,
        Accept: 'application/json',
        'Paddle-Version': '1',
      },
    });
    if (resp.ok) {
      const json = await resp.json();
      email = email || (json.data?.email || '').trim();
      name = name || (json.data?.name || '').trim();
    } else {
      const errText = await resp.text().catch(() => '');
      console.error('Paddle customer lookup failed', {
        transactionId: data.id,
        customerId: data.customer_id,
        status: resp.status,
        body: errText.slice(0, 300),
      });
    }
  }

  return {
    email,
    name: name || fallbackNameFromEmail(email),
  };
}

export default async function handler(req, res) {
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST');
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }

  const webhookSecret = (process.env.PADDLE_WEBHOOK_SECRET || '').trim();
  const privateKeyB64 = process.env.ED25519_PRIVATE_KEY;
  const resendApiKey = process.env.RESEND_API_KEY;
  const paddleApiKey = (process.env.PADDLE_API_KEY || '').trim();

  if (!webhookSecret || !privateKeyB64 || !resendApiKey) {
    console.error('Missing required server environment variables for Paddle webhook');
    return res.status(500).json({ ok: false, error: 'Server misconfigured' });
  }

  const rawBody = await readRawBody(req);
  const signatureHeader = req.headers['paddle-signature'];

  const sigCheck = verifyPaddleSignature(rawBody, signatureHeader, webhookSecret);
  if (!sigCheck.ok) {
    console.warn('Paddle signature rejected', {
      reason: sigCheck.reason,
      rawBodyLen: rawBody.length,
      secretLen: webhookSecret.length,
      hasHeader: Boolean(signatureHeader),
    });
    return res.status(401).json({ ok: false, error: 'Invalid Paddle signature' });
  }

  let event;
  try {
    event = JSON.parse(rawBody);
  } catch {
    return res.status(400).json({ ok: false, error: 'Invalid JSON payload' });
  }

  if (event.event_type !== 'transaction.completed') {
    return res.status(200).json({ ok: true, ignored: event.event_type });
  }

  const data = event.data || {};
  const items = Array.isArray(data.items) ? data.items : [];
  let totalSeats = 0;

  for (const item of items) {
    const priceId = item?.price?.id || item?.price_id;
    if (VALID_PRICE_IDS.has(priceId)) {
      const qty = Number(item.quantity);
      totalSeats += Number.isInteger(qty) && qty > 0 ? qty : 1;
    }
  }

  if (totalSeats <= 0) {
    return res.status(200).json({ ok: true, ignored: 'No matching EighthPage price IDs' });
  }

  const { email: buyerEmail, name: buyerName } = await resolveBuyer(data, paddleApiKey);
  if (!buyerEmail) {
    console.error('Unable to resolve buyer email for transaction:', data.id);
    return res.status(500).json({ ok: false, error: 'Could not resolve customer email' });
  }

  const privateKey = loadEd25519PrivateKey(privateKeyB64);
  const keys = [];
  for (let i = 1; i <= totalSeats; i += 1) {
    const licensee = totalSeats === 1 ? buyerName : `${buyerName} (Seat ${i} of ${totalSeats})`;
    keys.push({
      seat: i,
      licensee,
      key: signLicenseKey(privateKey, licensee),
    });
  }

  const fromEmail =
    process.env.LICENSE_FROM_EMAIL ||
    process.env.FEEDBACK_FROM_EMAIL ||
    'EighthPage <onboarding@resend.dev>';

  const subject =
    totalSeats === 1
      ? 'Your EighthPage Perpetual License Key'
      : `Your EighthPage Perpetual License Keys (${totalSeats} Seats)`;

  const plainKeysBlock = keys
    .map((entry) =>
      totalSeats === 1
        ? `Licensee: ${entry.licensee}\nKey:\n${entry.key}`
        : `Seat ${entry.seat} of ${totalSeats} — ${entry.licensee}\n${entry.key}`
    )
    .join('\n\n');

  const textBody = [
    `Thank you for purchasing EighthPage (${totalSeats === 1 ? '1 Perpetual License' : `${totalSeats} Perpetual Seats`}).`,
    `Order Reference: ${data.id || 'N/A'}`,
    '',
    plainKeysBlock,
    '',
    'How to activate offline:',
    '1. Open EighthPage and click the evaluation badge in the top-right corner of the Project Hub.',
    '2. Choose "Enter License Key" and paste your full key string (<payload>.<signature>).',
    '3. Click Activate. EighthPage verifies your Ed25519 signature locally with zero internet checks.',
    '',
    'Download installers anytime: https://www.eighthpage.app/download',
    'Need help? Reply to this email or contact support@eighthpage.app',
  ].join('\n');

  const htmlKeysBlock = keys
    .map(
      (entry) => `
      <div style="margin: 14px 0; padding: 14px; background: #18181b; border: 1px solid #27272a; border-radius: 6px;">
        <div style="font-size: 12px; color: #a1a1aa; margin-bottom: 6px;">
          ${totalSeats === 1 ? `Licensed to: <strong style="color: #fafafa;">${escapeHtml(entry.licensee)}</strong>` : `Seat ${entry.seat} of ${totalSeats} — <strong style="color: #fafafa;">${escapeHtml(entry.licensee)}</strong>`}
        </div>
        <pre style="margin: 0; white-space: pre-wrap; word-break: break-all; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px; color: #fafafa;">${escapeHtml(entry.key)}</pre>
      </div>`
    )
    .join('');

  const htmlBody = `
    <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif; background: #09090b; color: #fafafa; padding: 24px; max-width: 640px;">
      <h2 style="margin: 0 0 8px; font-size: 20px;">Your EighthPage Perpetual License</h2>
      <p style="margin: 0 0 16px; color: #a1a1aa; font-size: 14px;">
        Thank you for supporting independent screenwriting software. Order reference: <code style="color: #fafafa;">${escapeHtml(data.id || 'N/A')}</code>
      </p>
      ${htmlKeysBlock}
      <h3 style="margin: 20px 0 8px; font-size: 15px;">How to Activate Offline</h3>
      <ol style="margin: 0 0 18px; padding-left: 20px; color: #d4d4d8; font-size: 14px; line-height: 1.6;">
        <li>Open EighthPage and click the evaluation badge in the top-right corner of the Project Hub.</li>
        <li>Select <strong>Enter License Key</strong> and paste the full key string above.</li>
        <li>Click <strong>Activate</strong> — verification runs locally on your machine with zero telemetry.</li>
      </ol>
      <p style="margin: 0; color: #a1a1aa; font-size: 13px;">
        Installers: <a href="https://www.eighthpage.app/download" style="color: #fafafa;">eighthpage.app/download</a> · Support: <a href="mailto:support@eighthpage.app" style="color: #fafafa;">support@eighthpage.app</a>
      </p>
    </div>
  `;

  const emailResp = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${resendApiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: fromEmail,
      to: [buyerEmail],
      reply_to: 'support@eighthpage.app',
      subject,
      text: textBody,
      html: htmlBody,
    }),
  });

  if (!emailResp.ok) {
    const errText = await emailResp.text();
    console.error('Resend API error:', emailResp.status, errText);
    return res.status(502).json({ ok: false, error: 'Failed to send license email' });
  }

  return res.status(200).json({ ok: true, issued: totalSeats });
}

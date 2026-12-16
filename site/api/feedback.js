export default async function handler(req, res) {
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST');
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }

  const { category, platform, version, summary, details, replyEmail } = req.body || {};
  if (!summary || !details) {
    return res.status(400).json({ ok: false, error: 'Summary and details are required.' });
  }

  const apiKey = process.env.RESEND_API_KEY;
  if (!apiKey) {
    return res.status(200).json({ ok: false, fallback: 'mailto' });
  }

  const fromEmail =
    process.env.FEEDBACK_FROM_EMAIL || 'EighthPage <onboarding@resend.dev>';
  const toEmail =
    process.env.FEEDBACK_TO_EMAIL || 'eighthpagestudio@gmail.com';

  const tag =
    category === 'bug'
      ? '[Bug]'
      : category === 'enhancement'
        ? '[Feature]'
        : '[Feedback]';
  const subject = `${tag} EighthPage ${version || ''} (${platform || 'Desktop'}): ${summary}`.trim();
  const body = [
    `Type: ${category || 'feedback'}`,
    `Platform: ${platform || 'Unspecified'}`,
    `Version: ${version || 'Unspecified'}`,
    replyEmail ? `Reply-To: ${replyEmail}` : null,
    '',
    'Details:',
    details,
  ]
    .filter(Boolean)
    .join('\n');

  try {
    const response = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from: fromEmail,
        to: [toEmail],
        reply_to: replyEmail || undefined,
        subject,
        text: body,
      }),
    });

    if (!response.ok) {
      return res.status(200).json({ ok: false, fallback: 'mailto' });
    }

    return res.status(200).json({ ok: true, method: 'api' });
  } catch (_) {
    return res.status(200).json({ ok: false, fallback: 'mailto' });
  }
}

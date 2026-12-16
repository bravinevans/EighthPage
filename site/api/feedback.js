function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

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

  const typeLabel =
    category === 'bug'
      ? 'Bug Report'
      : category === 'enhancement'
        ? 'Feature Request'
        : 'Workflow Feedback';
  const tag =
    category === 'bug'
      ? '[Bug]'
      : category === 'enhancement'
        ? '[Feature]'
        : '[Feedback]';

  const cleanPlatform = platform || 'Unspecified';
  const cleanVersion = version || 'Unspecified';
  const cleanReply = (replyEmail || '').trim();
  const subject = `${tag} EighthPage ${cleanVersion} (${cleanPlatform}): ${summary}`.trim();

  const textBody = [
    `Type: ${typeLabel}`,
    `Platform: ${cleanPlatform}`,
    `Version: ${cleanVersion}`,
    cleanReply ? `Reply-To: ${cleanReply}` : null,
    '',
    'Details:',
    details,
  ]
    .filter((line) => line !== null)
    .join('\n');

  const replyRowHtml = cleanReply
    ? `<tr>
         <td style="padding: 10px 14px; color: #a1a1aa; font-size: 13px; border-bottom: 1px solid #27272a; width: 110px;">Reply-To</td>
         <td style="padding: 10px 14px; color: #fafafa; font-size: 14px; border-bottom: 1px solid #27272a;">
           <a href="mailto:${escapeHtml(cleanReply)}" style="color: #fafafa; text-decoration: underline;">${escapeHtml(cleanReply)}</a>
         </td>
       </tr>`
    : '';

  const htmlBody = `<!DOCTYPE html>
<html lang="en">
<body style="margin: 0; padding: 28px 16px; background-color: #09090b; color: #fafafa; font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; line-height: 1.65;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width: 640px; margin: 0 auto; background-color: #18181b; border: 1px solid #27272a; border-radius: 6px;">
    <tr>
      <td style="padding: 24px 28px; border-bottom: 1px solid #27272a;">
        <div style="font-size: 11px; letter-spacing: 0.12em; text-transform: uppercase; color: #a1a1aa; margin-bottom: 6px;">
          EIGHTHPAGE FEEDBACK • ${escapeHtml(typeLabel.toUpperCase())}
        </div>
        <h1 style="margin: 0; font-size: 20px; font-weight: 600; color: #fafafa; line-height: 1.35;">
          ${escapeHtml(summary)}
        </h1>
      </td>
    </tr>
    <tr>
      <td style="padding: 20px 28px 8px 28px;">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border: 1px solid #27272a; border-radius: 4px; background-color: #09090b;">
          <tr>
            <td style="padding: 10px 14px; color: #a1a1aa; font-size: 13px; border-bottom: 1px solid #27272a; width: 110px;">Type</td>
            <td style="padding: 10px 14px; color: #fafafa; font-size: 14px; border-bottom: 1px solid #27272a;">${escapeHtml(typeLabel)}</td>
          </tr>
          <tr>
            <td style="padding: 10px 14px; color: #a1a1aa; font-size: 13px; border-bottom: 1px solid #27272a;">Platform</td>
            <td style="padding: 10px 14px; color: #fafafa; font-size: 14px; border-bottom: 1px solid #27272a;">${escapeHtml(cleanPlatform)}</td>
          </tr>
          <tr>
            <td style="padding: 10px 14px; color: #a1a1aa; font-size: 13px; ${cleanReply ? 'border-bottom: 1px solid #27272a;' : ''}">Version</td>
            <td style="padding: 10px 14px; color: #fafafa; font-size: 14px; font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; ${cleanReply ? 'border-bottom: 1px solid #27272a;' : ''}">${escapeHtml(cleanVersion)}</td>
          </tr>
          ${replyRowHtml}
        </table>
      </td>
    </tr>
    <tr>
      <td style="padding: 16px 28px 28px 28px;">
        <div style="font-size: 12px; letter-spacing: 0.08em; text-transform: uppercase; color: #a1a1aa; margin-bottom: 10px;">
          Details
        </div>
        <div style="padding: 16px 18px; background-color: #09090b; border: 1px solid #27272a; border-radius: 4px; color: #fafafa; font-size: 15px; line-height: 1.7; white-space: pre-wrap;">${escapeHtml(details)}</div>
      </td>
    </tr>
  </table>
</body>
</html>`;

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
        reply_to: cleanReply || undefined,
        subject,
        html: htmlBody,
        text: textBody,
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

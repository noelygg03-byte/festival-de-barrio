const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

type InvitationPayload = {
  email: string;
  festivalTitle: string;
  role: 'editor' | 'reader';
  invitationCode: string;
  invitationUrl?: string;
};

function jsonResponse(
  status: number,
  body: Record<string, unknown>,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

function escapeHtml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#039;');
}

function isValidEmail(email: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
}

function isValidHttpUrl(value: string): boolean {
  try {
    const url = new URL(value);
    return url.protocol === 'http:' || url.protocol === 'https:';
  } catch {
    return false;
  }
}

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return jsonResponse(405, { success: false, error: 'Método no permitido.' });
  }

  const apiKey = Deno.env.get('RESEND_API_KEY');
  const from = Deno.env.get('RESEND_FROM');
  if (!apiKey || !from) {
    console.error('Resend configuration is incomplete.');
    return jsonResponse(503, {
      success: false,
      error: 'El servicio de correo no está configurado.',
    });
  }

  let payload: Partial<InvitationPayload>;
  try {
    const body: unknown = await request.json();
    if (typeof body !== 'object' || body === null || Array.isArray(body)) {
      return jsonResponse(400, {
        success: false,
        error: 'El cuerpo de la petición no es válido.',
      });
    }
    payload = body as Partial<InvitationPayload>;
  } catch {
    return jsonResponse(400, {
      success: false,
      error: 'El cuerpo de la petición no es un JSON válido.',
    });
  }

  const { email, festivalTitle, role, invitationCode, invitationUrl } = payload;
  if (!email || !festivalTitle || !role || !invitationCode) {
    return jsonResponse(400, {
      success: false,
      error: 'Faltan campos obligatorios.',
    });
  }
  if (!isValidEmail(email)) {
    return jsonResponse(400, {
      success: false,
      error: 'El correo electrónico no es válido.',
    });
  }
  if (role !== 'editor' && role !== 'reader') {
    return jsonResponse(400, {
      success: false,
      error: 'El rol debe ser editor o reader.',
    });
  }
  if (invitationUrl && !isValidHttpUrl(invitationUrl)) {
    return jsonResponse(400, {
      success: false,
      error: 'La URL de invitación no es válida.',
    });
  }

  const safeFestivalTitle = escapeHtml(festivalTitle);
  const safeRole = role === 'editor' ? 'Editora o editor' : 'Lectora o lector';
  const safeCode = escapeHtml(invitationCode);
  const actionUrl = invitationUrl
    ? escapeHtml(invitationUrl)
    : 'https://festivaldebarrio.es';
  const actionLabel = invitationUrl
    ? 'Aceptar invitación'
    : 'Ir a Festival de Barrio';
  // Plantilla con el estilo de la app (generada desde supabase/email_templates/build.py).
  const action = `
<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:8px auto 4px;">
  <tr>
    <td align="center" bgcolor="#078849" style="border-radius:999px;background:#078849;">
      <a href="${actionUrl}" target="_blank"
         style="display:inline-block;padding:15px 34px;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:16px;font-weight:800;color:#ffffff;text-decoration:none;border-radius:999px;">
        ${actionLabel}
      </a>
    </td>
  </tr>
</table>`;

  const html = `<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light">
<meta name="supported-color-schemes" content="light">
<title>Invitación a ${safeFestivalTitle} · Festival de Barrio</title>
<link href="https://fonts.googleapis.com/css2?family=Nunito:wght@400;700;800;900&display=swap" rel="stylesheet">
<style>
  @media only screen and (max-width: 620px) {
    .card { width: 100% !important; }
    .full { width: 100% !important; height: auto !important; }
  }
</style>
</head>
<body style="margin:0;padding:0;background:#FFF8E3;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:#FFF8E3;">Tienes una invitación para unirte a un festival.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#FFF8E3" style="background:#FFF8E3;">
  <tr>
    <td align="center" style="padding:28px 12px;">
      <table role="presentation" class="card" width="600" cellpadding="0" cellspacing="0" border="0"
             style="width:600px;max-width:100%;background:#ffffff;border:1px solid #F0EDE4;border-radius:22px;overflow:hidden;">
        <tr>
          <td style="padding:0;line-height:0;">
            <a href="https://festivaldebarrio.es" target="_blank">
              <img class="full" src="https://festivaldebarrio.es/email/cabecera.jpg" width="600" alt="Festival de Barrio"
                   style="display:block;width:100%;min-width:100%;height:auto;border:0;">
            </a>
          </td>
        </tr>
        <tr><td style="padding:0;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td height="6" style="height:6px;line-height:6px;font-size:0;background:#087F4E;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#F28A1C;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#FFC233;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#E8553B;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#087F4E;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#F28A1C;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#FFC233;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#E8553B;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#087F4E;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#F28A1C;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#FFC233;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#E8553B;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#087F4E;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#F28A1C;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#FFC233;">&nbsp;</td><td height="6" style="height:6px;line-height:6px;font-size:0;background:#E8553B;">&nbsp;</td></tr></table></td></tr>
        <tr>
          <td style="padding:34px 36px 30px;background:#FFFCF4;">
            <h1 style="margin:0 0 14px;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:26px;line-height:1.25;font-weight:900;color:#087F4E;text-align:center;">
              ¡Tienes una invitación! 🎉
            </h1>
            <p style="margin:0 0 16px;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:16px;line-height:1.6;color:#10251D;text-align:center;">¡Te han invitado a organizar un festival!</p>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:6px 0 22px;">
  <tr>
    <td align="center" style="padding:20px 18px;background:#ffffff;border:1px solid #F0EDE4;border-radius:18px;">
      <p style="margin:0 0 6px;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:12px;font-weight:800;letter-spacing:1.5px;text-transform:uppercase;color:#F28A1C;">Festival</p>
      <p style="margin:0 0 14px;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:22px;line-height:1.3;font-weight:900;color:#10251D;">${safeFestivalTitle}</p>
      <span style="display:inline-block;padding:6px 14px;border-radius:999px;background:#D8F6D8;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:13px;font-weight:800;color:#087F4E;">Rol: ${safeRole}</span>
    </td>
  </tr>
</table>
<p style="margin:0 0 10px;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:15px;line-height:1.5;color:#10251D;text-align:center;">Tu código de invitación:</p>
<table role="presentation" cellpadding="0" cellspacing="0" border="0" align="center" style="margin:0 auto 22px;">
  <tr>
    <td align="center" style="padding:14px 26px;background:#FFF8E3;border:2px dashed #FFC233;border-radius:14px;">
      <span style="font-family:'Courier New',Courier,monospace;font-size:26px;font-weight:700;letter-spacing:4px;color:#10251D;">${safeCode}</span>
    </td>
  </tr>
</table>
<p style="margin:0 0 16px;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:16px;line-height:1.6;color:#10251D;text-align:center;">Entra en Festival de Barrio, pulsa <strong>«Aceptar invitación»</strong> y escribe este código.</p>${action}
          </td>
        </tr>
        <tr>
          <td style="padding:0;line-height:0;">
            <img class="full" src="https://festivaldebarrio.es/email/pie.jpg" width="600" alt=""
                 style="display:block;width:100%;min-width:100%;height:auto;border:0;">
          </td>
        </tr>
        <tr>
          <td style="padding:18px 30px 22px;background:#1C5B3F;">
            <p style="margin:0;font-family:'Nunito', 'Trebuchet MS', 'Segoe UI', Arial, sans-serif;font-size:12px;line-height:1.6;color:#D8F6D8;text-align:center;">
              Si no esperabas esta invitación, puedes ignorar este correo.<br>
              <a href="https://festivaldebarrio.es" style="color:#FFD166;font-weight:700;text-decoration:none;">festivaldebarrio.es</a>
              &nbsp;·&nbsp; Organiza el festival junto a tu equipo
            </p>
          </td>
        </tr>
      </table>
    </td>
  </tr>
</table>
</body>
</html>
`;

  try {
    const response = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        from,
        to: [email],
        subject: `Invitación a ${festivalTitle}`,
        html,
      }),
    });

    const result: unknown = await response.json();
    if (!response.ok) {
      console.error('Resend rejected the email request.', {
        status: response.status,
        result,
      });
      return jsonResponse(502, {
        success: false,
        error: 'No se pudo enviar el correo de invitación.',
      });
    }

    const resendId =
      typeof result === 'object' && result !== null && 'id' in result
        ? (result as { id?: unknown }).id
        : undefined;
    return jsonResponse(200, {
      success: true,
      id: typeof resendId === 'string' ? resendId : null,
    });
  } catch (error) {
    console.error(
      'Could not reach Resend.',
      error instanceof Error ? error.message : 'Unknown error',
    );
    return jsonResponse(502, {
      success: false,
      error: 'No se pudo conectar con el servicio de correo.',
    });
  }
});

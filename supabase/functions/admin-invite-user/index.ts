// Invita a una persona nueva a Festival de Barrio (solo superadmin).
//
// Supabase le envía el correo de invitación. Al abrir el enlace entra en la
// app y elige su contraseña (pantalla «Activa tu cuenta»).
//
// Seguridad: la clave de servicio solo existe aquí, en el servidor. Antes de
// usarla se comprueba, con la sesión de quien llama, que es superadmin.
import { createClient } from 'npm:@supabase/supabase-js@2';

const SITE_URL = 'https://festivaldebarrio.es';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function respond(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return respond(405, { error: 'method_not_allowed' });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    console.error('Faltan variables de entorno de Supabase.');
    return respond(500, { error: 'server_not_configured' });
  }

  const authorization = request.headers.get('Authorization');
  if (!authorization) return respond(401, { error: 'unauthorized' });

  // 1) ¿Quien llama es superadmin? Se pregunta con SU sesión.
  const caller = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: isSuperadmin, error: checkError } = await caller.rpc(
    'is_superadmin',
  );
  if (checkError || isSuperadmin !== true) {
    return respond(403, { error: 'forbidden' });
  }

  // 2) Datos del formulario.
  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return respond(400, { error: 'invalid_body' });
  }
  const email = String(body.email ?? '').trim().toLowerCase();
  const name = String(body.name ?? '').trim().slice(0, 80);
  if (!EMAIL_PATTERN.test(email) || email.length > 320) {
    return respond(400, { error: 'invalid_email' });
  }
  if (name.length === 0) {
    return respond(400, { error: 'invalid_name' });
  }

  // 3) Invitación con la clave de servicio (solo en el servidor).
  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await admin.auth.admin.inviteUserByEmail(email, {
    data: { display_name: name, needs_password: true },
    redirectTo: SITE_URL,
  });
  if (error) {
    const message = (error.message ?? '').toLowerCase();
    if (
      (error as { code?: string }).code === 'email_exists' ||
      message.includes('already') ||
      message.includes('registered')
    ) {
      return respond(409, { error: 'email_exists' });
    }
    console.error('No se pudo enviar la invitación.', error.message);
    return respond(502, { error: 'invite_failed' });
  }

  // 4) Queda registrado en la actividad del panel.
  const userId = data.user?.id;
  if (userId) {
    const { error: logError } = await caller.rpc('admin_record_invite', {
      p_user_id: userId,
      p_email: email,
    });
    if (logError) console.error('No se pudo registrar la invitación.');
  }

  return respond(200, { ok: true, user_id: userId ?? null });
});

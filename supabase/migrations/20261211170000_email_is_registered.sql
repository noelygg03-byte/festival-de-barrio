-- Inicio de sesión con mensajes distintos para «correo no registrado» y
-- «contraseña incorrecta» (requisito de la entrega).
--
-- Supabase Auth responde igual en los dos casos («Invalid login
-- credentials») para no revelar qué correos existen. Esta función permite a
-- la app distinguirlos: solo devuelve verdadero o falso, nunca datos de la
-- cuenta. Se puede llamar sin sesión (anon) porque se usa en la pantalla de
-- inicio de sesión y en la de recuperar la contraseña.
-- Contrapartida conocida: permite comprobar si un correo tiene cuenta
-- (enumeración de usuarios). Supabase limita la frecuencia de peticiones.

create or replace function public.email_is_registered(p_email text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from auth.users u
    where lower(u.email) = lower(btrim(coalesce(p_email, '')))
  );
$$;

revoke all on function public.email_is_registered(text) from public;
grant execute on function public.email_is_registered(text) to anon, authenticated;

-- Superadministración de la plataforma (panel de administración).
--
-- Hasta ahora los permisos eran solo por edición (propietario, editor y
-- lector). Esta migración añade un nivel por encima: la superadministración,
-- que ve las cuentas, las ediciones y los pagos de Stripe de toda la app.
--
-- Seguridad:
--  * Quién es superadmin se guarda en private.app_admins. El esquema
--    "private" no lo expone la API REST, así que nadie puede hacerse
--    superadmin desde la app: solo se cambia desde el panel de Supabase.
--  * Las políticas RLS de siempre no cambian: los usuarios normales siguen
--    viendo solo sus ediciones.
--  * El panel usa funciones SECURITY DEFINER que lo primero que hacen es
--    comprobar que quien llama es superadmin; si no, devuelven 42501.
--  * Las cuentas no se borran: se desactivan (auth.users.banned_until). Así
--    no quedan gastos ni pagos con un usuario que ya no existe.

-- 1) Tablas privadas --------------------------------------------------------

create table if not exists private.app_admins (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table private.app_admins enable row level security;
revoke all on private.app_admins from public, anon, authenticated;

-- Registro de lo que hace la superadministración (auditoría).
create table if not exists private.admin_audit_log (
  id bigint generated always as identity primary key,
  admin_id uuid references auth.users (id) on delete set null,
  action text not null,
  target_type text not null,
  target_id uuid,
  target_label text,
  created_at timestamptz not null default now()
);
alter table private.admin_audit_log enable row level security;
revoke all on private.admin_audit_log from public, anon, authenticated;

-- 2) Comprobaciones ---------------------------------------------------------

create or replace function private.is_superadmin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from private.app_admins a where a.user_id = auth.uid()
  );
$$;

create or replace function private.require_superadmin()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Se requiere una sesion activa' using errcode = '28000';
  end if;
  if not private.is_superadmin() then
    raise exception 'Solo la superadministracion puede hacer esto'
      using errcode = '42501';
  end if;
end;
$$;

-- La app la usa para saber si enseña el panel.
create or replace function public.is_superadmin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select private.is_superadmin();
$$;

-- 3) Resumen del panel ------------------------------------------------------

create or replace function public.admin_dashboard()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_result jsonb;
begin
  perform private.require_superadmin();

  select jsonb_build_object(
    'users_total', (select count(*) from auth.users),
    'users_confirmed', (
      select count(*) from auth.users u
      where u.email_confirmed_at is not null
        and (u.banned_until is null or u.banned_until <= now())
    ),
    'users_pending', (
      select count(*) from auth.users u
      where u.email_confirmed_at is null
        and (u.banned_until is null or u.banned_until <= now())
    ),
    'users_disabled', (
      select count(*) from auth.users u where u.banned_until > now()
    ),
    'editions_active', (
      select count(*) from public.festival_editions e where e.archived_at is null
    ),
    'editions_archived', (
      select count(*) from public.festival_editions e
      where e.archived_at is not null
    ),
    'expenses_total_cents', (
      select coalesce(sum(x.amount_cents), 0) from public.expenses x
    ),
    'payments_count', (
      select count(*) from public.edition_contributions c where c.status = 'paid'
    ),
    'payments_total_cents', (
      select coalesce(sum(c.amount_cents), 0)
      from public.edition_contributions c
      where c.status = 'paid'
    ),
    'months', (
      select jsonb_agg(
        jsonb_build_object(
          'month', to_char(m.month_start, 'YYYY-MM'),
          'users', (
            select count(*) from auth.users u
            where date_trunc('month', u.created_at) = m.month_start
          ),
          'editions', (
            select count(*) from public.festival_editions e
            where date_trunc('month', e.created_at) = m.month_start
          ),
          'payments_cents', (
            select coalesce(sum(c.amount_cents), 0)
            from public.edition_contributions c
            where c.status = 'paid'
              and date_trunc('month', c.paid_at) = m.month_start
          )
        )
        order by m.month_start
      )
      from generate_series(
        date_trunc('month', now()) - interval '7 months',
        date_trunc('month', now()),
        interval '1 month'
      ) as m (month_start)
    )
  )
  into v_result;

  return v_result;
end;
$$;

-- 4) Listados ---------------------------------------------------------------

create or replace function public.admin_list_users()
returns table (
  id uuid,
  email text,
  display_name text,
  created_at timestamptz,
  last_sign_in_at timestamptz,
  confirmed boolean,
  disabled boolean,
  is_superadmin boolean,
  editions_count integer,
  owned_count integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform private.require_superadmin();
  return query
  select
    u.id,
    u.email::text,
    p.display_name,
    u.created_at,
    u.last_sign_in_at,
    u.email_confirmed_at is not null,
    coalesce(u.banned_until > now(), false),
    exists (select 1 from private.app_admins a where a.user_id = u.id),
    (select count(*)::integer from public.edition_members m
      where m.user_id = u.id),
    (select count(*)::integer from public.edition_members m
      where m.user_id = u.id and m.role = 'owner')
  from auth.users u
  left join public.profiles p on p.id = u.id
  order by lower(coalesce(p.display_name, u.email::text));
end;
$$;

create or replace function public.admin_list_editions()
returns table (
  id uuid,
  title text,
  venue text,
  start_date date,
  end_date date,
  archived_at timestamptz,
  created_at timestamptz,
  owner_name text,
  members_count integer,
  activities_count integer,
  expenses_total_cents bigint,
  paid_cents bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform private.require_superadmin();
  return query
  select
    e.id,
    e.title,
    e.venue,
    e.start_date,
    e.end_date,
    e.archived_at,
    e.created_at,
    (select p.display_name
       from public.edition_members m
       join public.profiles p on p.id = m.user_id
      where m.edition_id = e.id and m.role = 'owner'
      limit 1),
    (select count(*)::integer from public.edition_members m
      where m.edition_id = e.id),
    (select count(*)::integer from public.activities a
      where a.edition_id = e.id),
    (select coalesce(sum(x.amount_cents), 0)::bigint from public.expenses x
      where x.edition_id = e.id),
    (select coalesce(sum(c.amount_cents), 0)::bigint
       from public.edition_contributions c
      where c.edition_id = e.id and c.status = 'paid')
  from public.festival_editions e
  order by e.archived_at nulls first, e.start_date;
end;
$$;

create or replace function public.admin_list_payments()
returns table (
  id uuid,
  edition_title text,
  expense_title text,
  user_name text,
  user_email text,
  amount_cents bigint,
  status text,
  created_at timestamptz,
  paid_at timestamptz,
  payment_intent_id text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform private.require_superadmin();
  return query
  select
    c.id,
    e.title,
    x.title,
    p.display_name,
    u.email::text,
    c.amount_cents,
    case
      when c.status = 'pending' and c.expires_at <= now() then 'expired'
      else c.status
    end,
    c.created_at,
    c.paid_at,
    c.payment_intent_id
  from public.edition_contributions c
  join public.festival_editions e on e.id = c.edition_id
  left join public.expenses x on x.id = c.expense_id
  left join public.profiles p on p.id = c.user_id
  left join auth.users u on u.id = c.user_id
  order by coalesce(c.paid_at, c.created_at) desc;
end;
$$;

create or replace function public.admin_recent_activity(p_limit integer default 20)
returns table (
  kind text,
  title text,
  detail text,
  happened_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform private.require_superadmin();
  return query
  select a.kind, a.title, a.detail, a.happened_at
  from (
    select 'user_created'::text as kind,
           'Nueva cuenta registrada'::text as title,
           u.email::text as detail,
           u.created_at as happened_at
    from auth.users u
    union all
    select 'user_confirmed', 'Cuenta confirmada', u.email::text,
           u.email_confirmed_at
    from auth.users u
    where u.email_confirmed_at is not null
    union all
    select 'edition_created', 'Edición creada', e.title, e.created_at
    from public.festival_editions e
    union all
    select 'edition_archived', 'Edición archivada', e.title, e.archived_at
    from public.festival_editions e
    where e.archived_at is not null
    union all
    select 'payment', 'Pago con Stripe recibido',
           coalesce(p.display_name, 'Sin nombre') || ' · '
             || replace(to_char(c.amount_cents / 100.0, 'FM999999990.00'), '.', ',') || ' €'
             || coalesce(' · ' || x.title, ''),
           c.paid_at
    from public.edition_contributions c
    left join public.profiles p on p.id = c.user_id
    left join public.expenses x on x.id = c.expense_id
    where c.status = 'paid' and c.paid_at is not null
    union all
    select 'admin_' || l.action,
           case l.action
             when 'disable_user' then 'Cuenta desactivada'
             when 'enable_user' then 'Cuenta reactivada'
             when 'archive_edition' then 'Edición archivada por la administración'
             when 'reactivate_edition' then 'Edición reactivada por la administración'
             else l.action
           end,
           l.target_label,
           l.created_at
    from private.admin_audit_log l
  ) a
  where a.happened_at is not null
  order by a.happened_at desc
  limit least(greatest(coalesce(p_limit, 20), 1), 100);
end;
$$;

-- 5) Acciones ---------------------------------------------------------------

-- Desactiva o reactiva una cuenta. Una cuenta desactivada no puede iniciar
-- sesión y se cierran sus sesiones abiertas, pero sus datos se conservan.
create or replace function public.admin_set_user_disabled(
  p_user_id uuid,
  p_disabled boolean
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_email text;
begin
  perform private.require_superadmin();

  if p_user_id = auth.uid() then
    raise exception 'No puedes desactivar tu propia cuenta' using errcode = '22023';
  end if;
  if exists (select 1 from private.app_admins a where a.user_id = p_user_id) then
    raise exception 'No se puede desactivar una cuenta de superadministracion'
      using errcode = '42501';
  end if;

  select u.email::text into v_email from auth.users u where u.id = p_user_id;
  if not found then
    raise exception 'Cuenta no encontrada' using errcode = 'P0002';
  end if;

  update auth.users
  set banned_until = case
        when p_disabled then now() + interval '100 years'
        else null
      end,
      updated_at = now()
  where id = p_user_id;

  if p_disabled then
    -- Cierra sus sesiones: los tokens de refresco se borran en cascada.
    delete from auth.sessions where user_id = p_user_id;
  end if;

  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (
    auth.uid(),
    case when p_disabled then 'disable_user' else 'enable_user' end,
    'user', p_user_id, v_email
  );
end;
$$;

-- Archiva o reactiva cualquier edición (moderación). No borra nada.
create or replace function public.admin_set_edition_archived(
  p_edition_id uuid,
  p_archived boolean
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_title text;
begin
  perform private.require_superadmin();

  update public.festival_editions e
  set archived_at = case when p_archived then now() else null end
  where e.id = p_edition_id
    and (e.archived_at is null) = p_archived
  returning e.title into v_title;

  if not found then
    raise exception 'La edicion no existe o ya estaba en ese estado'
      using errcode = '55000';
  end if;

  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (
    auth.uid(),
    case when p_archived then 'archive_edition' else 'reactivate_edition' end,
    'edition', p_edition_id, v_title
  );
end;
$$;

-- 6) Permisos ---------------------------------------------------------------

revoke all on function private.is_superadmin() from public, anon;
revoke all on function private.require_superadmin() from public, anon;
grant execute on function private.is_superadmin() to authenticated;
grant execute on function private.require_superadmin() to authenticated;

revoke all on function public.is_superadmin() from public, anon;
revoke all on function public.admin_dashboard() from public, anon;
revoke all on function public.admin_list_users() from public, anon;
revoke all on function public.admin_list_editions() from public, anon;
revoke all on function public.admin_list_payments() from public, anon;
revoke all on function public.admin_recent_activity(integer) from public, anon;
revoke all on function public.admin_set_user_disabled(uuid, boolean) from public, anon;
revoke all on function public.admin_set_edition_archived(uuid, boolean) from public, anon;

grant execute on function public.is_superadmin() to authenticated;
grant execute on function public.admin_dashboard() to authenticated;
grant execute on function public.admin_list_users() to authenticated;
grant execute on function public.admin_list_editions() to authenticated;
grant execute on function public.admin_list_payments() to authenticated;
grant execute on function public.admin_recent_activity(integer) to authenticated;
grant execute on function public.admin_set_user_disabled(uuid, boolean) to authenticated;
grant execute on function public.admin_set_edition_archived(uuid, boolean) to authenticated;

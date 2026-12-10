-- Panel de superadministración (3): fichas, editar y borrar.
--
-- Fichas: quién participa en qué edición y en qué ediciones está cada cuenta.
-- Editar: datos de una edición, rol de un miembro y quitar a un miembro.
-- Borrar: ediciones y cuentas, con las mismas reglas que protegen los datos:
--   * Una edición solo se borra si está archivada y no tiene documentos ni
--     pagos de Stripe (igual que delete_archived_festival_edition).
--   * Un miembro solo se quita si no tiene gastos en esa edición.
--   * Una cuenta solo se borra si no tiene historial (gastos, pagos,
--     actividades, documentos, invitaciones ni ediciones propias). Si lo
--     tiene, se desactiva: así no quedan usuarios fantasma.
-- Todo queda registrado en private.admin_audit_log.

-- 1) Motivos que impiden borrar o quitar ---------------------------------

create or replace function private.user_delete_blockers(p_user_id uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select array_remove(array[
    case when exists (select 1 from public.edition_members m
                      where m.user_id = p_user_id and m.role = 'owner')
      then 'Es propietaria/o de alguna edición' end,
    case when exists (select 1 from public.expenses x
                      where x.paid_by = p_user_id or x.created_by = p_user_id)
      then 'Ha creado o pagado gastos' end,
    case when exists (select 1 from public.expense_splits s
                      where s.user_id = p_user_id)
      then 'Participa en el reparto de gastos' end,
    case when exists (select 1 from public.edition_contributions c
                      where c.user_id = p_user_id)
      then 'Tiene pagos con Stripe' end,
    case when exists (select 1 from public.activities a
                      where a.created_by = p_user_id)
      then 'Ha creado actividades' end,
    case when exists (select 1 from public.edition_documents d
                      where d.created_by = p_user_id)
      then 'Ha subido documentos' end,
    case when exists (select 1 from public.edition_spaces s
                      where s.created_by = p_user_id)
           or exists (select 1 from public.edition_resources r
                      where r.created_by = p_user_id)
      then 'Ha creado espacios o recursos' end,
    case when exists (select 1 from public.edition_invitations i
                      where i.invited_by = p_user_id or i.accepted_by = p_user_id)
      then 'Ha enviado o aceptado invitaciones' end,
    case when exists (select 1 from private.app_admins a
                      where a.user_id = p_user_id)
      then 'Es una cuenta de superadministración' end
  ], null);
$$;

create or replace function private.member_remove_blockers(
  p_edition_id uuid,
  p_user_id uuid
)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select array_remove(array[
    case when exists (select 1 from public.edition_members m
                      where m.edition_id = p_edition_id
                        and m.user_id = p_user_id and m.role = 'owner')
      then 'Es la persona propietaria' end,
    case when exists (select 1 from public.expenses x
                      where x.edition_id = p_edition_id and x.paid_by = p_user_id)
      then 'Ha pagado gastos de esta edición' end,
    case when exists (select 1 from public.expense_splits s
                      where s.edition_id = p_edition_id and s.user_id = p_user_id)
      then 'Participa en el reparto de gastos' end,
    case when exists (select 1 from public.edition_contributions c
                      where c.edition_id = p_edition_id and c.user_id = p_user_id)
      then 'Tiene pagos con Stripe en esta edición' end
  ], null);
$$;

revoke all on function private.user_delete_blockers(uuid) from public, anon;
revoke all on function private.member_remove_blockers(uuid, uuid) from public, anon;
grant execute on function private.user_delete_blockers(uuid) to authenticated;
grant execute on function private.member_remove_blockers(uuid, uuid) to authenticated;

-- 2) Fichas ------------------------------------------------------------------

create or replace function public.admin_edition_detail(p_edition_id uuid)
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
    'id', e.id,
    'title', e.title,
    'venue', e.venue,
    'description', e.description,
    'start_date', e.start_date,
    'end_date', e.end_date,
    'archived_at', e.archived_at,
    'created_at', e.created_at,
    'activities_count', (select count(*) from public.activities a where a.edition_id = e.id),
    'documents_count', (select count(*) from public.edition_documents d where d.edition_id = e.id),
    'expenses_count', (select count(*) from public.expenses x where x.edition_id = e.id),
    'expenses_total_cents', (select coalesce(sum(x.amount_cents), 0) from public.expenses x where x.edition_id = e.id),
    'paid_count', (select count(*) from public.edition_contributions c where c.edition_id = e.id and c.status = 'paid'),
    'paid_cents', (select coalesce(sum(c.amount_cents), 0) from public.edition_contributions c where c.edition_id = e.id and c.status = 'paid'),
    'delete_blockers', to_jsonb(array_remove(array[
      case when e.archived_at is null then 'Primero hay que archivarla' end,
      case when exists (select 1 from public.edition_documents d where d.edition_id = e.id)
        then 'Tiene documentos subidos' end,
      case when exists (select 1 from public.edition_contributions c where c.edition_id = e.id)
        then 'Tiene pagos con Stripe' end
    ], null)),
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
          'user_id', m.user_id,
          'name', p.display_name,
          'email', u.email,
          'role', m.role,
          'joined_at', m.joined_at,
          'disabled', coalesce(u.banned_until > now(), false),
          'paid_expenses', (select count(*) from public.expenses x
                            where x.edition_id = e.id and x.paid_by = m.user_id),
          'share_cents', (select coalesce(sum(s.amount_cents), 0) from public.expense_splits s
                          where s.edition_id = e.id and s.user_id = m.user_id),
          'remove_blockers', to_jsonb(private.member_remove_blockers(e.id, m.user_id))
        ) order by (m.role = 'owner') desc, m.role, lower(coalesce(p.display_name, '')))
      from public.edition_members m
      left join public.profiles p on p.id = m.user_id
      left join auth.users u on u.id = m.user_id
      where m.edition_id = e.id
    ), '[]'::jsonb)
  )
  into v_result
  from public.festival_editions e
  where e.id = p_edition_id;

  if v_result is null then
    raise exception 'Edicion no encontrada' using errcode = 'P0002';
  end if;
  return v_result;
end;
$$;

create or replace function public.admin_user_detail(p_user_id uuid)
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
    'id', u.id,
    'email', u.email,
    'name', p.display_name,
    'created_at', u.created_at,
    'last_sign_in_at', u.last_sign_in_at,
    'confirmed', u.email_confirmed_at is not null,
    'disabled', coalesce(u.banned_until > now(), false),
    'is_superadmin', exists (select 1 from private.app_admins a where a.user_id = u.id),
    'expenses_paid', (select count(*) from public.expenses x where x.paid_by = u.id),
    'payments_count', (select count(*) from public.edition_contributions c
                       where c.user_id = u.id and c.status = 'paid'),
    'payments_cents', (select coalesce(sum(c.amount_cents), 0) from public.edition_contributions c
                       where c.user_id = u.id and c.status = 'paid'),
    'activities_count', (select count(*) from public.activities a where a.created_by = u.id),
    'delete_blockers', to_jsonb(private.user_delete_blockers(u.id)),
    'memberships', coalesce((
      select jsonb_agg(jsonb_build_object(
          'edition_id', e.id,
          'title', e.title,
          'role', m.role,
          'archived', e.archived_at is not null,
          'start_date', e.start_date,
          'end_date', e.end_date
        ) order by e.start_date)
      from public.edition_members m
      join public.festival_editions e on e.id = m.edition_id
      where m.user_id = u.id
    ), '[]'::jsonb)
  )
  into v_result
  from auth.users u
  left join public.profiles p on p.id = u.id
  where u.id = p_user_id;

  if v_result is null then
    raise exception 'Cuenta no encontrada' using errcode = 'P0002';
  end if;
  return v_result;
end;
$$;

-- 3) Editar ------------------------------------------------------------------

create or replace function public.admin_update_edition(
  p_edition_id uuid,
  p_title text,
  p_venue text,
  p_start_date date,
  p_end_date date,
  p_description text
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_archived timestamptz;
begin
  perform private.require_superadmin();

  if nullif(btrim(p_title), '') is null or nullif(btrim(p_venue), '') is null then
    raise exception 'El titulo y el recinto son obligatorios' using errcode = '22023';
  end if;
  if p_start_date is null or p_end_date is null or p_end_date < p_start_date then
    raise exception 'Las fechas no son validas' using errcode = '22023';
  end if;

  select e.archived_at into v_archived
  from public.festival_editions e where e.id = p_edition_id for update;
  if not found then
    raise exception 'Edicion no encontrada' using errcode = 'P0002';
  end if;
  if v_archived is not null then
    raise exception 'La edicion esta archivada: reactivala para editarla'
      using errcode = '55000';
  end if;

  -- El trigger validate_edition_date_change impide dejar actividades fuera.
  update public.festival_editions
  set title = left(btrim(p_title), 120),
      venue = left(btrim(p_venue), 160),
      start_date = p_start_date,
      end_date = p_end_date,
      description = nullif(btrim(coalesce(p_description, '')), '')
  where id = p_edition_id;

  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (auth.uid(), 'update_edition', 'edition', p_edition_id, left(btrim(p_title), 120));
end;
$$;

create or replace function public.admin_change_member_role(
  p_edition_id uuid,
  p_user_id uuid,
  p_role public.edition_role
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  perform private.require_superadmin();
  if p_role not in ('editor', 'reader') then
    raise exception 'El rol debe ser editor o lector' using errcode = '22023';
  end if;

  update public.edition_members m
  set role = p_role
  where m.edition_id = p_edition_id
    and m.user_id = p_user_id
    and m.role <> 'owner';
  if not found then
    raise exception 'Miembro no encontrado o no modificable' using errcode = 'P0002';
  end if;

  select coalesce(p.display_name, 'Miembro') || ' → '
         || case p_role when 'editor' then 'Editor' else 'Lector' end
         || ' · ' || e.title
  into v_name
  from public.festival_editions e
  left join public.profiles p on p.id = p_user_id
  where e.id = p_edition_id;

  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (auth.uid(), 'change_role', 'edition', p_edition_id, v_name);
end;
$$;

create or replace function public.admin_remove_member(
  p_edition_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_blockers text[];
  v_label text;
begin
  perform private.require_superadmin();

  if not exists (select 1 from public.edition_members m
                 where m.edition_id = p_edition_id and m.user_id = p_user_id) then
    raise exception 'Miembro no encontrado' using errcode = 'P0002';
  end if;

  v_blockers := private.member_remove_blockers(p_edition_id, p_user_id);
  if cardinality(v_blockers) > 0 then
    raise exception 'No se puede quitar: %', array_to_string(v_blockers, ', ')
      using errcode = '55000';
  end if;

  select coalesce(p.display_name, 'Miembro') || ' · ' || e.title
  into v_label
  from public.festival_editions e
  left join public.profiles p on p.id = p_user_id
  where e.id = p_edition_id;

  delete from public.edition_members
  where edition_id = p_edition_id and user_id = p_user_id;

  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (auth.uid(), 'remove_member', 'edition', p_edition_id, v_label);
end;
$$;

-- 4) Borrar ------------------------------------------------------------------

create or replace function public.admin_delete_edition(p_edition_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_title text;
  v_archived timestamptz;
begin
  perform private.require_superadmin();

  select e.title, e.archived_at into v_title, v_archived
  from public.festival_editions e where e.id = p_edition_id for update;
  if not found then
    raise exception 'Edicion no encontrada' using errcode = 'P0002';
  end if;
  if v_archived is null then
    raise exception 'Solo se pueden eliminar ediciones archivadas' using errcode = '55000';
  end if;
  if exists (select 1 from public.edition_documents d where d.edition_id = p_edition_id) then
    raise exception 'No se puede eliminar: tiene documentos subidos' using errcode = '55000';
  end if;
  if exists (select 1 from public.edition_contributions c where c.edition_id = p_edition_id) then
    raise exception 'No se puede eliminar: tiene pagos con Stripe' using errcode = '55000';
  end if;

  -- Los gastos van antes por sus claves (pagador miembro de la edición).
  delete from public.expenses where edition_id = p_edition_id;
  delete from public.festival_editions where id = p_edition_id;

  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (auth.uid(), 'delete_edition', 'edition', p_edition_id, v_title);
end;
$$;

create or replace function public.admin_delete_user(p_user_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_email text;
  v_blockers text[];
begin
  perform private.require_superadmin();

  if p_user_id = auth.uid() then
    raise exception 'No puedes eliminar tu propia cuenta' using errcode = '22023';
  end if;

  select u.email::text into v_email from auth.users u where u.id = p_user_id;
  if not found then
    raise exception 'Cuenta no encontrada' using errcode = 'P0002';
  end if;

  v_blockers := private.user_delete_blockers(p_user_id);
  if cardinality(v_blockers) > 0 then
    raise exception 'No se puede eliminar: %', array_to_string(v_blockers, ', ')
      using errcode = '55000';
  end if;

  -- En cascada se borran su perfil, sus pertenencias y sus sesiones.
  delete from auth.users where id = p_user_id;

  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (auth.uid(), 'delete_user', 'user', p_user_id, v_email);
end;
$$;

-- 5) Actividad reciente con las acciones nuevas ------------------------------

create or replace function public.admin_recent_activity(p_limit integer default 20)
returns table (kind text, title text, detail text, happened_at timestamptz)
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
    select 'user_confirmed', 'Cuenta confirmada', u.email::text, u.email_confirmed_at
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
             when 'invite_user' then 'Invitación enviada'
             when 'delete_user' then 'Cuenta eliminada'
             when 'archive_edition' then 'Edición archivada por la administración'
             when 'reactivate_edition' then 'Edición reactivada por la administración'
             when 'update_edition' then 'Edición editada por la administración'
             when 'delete_edition' then 'Edición eliminada'
             when 'change_role' then 'Rol cambiado'
             when 'remove_member' then 'Miembro quitado de una edición'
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

-- 6) Permisos ------------------------------------------------------------------

revoke all on function public.admin_edition_detail(uuid) from public, anon;
revoke all on function public.admin_user_detail(uuid) from public, anon;
revoke all on function public.admin_update_edition(uuid, text, text, date, date, text) from public, anon;
revoke all on function public.admin_change_member_role(uuid, uuid, public.edition_role) from public, anon;
revoke all on function public.admin_remove_member(uuid, uuid) from public, anon;
revoke all on function public.admin_delete_edition(uuid) from public, anon;
revoke all on function public.admin_delete_user(uuid) from public, anon;
revoke all on function public.admin_recent_activity(integer) from public, anon;

grant execute on function public.admin_edition_detail(uuid) to authenticated;
grant execute on function public.admin_user_detail(uuid) to authenticated;
grant execute on function public.admin_update_edition(uuid, text, text, date, date, text) to authenticated;
grant execute on function public.admin_change_member_role(uuid, uuid, public.edition_role) to authenticated;
grant execute on function public.admin_remove_member(uuid, uuid) to authenticated;
grant execute on function public.admin_delete_edition(uuid) to authenticated;
grant execute on function public.admin_delete_user(uuid) to authenticated;
grant execute on function public.admin_recent_activity(integer) to authenticated;

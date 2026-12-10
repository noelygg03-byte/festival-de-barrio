-- Panel de superadministración (2): invitaciones por correo y recibos.
--
-- * admin_record_invite: la Edge Function admin-invite-user la llama, con
--   la sesión del superadmin, para dejar constancia de la invitación.
-- * admin_list_payments devuelve también los datos del gasto para poder
--   generar el recibo en PDF desde el panel.

create or replace function public.admin_record_invite(p_user_id uuid, p_email text)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_superadmin();
  insert into private.admin_audit_log (admin_id, action, target_type, target_id, target_label)
  values (auth.uid(), 'invite_user', 'user', p_user_id, left(p_email, 320));
end;
$$;

revoke all on function public.admin_record_invite(uuid, text) from public, anon;
grant execute on function public.admin_record_invite(uuid, text) to authenticated;

drop function if exists public.admin_list_payments();

create function public.admin_list_payments()
returns table (
  id uuid,
  edition_id uuid,
  edition_title text,
  expense_id uuid,
  expense_title text,
  expense_category text,
  expense_date date,
  payer_name text,
  user_id uuid,
  user_name text,
  user_email text,
  share_cents bigint,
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
    c.edition_id,
    e.title,
    c.expense_id,
    x.title,
    x.category,
    x.expense_date,
    payer.display_name,
    c.user_id,
    p.display_name,
    u.email::text,
    (select s.amount_cents::bigint from public.expense_splits s
      where s.expense_id = c.expense_id and s.user_id = c.user_id),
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
  left join public.profiles payer on payer.id = x.paid_by
  left join public.profiles p on p.id = c.user_id
  left join auth.users u on u.id = c.user_id
  order by coalesce(c.paid_at, c.created_at) desc;
end;
$$;

revoke all on function public.admin_list_payments() from public, anon;
grant execute on function public.admin_list_payments() to authenticated;

-- Actividad reciente: también las invitaciones enviadas.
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
             when 'invite_user' then 'Invitación enviada'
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

revoke all on function public.admin_recent_activity(integer) from public, anon;
grant execute on function public.admin_recent_activity(integer) to authenticated;

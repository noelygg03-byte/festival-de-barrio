-- Panel de superadministración: deudas pendientes de pagar.
--
-- Una deuda es la parte de un gasto que le corresponde a una persona que no
-- lo adelantó, menos lo que ya ha pagado con Stripe. No se guarda en ninguna
-- tabla: se calcula igual que begin_edition_contribution (lo que se cobra
-- al pulsar «Pagar con Stripe»).

create or replace function public.admin_list_debts()
returns table (
  edition_id uuid,
  edition_title text,
  edition_archived boolean,
  expense_id uuid,
  expense_title text,
  expense_date date,
  user_id uuid,
  user_name text,
  user_email text,
  user_disabled boolean,
  payer_name text,
  share_cents bigint,
  paid_cents bigint,
  due_cents bigint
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
  select *
  from (
    select
      e.id,
      e.title,
      e.archived_at is not null,
      x.id,
      x.title,
      x.expense_date,
      s.user_id,
      p.display_name,
      u.email::text,
      coalesce(u.banned_until > now(), false),
      payer.display_name,
      s.amount_cents::bigint,
      coalesce((
        select sum(c.amount_cents)
        from public.edition_contributions c
        where c.expense_id = x.id
          and c.user_id = s.user_id
          and c.status = 'paid'
      ), 0)::bigint as paid,
      greatest(
        0,
        s.amount_cents - coalesce((
          select sum(c.amount_cents)
          from public.edition_contributions c
          where c.expense_id = x.id
            and c.user_id = s.user_id
            and c.status = 'paid'
        ), 0)
      )::bigint as due
    from public.expense_splits s
    join public.expenses x on x.id = s.expense_id
    join public.festival_editions e on e.id = x.edition_id
    left join public.profiles p on p.id = s.user_id
    left join public.profiles payer on payer.id = x.paid_by
    left join auth.users u on u.id = s.user_id
    where s.user_id <> x.paid_by
  ) d
  where d.due > 0
  order by d.due desc;
end;
$$;

revoke all on function public.admin_list_debts() from public, anon;
grant execute on function public.admin_list_debts() to authenticated;

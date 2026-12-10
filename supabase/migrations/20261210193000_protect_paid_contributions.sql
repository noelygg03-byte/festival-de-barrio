-- Los pagos completados con Stripe son justificantes de pago: en España hay
-- que conservarlos (Código de Comercio art. 30, Ley General Tributaria
-- art. 66). Antes, borrar un gasto, quitar a un miembro o borrar una cuenta
-- borraba sus pagos en cascada. Ahora la base de datos lo impide en tres
-- capas:
--   1. Un pago con estado 'paid' no se puede borrar ni modificar (bloquea
--      también los borrados en cascada desde gastos, miembros y cuentas).
--   2. En un gasto con pagos no se puede cambiar el importe ni quién lo pagó.
--   3. El reparto de un gasto con pagos no puede dejar a nadie con menos
--      parte de la que ya ha pagado (ni sacarle del reparto).
-- Si un gasto con pagos estaba mal, se corrige con una devolución en Stripe
-- o con un gasto nuevo, nunca borrándolo.

-- 1. Pagos completados: inmutables -------------------------------------
create or replace function private.protect_paid_contribution()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status = 'paid' then
    if tg_op = 'DELETE' then
      raise exception 'No se puede borrar: hay pagos con Stripe registrados y los justificantes de pago se conservan por ley.'
        using errcode = '55000';
    end if;
    raise exception 'No se puede modificar un pago completado con Stripe: los justificantes de pago se conservan por ley.'
      using errcode = '55000';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;

drop trigger if exists edition_contributions_protect_paid on public.edition_contributions;
create trigger edition_contributions_protect_paid
  before update or delete on public.edition_contributions
  for each row execute function private.protect_paid_contribution();

-- 2. Gastos con pagos: importe y pagador fijos ---------------------------
create or replace function private.protect_paid_expense()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (new.amount_cents is distinct from old.amount_cents
      or new.paid_by is distinct from old.paid_by)
     and exists (
       select 1 from public.edition_contributions c
       where c.expense_id = old.id and c.status = 'paid'
     ) then
    raise exception 'No se puede cambiar el importe ni quién lo pagó: este gasto ya tiene pagos con Stripe y los justificantes de pago se conservan por ley.'
      using errcode = '55000';
  end if;
  return new;
end;
$$;

drop trigger if exists expenses_protect_paid on public.expenses;
create trigger expenses_protect_paid
  before update on public.expenses
  for each row execute function private.protect_paid_expense();

-- 3. Reparto de gastos con pagos ------------------------------------------
-- save_edition_expense borra y vuelve a crear el reparto al editar, así que
-- la comprobación se hace al final de la transacción (deferred), cuando el
-- reparto nuevo ya está guardado.
create or replace function private.check_paid_splits()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_expense uuid := coalesce(new.expense_id, old.expense_id);
begin
  if not exists (select 1 from public.expenses x where x.id = v_expense) then
    return null;
  end if;
  if exists (
    select 1
    from (
      select c.user_id, sum(c.amount_cents) as paid
      from public.edition_contributions c
      where c.expense_id = v_expense and c.status = 'paid'
      group by c.user_id
    ) p
    left join public.expense_splits s
      on s.expense_id = v_expense and s.user_id = p.user_id
    where coalesce(s.amount_cents, 0) < p.paid
  ) then
    raise exception 'No se puede cambiar el reparto así: alguien quedaría con menos parte de la que ya ha pagado con Stripe, y los justificantes de pago se conservan por ley.'
      using errcode = '55000';
  end if;
  return null;
end;
$$;

drop trigger if exists expense_splits_check_paid on public.expense_splits;
create constraint trigger expense_splits_check_paid
  after insert or update or delete on public.expense_splits
  deferrable initially deferred
  for each row execute function private.check_paid_splits();

revoke all on function private.protect_paid_contribution() from public, anon, authenticated;
revoke all on function private.protect_paid_expense() from public, anon, authenticated;
revoke all on function private.check_paid_splits() from public, anon, authenticated;

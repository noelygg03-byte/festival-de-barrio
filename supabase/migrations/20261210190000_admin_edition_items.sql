-- Superadministración: listados de solo lectura de una edición (actividades,
-- documentos y gastos) para dar soporte sin ser miembro de ella.
-- De los documentos solo se devuelven los datos, nunca la ruta del archivo:
-- la superadministración no puede descargarlos (privacidad, mínimo necesario).

create or replace function public.admin_edition_items(p_edition_id uuid)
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

  if not exists (select 1 from public.festival_editions e where e.id = p_edition_id) then
    raise exception 'Edicion no encontrada' using errcode = 'P0002';
  end if;

  select jsonb_build_object(
    'activities', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', a.id,
          'title', a.title,
          'date', a.activity_date,
          'start_time', a.start_time,
          'end_time', a.end_time,
          'category', a.category::text,
          'location', a.location,
          'created_by_name', coalesce(p.display_name, u.email)
        ) order by a.activity_date, a.start_time nulls first, a.title)
      from public.activities a
      left join public.profiles p on p.id = a.created_by
      left join auth.users u on u.id = a.created_by
      where a.edition_id = p_edition_id
    ), '[]'::jsonb),
    'documents', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', d.id,
          'title', d.title,
          'mime_type', d.mime_type,
          'size_bytes', d.size_bytes,
          'created_at', d.created_at,
          'created_by_name', coalesce(p.display_name, u.email)
        ) order by d.created_at desc)
      from public.edition_documents d
      left join public.profiles p on p.id = d.created_by
      left join auth.users u on u.id = d.created_by
      where d.edition_id = p_edition_id
    ), '[]'::jsonb),
    'expenses', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', x.id,
          'title', x.title,
          'category', x.category,
          'date', x.expense_date,
          'amount_cents', x.amount_cents,
          'payer_name', coalesce(p.display_name, u.email),
          'split_count', (select count(*) from public.expense_splits s where s.expense_id = x.id),
          'paid_cents', (
            select coalesce(sum(c.amount_cents), 0)
            from public.edition_contributions c
            where c.expense_id = x.id and c.status = 'paid'
          )
        ) order by x.expense_date desc, x.created_at desc)
      from public.expenses x
      left join public.profiles p on p.id = x.paid_by
      left join auth.users u on u.id = x.paid_by
      where x.edition_id = p_edition_id
    ), '[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$$;

revoke all on function public.admin_edition_items(uuid) from public, anon;
grant execute on function public.admin_edition_items(uuid) to authenticated;

-- Pagos con Stripe en directo: Gastos y Balance escuchan los cambios de
-- edition_contributions, como la Agenda escucha los de activities.
-- Solo añade la tabla a la publicación de Realtime; Realtime respeta las
-- políticas RLS que ya existen (solo los miembros de la edición los ven).
do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'edition_contributions'
  ) then
    alter publication supabase_realtime add table public.edition_contributions;
  end if;
end;
$$;

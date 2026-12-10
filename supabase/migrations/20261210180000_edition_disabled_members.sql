-- Miembros de una edición cuya cuenta ha desactivado la superadministración.
--
-- Solo lo puede consultar quien pertenece a esa edición, y solo devuelve los
-- identificadores (nada más de auth.users). La app lo usa para enseñar la
-- etiqueta «Cuenta desactivada» en Equipo y en el balance: la persona sigue
-- en la edición con su nombre y su historial, pero ya no puede entrar.

create or replace function public.edition_disabled_members(p_edition_id uuid)
returns setof uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.is_edition_member(p_edition_id) then
    raise exception 'No perteneces a esta edicion' using errcode = '42501';
  end if;
  return query
  select m.user_id
  from public.edition_members m
  join auth.users u on u.id = m.user_id
  where m.edition_id = p_edition_id
    and u.banned_until > now();
end;
$$;

revoke all on function public.edition_disabled_members(uuid) from public, anon;
grant execute on function public.edition_disabled_members(uuid) to authenticated;

-- Reserva de espacios y equipamiento.
--
-- Una actividad puede reservar un espacio (p. ej. «Sala 1») y varios recursos
-- compartidos (p. ej. «Proyector», «Mesa de sonido»). Postgres impide que el
-- mismo espacio o recurso quede reservado dos veces a la misma hora, también
-- si dos personas lo intentan a la vez (restricciones de exclusión).
--
-- Al cambiar el horario de una actividad se revalidan todas sus reservas en
-- la misma operación: si alguna choca, no cambia nada (ni el horario ni las
-- reservas).
--
-- Solo añade objetos nuevos. Lo único que toca de lo existente es un trigger
-- nuevo en public.activities para mantener las reservas al día.

create extension if not exists btree_gist with schema extensions;

-- Catálogo de espacios y recursos de cada edición -------------------------

create table if not exists public.edition_spaces (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references public.festival_editions (id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 80),
  created_by uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  constraint edition_spaces_id_edition_unique unique (id, edition_id)
);
create unique index if not exists edition_spaces_name_unique
  on public.edition_spaces (edition_id, lower(btrim(name)));

create table if not exists public.edition_resources (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null references public.festival_editions (id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 80),
  created_by uuid not null default auth.uid() references auth.users (id),
  created_at timestamptz not null default now(),
  constraint edition_resources_id_edition_unique unique (id, edition_id)
);
create unique index if not exists edition_resources_name_unique
  on public.edition_resources (edition_id, lower(btrim(name)));

-- Reservas ------------------------------------------------------------------

-- Franja de una actividad. Sin hora de fin no se puede reservar.
create or replace function private.activity_slot(
  p_date date,
  p_start time,
  p_end time
)
returns tsrange
language sql
immutable
set search_path = ''
as $$
  select case
    when p_end is null then null
    else tsrange(p_date + p_start, p_date + p_end, '[)')
  end;
$$;

create table if not exists public.activity_bookings (
  id uuid primary key default gen_random_uuid(),
  edition_id uuid not null,
  activity_id uuid not null references public.activities (id) on delete cascade,
  space_id uuid,
  resource_id uuid,
  -- Copia de la franja de la actividad (la rellena un trigger).
  slot tsrange not null,
  created_at timestamptz not null default now(),
  constraint activity_bookings_one_target
    check ((space_id is null) <> (resource_id is null)),
  constraint activity_bookings_slot_not_empty check (not isempty(slot)),
  constraint activity_bookings_space_fk
    foreign key (space_id, edition_id)
    references public.edition_spaces (id, edition_id) on delete cascade,
  constraint activity_bookings_resource_fk
    foreign key (resource_id, edition_id)
    references public.edition_resources (id, edition_id) on delete cascade,
  -- El corazón de la ampliación: nunca dos reservas solapadas del mismo
  -- espacio o del mismo recurso.
  constraint activity_bookings_space_free
    exclude using gist (space_id with =, slot with &&)
    where (space_id is not null),
  constraint activity_bookings_resource_free
    exclude using gist (resource_id with =, slot with &&)
    where (resource_id is not null)
);

-- Un solo espacio por actividad y cada recurso una vez por actividad.
create unique index if not exists activity_bookings_one_space
  on public.activity_bookings (activity_id) where space_id is not null;
create unique index if not exists activity_bookings_resource_once
  on public.activity_bookings (activity_id, resource_id)
  where resource_id is not null;
create index if not exists activity_bookings_edition_idx
  on public.activity_bookings (edition_id);
create index if not exists activity_bookings_space_idx
  on public.activity_bookings (space_id);
create index if not exists activity_bookings_resource_idx
  on public.activity_bookings (resource_id);

-- La edición y la franja se copian siempre de la actividad: el cliente no
-- puede inventarlas.
create or replace function private.fill_activity_booking()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_activity public.activities%rowtype;
begin
  select * into v_activity from public.activities where id = new.activity_id;
  if not found then
    raise exception 'La actividad no existe.' using errcode = 'P0001';
  end if;
  if v_activity.end_time is null then
    raise exception 'Para reservar un espacio o un recurso, la actividad necesita hora de fin.'
      using errcode = 'P0001';
  end if;
  new.edition_id := v_activity.edition_id;
  new.slot := private.activity_slot(
    v_activity.activity_date, v_activity.start_time, v_activity.end_time
  );
  return new;
end;
$$;

drop trigger if exists activity_bookings_fill on public.activity_bookings;
create trigger activity_bookings_fill
before insert or update on public.activity_bookings
for each row execute function private.fill_activity_booking();

-- Mensaje legible con el primer choque: «El recurso «Proyector» ya está
-- reservado de 10:00 a 12:00 por «Taller de carteles».». Null si no hay.
create or replace function private.booking_conflict_message(
  p_activity_id uuid,
  p_edition_id uuid,
  p_slot tsrange,
  p_space_id uuid,
  p_resource_ids uuid[]
)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select format(
    'El %s «%s» ya está reservado de %s a %s por «%s».',
    case when b.space_id is not null then 'espacio' else 'recurso' end,
    coalesce(s.name, r.name),
    to_char(lower(b.slot), 'HH24:MI'),
    to_char(upper(b.slot), 'HH24:MI'),
    a.title
  )
  from public.activity_bookings b
  join public.activities a on a.id = b.activity_id
  left join public.edition_spaces s on s.id = b.space_id
  left join public.edition_resources r on r.id = b.resource_id
  where b.edition_id = p_edition_id
    and b.activity_id <> coalesce(p_activity_id, '00000000-0000-0000-0000-000000000000'::uuid)
    and b.slot && p_slot
    and (
      (p_space_id is not null and b.space_id = p_space_id)
      or (b.resource_id = any (coalesce(p_resource_ids, '{}'::uuid[])))
    )
  order by lower(b.slot)
  limit 1;
$$;

-- Al cambiar el horario de una actividad (por cualquier camino) se mueven
-- todas sus reservas en la misma operación. Si una choca, falla la
-- actualización entera y la actividad conserva su horario y sus reservas.
create or replace function private.sync_activity_bookings()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_slot tsrange;
  v_space uuid;
  v_resources uuid[];
  v_message text;
begin
  if not exists (
    select 1 from public.activity_bookings where activity_id = new.id
  ) then
    return new;
  end if;
  if new.end_time is null then
    raise exception 'Esta actividad tiene reservas: necesita hora de fin.'
      using errcode = 'P0001';
  end if;

  v_slot := private.activity_slot(new.activity_date, new.start_time, new.end_time);
  select
    max(space_id::text)::uuid,
    array_agg(resource_id) filter (where resource_id is not null)
  into v_space, v_resources
  from public.activity_bookings
  where activity_id = new.id;

  v_message := private.booking_conflict_message(
    new.id, new.edition_id, v_slot, v_space, v_resources
  );
  if v_message is not null then
    raise exception '%', v_message using errcode = 'P0001';
  end if;

  begin
    update public.activity_bookings
    set slot = v_slot
    where activity_id = new.id;
  exception when exclusion_violation then
    raise exception 'Otra actividad acaba de reservar uno de sus espacios o recursos a esa hora.'
      using errcode = 'P0001';
  end;
  return new;
end;
$$;

drop trigger if exists activities_sync_bookings on public.activities;
create trigger activities_sync_bookings
after update of activity_date, start_time, end_time on public.activities
for each row
when (
  old.activity_date is distinct from new.activity_date
  or old.start_time is distinct from new.start_time
  or old.end_time is distinct from new.end_time
)
execute function private.sync_activity_bookings();

-- Guardar una actividad con todas sus reservas en una sola operación ---------

-- Crea (p_activity_id null) o cambia una actividad y deja exactamente las
-- reservas pedidas. Todo o nada: si una reserva choca, no se guarda nada y la
-- actividad conserva su horario y sus reservas anteriores.
-- Se ejecuta con los permisos de quien llama (las políticas RLS de
-- activities y activity_bookings siguen mandando).
create or replace function public.save_activity_with_bookings(
  p_activity_id uuid,
  p_edition_id uuid,
  p_title text,
  p_activity_date date,
  p_start_time time,
  p_end_time time,
  p_category text,
  p_location text,
  p_notes text,
  p_space_id uuid,
  p_resource_ids uuid[]
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id uuid := p_activity_id;
  v_resources uuid[] := array(
    select distinct x from unnest(coalesce(p_resource_ids, '{}'::uuid[])) as x
    where x is not null
  );
  v_wants_bookings boolean;
  v_message text;
begin
  v_wants_bookings := p_space_id is not null or cardinality(v_resources) > 0;
  if v_wants_bookings and p_end_time is null then
    raise exception 'Para reservar un espacio o un recurso, la actividad necesita hora de fin.'
      using errcode = 'P0001';
  end if;

  if v_wants_bookings then
    v_message := private.booking_conflict_message(
      v_id,
      p_edition_id,
      private.activity_slot(p_activity_date, p_start_time, p_end_time),
      p_space_id,
      v_resources
    );
    if v_message is not null then
      raise exception '%', v_message using errcode = 'P0001';
    end if;
  end if;

  if v_id is not null then
    -- Primero se sueltan las reservas antiguas, para que el nuevo horario
    -- solo se compare con las que se van a quedar.
    delete from public.activity_bookings where activity_id = v_id;

    update public.activities
    set title = p_title,
        activity_date = p_activity_date,
        start_time = p_start_time,
        end_time = p_end_time,
        category = p_category::public.activity_category,
        location = p_location,
        notes = p_notes
    where id = v_id and edition_id = p_edition_id;
    if not found then
      raise exception 'La actividad no se actualizó: puede que ya no exista o no tengas permiso para modificarla.'
        using errcode = 'P0001';
    end if;
  else
    insert into public.activities (
      edition_id, created_by, title, activity_date, start_time, end_time,
      category, location, notes
    )
    values (
      p_edition_id, (select auth.uid()), p_title, p_activity_date,
      p_start_time, p_end_time, p_category::public.activity_category,
      p_location, p_notes
    )
    returning id into v_id;
  end if;

  begin
    if p_space_id is not null then
      insert into public.activity_bookings (edition_id, activity_id, space_id, slot)
      values (p_edition_id, v_id, p_space_id, 'empty');
    end if;
    insert into public.activity_bookings (edition_id, activity_id, resource_id, slot)
    select p_edition_id, v_id, r, 'empty'
    from unnest(v_resources) as r;
  exception
    when exclusion_violation then
      -- Dos personas a la vez: Postgres solo deja pasar a una.
      raise exception 'Otra actividad acaba de reservar uno de esos espacios o recursos a esa hora. Elige otro o cambia el horario.'
        using errcode = 'P0001';
    when foreign_key_violation then
      raise exception 'El espacio o el recurso elegido ya no existe en esta edición.'
        using errcode = 'P0001';
  end;

  return v_id;
end;
$$;

revoke all on function public.save_activity_with_bookings(
  uuid, uuid, text, date, time, time, text, text, text, uuid, uuid[]
) from public, anon;
grant execute on function public.save_activity_with_bookings(
  uuid, uuid, text, date, time, time, text, text, text, uuid, uuid[]
) to authenticated;

revoke all on function private.activity_slot(date, time, time) from public, anon;
revoke all on function private.booking_conflict_message(uuid, uuid, tsrange, uuid, uuid[]) from public, anon;
revoke all on function private.fill_activity_booking() from public, anon;
revoke all on function private.sync_activity_bookings() from public, anon;
grant execute on function private.activity_slot(date, time, time) to authenticated;
grant execute on function private.booking_conflict_message(uuid, uuid, tsrange, uuid, uuid[]) to authenticated;

-- Permisos (RLS) ------------------------------------------------------------

-- Gestionar las reservas de una actividad: la propietaria, o la editora que
-- creó la actividad (igual que editar la actividad).
create or replace function private.can_manage_activity(p_activity_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.activities a
    where a.id = p_activity_id
      and private.edition_is_active(a.edition_id)
      and (
        private.has_edition_role(a.edition_id, array['owner']::public.edition_role[])
        or (
          a.created_by = (select auth.uid())
          and private.has_edition_role(a.edition_id, array['editor']::public.edition_role[])
        )
      )
  );
$$;
revoke all on function private.can_manage_activity(uuid) from public, anon;
grant execute on function private.can_manage_activity(uuid) to authenticated;

alter table public.edition_spaces enable row level security;
alter table public.edition_resources enable row level security;
alter table public.activity_bookings enable row level security;

revoke all on public.edition_spaces, public.edition_resources, public.activity_bookings from anon;

-- En este proyecto las tablas nuevas no dan permisos por defecto: se dan a
-- mano, como en activities. Las políticas RLS de abajo deciden qué filas.
-- Las reservas no se actualizan desde la app (solo el trigger mueve su franja).
grant select, insert, delete on public.edition_spaces to authenticated;
grant select, insert, delete on public.edition_resources to authenticated;
grant select, insert, delete on public.activity_bookings to authenticated;

drop policy if exists edition_spaces_select_member on public.edition_spaces;
create policy edition_spaces_select_member on public.edition_spaces
for select to authenticated
using (private.is_edition_member(edition_id));

drop policy if exists edition_spaces_write_editor on public.edition_spaces;
create policy edition_spaces_write_editor on public.edition_spaces
for all to authenticated
using (
  private.edition_is_active(edition_id)
  and private.has_edition_role(edition_id, array['owner', 'editor']::public.edition_role[])
)
with check (
  private.edition_is_active(edition_id)
  and private.has_edition_role(edition_id, array['owner', 'editor']::public.edition_role[])
);

drop policy if exists edition_resources_select_member on public.edition_resources;
create policy edition_resources_select_member on public.edition_resources
for select to authenticated
using (private.is_edition_member(edition_id));

drop policy if exists edition_resources_write_editor on public.edition_resources;
create policy edition_resources_write_editor on public.edition_resources
for all to authenticated
using (
  private.edition_is_active(edition_id)
  and private.has_edition_role(edition_id, array['owner', 'editor']::public.edition_role[])
)
with check (
  private.edition_is_active(edition_id)
  and private.has_edition_role(edition_id, array['owner', 'editor']::public.edition_role[])
);

drop policy if exists activity_bookings_select_member on public.activity_bookings;
create policy activity_bookings_select_member on public.activity_bookings
for select to authenticated
using (private.is_edition_member(edition_id));

drop policy if exists activity_bookings_write_manager on public.activity_bookings;
create policy activity_bookings_write_manager on public.activity_bookings
for all to authenticated
using (private.can_manage_activity(activity_id))
with check (private.can_manage_activity(activity_id));

-- En directo: la Agenda se actualiza cuando cambian las reservas.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'activity_bookings'
  ) then
    alter publication supabase_realtime add table public.activity_bookings;
  end if;
end;
$$;

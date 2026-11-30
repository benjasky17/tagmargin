-- TagMargin: inventario compartido. Ejecutar una vez en Supabase → SQL Editor,
-- DESPUÉS de crear los usuarios del equipo en Authentication → Users.

-- Quién puede ver y editar el inventario: solo los correos de esta lista.
create table public.equipo (email text primary key);
alter table public.equipo enable row level security; -- sin políticas: nadie la lee por la API
insert into public.equipo select email from auth.users; -- los usuarios que ya creaste

create function public.es_equipo() returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.equipo where email = auth.jwt() ->> 'email') $$;

-- Una fila por prenda. "datos" lleva todos los campos; la foto va aparte para no bajarla en cada sincronización.
create table public.prendas (
  id text primary key,
  datos jsonb not null,
  foto text,
  actualizado timestamptz not null default now()
);
alter table public.prendas enable row level security;
create policy "solo el equipo" on public.prendas for all to authenticated
  using (public.es_equipo()) with check (public.es_equipo());
grant select, insert, update, delete on public.prendas to authenticated;

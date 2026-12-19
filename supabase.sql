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

-- ===== Parte 2 (30/11/2026): foto de etiqueta y catálogo público para clientes =====
alter table public.prendas add column etiqueta text; -- foto de la etiqueta, solo equipo

-- Las prendas escaneadas guardaban la etiqueta como foto principal: se mueve para que no salga en el catálogo.
update public.prendas set etiqueta = foto, foto = null, datos = datos || '{"fv":1}' where id not like 'marquitas-%' and foto is not null;

-- Catálogo público: solo prendas disponibles y solo datos de venta. Nunca costos ni foto de etiqueta.
create function public.catalogo() returns table (id text, codigo text, marca text, tipo text, talla text, genero text, color text, venta numeric, original numeric)
language sql stable security definer set search_path = '' as $$
  select p.id, p.datos->>'codigo', p.datos->>'marca', p.datos->>'tipo', p.datos->>'talla', p.datos->>'genero', p.datos->>'color',
         (p.datos->>'venta')::numeric, (p.datos->>'original')::numeric
  from public.prendas p where p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') $$;

create function public.catalogo_fotos(ids text[]) returns table (id text, foto text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.foto from public.prendas p
  where p.id = any(ids) and p.foto is not null and p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') $$;

grant execute on function public.catalogo(), public.catalogo_fotos(text[]) to anon, authenticated;

-- ===== Parte 3 (30/11/2026): equipo con nombre y WhatsApp, y catálogo con tienda/bodega =====
alter table public.equipo add column nombre text, add column whatsapp text;
create policy "el equipo se ve" on public.equipo for select to authenticated using (public.es_equipo());
create policy "cada uno edita lo suyo" on public.equipo for update to authenticated
  using (email = auth.jwt() ->> 'email') with check (email = auth.jwt() ->> 'email');
grant select on public.equipo to authenticated;
grant update (nombre, whatsapp) on public.equipo to authenticated; -- nadie cambia correos por la API

drop function public.catalogo();
create function public.catalogo() returns table (id text, codigo text, marca text, tipo text, talla text, genero text, color text, venta numeric, original numeric, tienda boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.datos->>'codigo', p.datos->>'marca', p.datos->>'tipo', p.datos->>'talla', p.datos->>'genero', p.datos->>'color',
         (p.datos->>'venta')::numeric, (p.datos->>'original')::numeric, p.datos->>'estado' = 'En puesto'
  from public.prendas p where p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') $$;
grant execute on function public.catalogo() to anon, authenticated;

-- ===== Parte 4 (30/11/2026): prendas ocultas del catálogo público =====
create or replace function public.catalogo() returns table (id text, codigo text, marca text, tipo text, talla text, genero text, color text, venta numeric, original numeric, tienda boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.datos->>'codigo', p.datos->>'marca', p.datos->>'tipo', p.datos->>'talla', p.datos->>'genero', p.datos->>'color',
         (p.datos->>'venta')::numeric, (p.datos->>'original')::numeric, p.datos->>'estado' = 'En puesto'
  from public.prendas p where p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') and p.datos->>'oculto' is distinct from 'true' $$;

create or replace function public.catalogo_fotos(ids text[]) returns table (id text, foto text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.foto from public.prendas p
  where p.id = any(ids) and p.foto is not null and p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') and p.datos->>'oculto' is distinct from 'true' $$;

-- ===== Parte 5 (03/12/2026): segunda foto de la prenda (foto oficial de la marca) =====
alter table public.prendas add column foto2 text;

drop function public.catalogo_fotos(text[]);
create function public.catalogo_fotos(ids text[]) returns table (id text, foto text, foto2 text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.foto, p.foto2 from public.prendas p
  where p.id = any(ids) and (p.foto is not null or p.foto2 is not null) and p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') and p.datos->>'oculto' is distinct from 'true' $$;
grant execute on function public.catalogo_fotos(text[]) to anon, authenticated;

-- ===== Parte 6 (03/12/2026): varias fotos propias por prenda; el catálogo muestra todas, también la etiqueta =====
alter table public.prendas add column extras jsonb not null default '[]';

drop function public.catalogo_fotos(text[]);
create function public.catalogo_fotos(ids text[]) returns table (id text, foto text, foto2 text, fotos jsonb)
language sql stable security definer set search_path = '' as $$
  select p.id, p.foto, p.foto2,
         to_jsonb(array_remove(array[p.foto], null)) || p.extras || to_jsonb(array_remove(array[p.foto2, p.etiqueta], null))
  from public.prendas p
  where p.id = any(ids) and p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') and p.datos->>'oculto' is distinct from 'true' $$;
grant execute on function public.catalogo_fotos(text[]) to anon, authenticated;

-- ===== Parte 7 (03/12/2026): la etiqueta vuelve a ser privada; no sale en el catálogo =====
create or replace function public.catalogo_fotos(ids text[]) returns table (id text, foto text, foto2 text, fotos jsonb)
language sql stable security definer set search_path = '' as $$
  select p.id, p.foto, p.foto2,
         to_jsonb(array_remove(array[p.foto], null)) || p.extras || to_jsonb(array_remove(array[p.foto2], null))
  from public.prendas p
  where p.id = any(ids) and p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') and p.datos->>'oculto' is distinct from 'true' $$;

-- ===== Parte 8 (03/12/2026): enlace a la página oficial de la prenda en el catálogo =====
drop function public.catalogo();
create function public.catalogo() returns table (id text, codigo text, marca text, tipo text, talla text, genero text, color text, venta numeric, original numeric, tienda boolean, enlace text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.datos->>'codigo', p.datos->>'marca', p.datos->>'tipo', p.datos->>'talla', p.datos->>'genero', p.datos->>'color',
         (p.datos->>'venta')::numeric, (p.datos->>'original')::numeric, p.datos->>'estado' = 'En puesto', p.datos->>'enlace'
  from public.prendas p where p.datos->>'estado' in ('En stock', 'Solicitada', 'En puesto') and p.datos->>'oculto' is distinct from 'true' $$;
grant execute on function public.catalogo() to anon, authenticated;

-- ===== Parte 9 (19/12/2026): contactos del catálogo por WhatsApp, escritos en Ajustes =====
-- Ajustes compartidos del equipo (clave → valor). "contactos_catalogo": [{"nombre": "...", "whatsapp": "569..."}], hasta 3.
create table public.ajustes (clave text primary key, valor jsonb);
alter table public.ajustes enable row level security;
create policy "el equipo lee y cambia los ajustes" on public.ajustes for all to authenticated
  using (public.es_equipo()) with check (public.es_equipo());
grant select, insert, update on public.ajustes to authenticated;

-- El catálogo público recibe solo nombre y WhatsApp de cada contacto; el cliente elige a quién escribirle.
create function public.catalogo_contactos() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('nombre', c->>'nombre', 'whatsapp', c->>'whatsapp') order by n), '[]'::jsonb)
  from public.ajustes a, jsonb_array_elements(a.valor) with ordinality as x(c, n)
  where a.clave = 'contactos_catalogo' and jsonb_typeof(a.valor) = 'array' and coalesce(c->>'whatsapp', '') <> '' $$;
grant execute on function public.catalogo_contactos() to anon, authenticated;

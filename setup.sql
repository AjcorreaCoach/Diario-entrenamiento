-- Diario de entrenamiento AJ Correa Coach: base de datos
-- Pega todo esto en Supabase > SQL Editor > New query y pulsa Run. Solo una vez.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  name text,
  role text not null default 'athlete' check (role in ('coach','athlete')),
  created_at timestamptz not null default now()
);

create table if not exists public.docs (
  user_id uuid not null references auth.users(id) on delete cascade,
  col text not null,
  id text not null,
  data jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, col, id)
);

-- El primer usuario que se registra es el coach; los siguientes, atletas.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, name, role)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'name', split_part(new.email,'@',1)),
          case when exists (select 1 from public.profiles where role = 'coach') then 'athlete' else 'coach' end);
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.is_coach() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'coach');
$$;

alter table public.profiles enable row level security;
alter table public.docs enable row level security;

drop policy if exists "perfil propio o coach" on public.profiles;
create policy "perfil propio o coach" on public.profiles for select
  using (id = auth.uid() or public.is_coach());
drop policy if exists "editar nombre propio" on public.profiles;
create policy "editar nombre propio" on public.profiles for update
  using (id = auth.uid() or public.is_coach())
  with check (id = auth.uid() or public.is_coach());

drop policy if exists "datos propios o coach" on public.docs;
create policy "datos propios o coach" on public.docs for all
  using (user_id = auth.uid() or public.is_coach())
  with check (user_id = auth.uid() or public.is_coach());

-- Un atleta no puede ascenderse a coach.
create or replace function public.keep_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role <> old.role and not public.is_coach() then new.role := old.role; end if;
  return new;
end $$;
drop trigger if exists profiles_keep_role on public.profiles;
create trigger profiles_keep_role before update on public.profiles
  for each row execute function public.keep_role();

-- Cuentas creadas antes de ejecutar este script: crea su perfil (el más antiguo, coach).
insert into public.profiles (id, email, name, role)
select u.id, u.email, coalesce(u.raw_user_meta_data->>'name', split_part(u.email,'@',1)),
       case when row_number() over (order by u.created_at) = 1
             and not exists (select 1 from public.profiles where role='coach') then 'coach' else 'athlete' end
from auth.users u
where not exists (select 1 from public.profiles p where p.id = u.id);

-- Permisos de acceso para usuarios con sesión iniciada (las reglas RLS de arriba siguen limitando qué filas ve cada uno).
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.docs to authenticated;
grant select, update on public.profiles to authenticated;
grant execute on function public.is_coach() to authenticated;

-- Privacidad: cada atleta elige si su coach puede ver sus datos.
alter table public.profiles add column if not exists share boolean not null default true;
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, name, role, share)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'name', split_part(new.email,'@',1)),
          case when exists (select 1 from public.profiles where role = 'coach') then 'athlete' else 'coach' end,
          coalesce((new.raw_user_meta_data->>'share')::boolean, true));
  return new;
end $$;
create or replace function public.coach_can_see(uid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_coach() and exists (select 1 from public.profiles where id = uid and share);
$$;
grant execute on function public.coach_can_see(uuid) to authenticated;
drop policy if exists "datos propios o coach" on public.docs;
create policy "datos propios o coach" on public.docs for all
  using (user_id = auth.uid() or public.coach_can_see(user_id))
  with check (user_id = auth.uid() or public.coach_can_see(user_id));
-- Solo la propia persona puede cambiar si comparte; el rol solo lo cambia el coach.
create or replace function public.keep_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role <> old.role and not public.is_coach() then new.role := old.role; end if;
  if new.share <> old.share and auth.uid() <> new.id then new.share := old.share; end if;
  return new;
end $$;

-- Fotos de progreso: almacén privado (bucket "progreso"). Cada persona guarda sus fotos en una carpeta con su id;
-- solo ella y su coach pueden verlas. Se puede ejecutar más de una vez sin problema.
alter table public.profiles add column if not exists share boolean not null default true;
create or replace function public.coach_can_see(uid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_coach() and exists (select 1 from public.profiles where id = uid and share);
$$;
grant execute on function public.coach_can_see(uuid) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('progreso', 'progreso', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg','image/png','image/webp'];

create or replace function public.can_see_photo(path text) returns boolean
language sql stable security definer set search_path = public as $$
  select case when split_part(path, '/', 1) ~ '^[0-9a-f-]{36}$'
    then split_part(path, '/', 1)::uuid = auth.uid() or public.coach_can_see(split_part(path, '/', 1)::uuid)
    else false end;
$$;
grant execute on function public.can_see_photo(text) to authenticated;

drop policy if exists "fotos progreso: ver" on storage.objects;
create policy "fotos progreso: ver" on storage.objects for select to authenticated
  using (bucket_id = 'progreso' and public.can_see_photo(name));
drop policy if exists "fotos progreso: subir" on storage.objects;
create policy "fotos progreso: subir" on storage.objects for insert to authenticated
  with check (bucket_id = 'progreso' and public.can_see_photo(name));
drop policy if exists "fotos progreso: cambiar" on storage.objects;
create policy "fotos progreso: cambiar" on storage.objects for update to authenticated
  using (bucket_id = 'progreso' and public.can_see_photo(name));
drop policy if exists "fotos progreso: borrar" on storage.objects;
create policy "fotos progreso: borrar" on storage.objects for delete to authenticated
  using (bucket_id = 'progreso' and public.can_see_photo(name));

create table if not exists public.messages (
  id bigint generated always as identity primary key,
  athlete_id uuid references auth.users(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  sender_name text,
  body text not null check (length(body) between 1 and 4000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index if not exists messages_athlete_idx on public.messages (athlete_id, created_at);

alter table public.messages enable row level security;
drop policy if exists "chat: ver" on public.messages;
create policy "chat: ver" on public.messages for select to authenticated
  using (athlete_id is null or athlete_id = auth.uid() or public.is_coach());
drop policy if exists "chat: enviar" on public.messages;
create policy "chat: enviar" on public.messages for insert to authenticated
  with check (sender_id = auth.uid() and (athlete_id is null or athlete_id = auth.uid() or public.is_coach()));
drop policy if exists "chat: marcar leido" on public.messages;
create policy "chat: marcar leido" on public.messages for update to authenticated
  using (athlete_id is not null and (athlete_id = auth.uid() or public.is_coach()) and sender_id <> auth.uid())
  with check (athlete_id = auth.uid() or public.is_coach());

drop policy if exists "chat: borrar (coach)" on public.messages;
create policy "chat: borrar (coach)" on public.messages for delete to authenticated
  using (public.is_coach());

-- El nombre de quien escribe lo pone la base de datos (nadie puede hacerse pasar por otro).
create or replace function public.messages_set_name() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.sender_name := (select coalesce(nullif(name,''), split_part(email,'@',1)) from public.profiles where id = new.sender_id);
  new.created_at := now(); new.read_at := null;
  return new;
end $$;
drop trigger if exists messages_set_name on public.messages;
create trigger messages_set_name before insert on public.messages
  for each row execute function public.messages_set_name();

grant select, insert, delete on public.messages to authenticated;
grant update (read_at) on public.messages to authenticated;

-- Mensajes en directo
do $$ begin
  alter publication supabase_realtime add table public.messages;
exception when duplicate_object then null; end $$;

-- Avisos en el móvil: cada dispositivo que activa los avisos guarda aquí su "dirección".
create table if not exists public.push_subs (
  endpoint text primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  sub jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.push_subs enable row level security;
drop policy if exists "avisos: propios" on public.push_subs;
create policy "avisos: propios" on public.push_subs for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant select, insert, update, delete on public.push_subs to authenticated;

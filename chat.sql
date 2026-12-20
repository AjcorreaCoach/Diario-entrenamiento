-- Chat: privado coach <-> cada atleta, y grupo general (athlete_id vacío). Pega esto en Supabase > SQL Editor > New query y pulsa Run. Solo una vez.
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

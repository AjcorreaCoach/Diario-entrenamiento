-- Dudas: preguntas generales con respuestas que ven el coach y todos sus clientes.
-- Pega TODO esto en Supabase > SQL Editor > New query y pulsa Run. Se puede ejecutar más de una vez.
-- No borra ni cambia datos de nadie. Hasta que se ejecuta, la pestaña Dudas no aparece en la app.

-- Entra quien tiene acceso a la app. Si acceso.sql no está instalado, entra cualquiera con cuenta (como en el grupo del chat).
create or replace function public.forum_ok() returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then return false; end if;
  if to_regprocedure('public.my_access()') is null then return true; end if;
  return public.my_access() = 'ok';
end $$;
revoke execute on function public.forum_ok() from public, anon;
grant execute on function public.forum_ok() to authenticated;

-- Ajustes del coach: si los clientes pueden preguntar (open) y si pueden responder (reply).
create table if not exists public.forum_cfg (
  id boolean primary key default true check (id),
  open boolean not null default true,
  reply boolean not null default true
);
insert into public.forum_cfg (id) values (true) on conflict do nothing;
alter table public.forum_cfg enable row level security;
drop policy if exists "dudas ajuste: ver" on public.forum_cfg;
create policy "dudas ajuste: ver" on public.forum_cfg for select to authenticated using ((select public.forum_ok()));
drop policy if exists "dudas ajuste: coach" on public.forum_cfg;
create policy "dudas ajuste: coach" on public.forum_cfg for update to authenticated
  using (public.is_coach()) with check (public.is_coach());
revoke all on public.forum_cfg from anon, authenticated;
grant select, update (open, reply) on public.forum_cfg to authenticated;

-- Preguntas (parent_id vacío) y respuestas (parent_id = la pregunta). answer_id = la respuesta que la resuelve.
create table if not exists public.forum_posts (
  id bigint generated always as identity primary key,
  parent_id bigint references public.forum_posts(id) on delete cascade,
  author_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  author_name text,
  by_coach boolean not null default false,
  cat text check (cat in ('entreno','dieta','sup','descanso','app','otros')),
  title text check (length(title) between 1 and 120),
  body text not null check (length(body) between 1 and 4000),
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  pinned boolean not null default false,
  answer_id bigint references public.forum_posts(id) on delete set null,
  likes integer not null default 0,
  replies integer not null default 0,
  coach_re boolean not null default false,
  last_at timestamptz not null default now(),
  last_by uuid,
  check (parent_id is not null or (title is not null and cat is not null))
);
create index if not exists forum_posts_parent_idx on public.forum_posts (parent_id, id);
create index if not exists forum_posts_last_idx on public.forum_posts (pinned desc, last_at desc) where parent_id is null;

create table if not exists public.forum_likes (
  post_id bigint not null references public.forum_posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  primary key (post_id, user_id)
);

-- El nombre, la fecha y los contadores los pone la base de datos (nadie puede hacerse pasar por otro).
create or replace function public.forum_posts_new() returns trigger
language plpgsql security definer set search_path = public as $$
declare t record;
begin
  select coalesce(nullif(trim(name), ''), split_part(email, '@', 1)), role = 'coach'
    into new.author_name, new.by_coach from public.profiles where id = new.author_id;
  new.by_coach := coalesce(new.by_coach, false);
  if new.parent_id is not null then
    select parent_id into t from public.forum_posts where id = new.parent_id;
    if not found or t.parent_id is not null then raise exception 'Esa pregunta ya no existe'; end if;
    new.title := null; new.cat := null;
  end if;
  new.created_at := now(); new.edited_at := null; new.last_at := now(); new.last_by := new.author_id;
  new.likes := 0; new.replies := 0; new.coach_re := false; new.pinned := false; new.answer_id := null;
  return new;
end $$;
drop trigger if exists forum_posts_new on public.forum_posts;
create trigger forum_posts_new before insert on public.forum_posts
  for each row execute function public.forum_posts_new();

-- El texto solo lo cambia su autor. Fijar, solo el coach. Marcar la respuesta buena, el coach o quien preguntó.
create or replace function public.forum_posts_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is distinct from old.author_id then new.title := old.title; new.body := old.body; end if;
  if not public.is_coach() then new.pinned := old.pinned; end if;
  if new.answer_id is distinct from old.answer_id then
    if new.answer_id is null then
      -- Se permite siempre que la respuesta se haya borrado (lo hace la propia base de datos).
      if not (public.is_coach() or auth.uid() is not distinct from old.author_id)
         and exists (select 1 from public.forum_posts where id = old.answer_id) then new.answer_id := old.answer_id; end if;
    elsif not (public.is_coach() or auth.uid() is not distinct from old.author_id)
       or not exists (select 1 from public.forum_posts where id = new.answer_id and parent_id = old.id) then new.answer_id := old.answer_id;
    end if;
  end if;
  if new.title is distinct from old.title or new.body <> old.body then new.edited_at := now(); end if;
  return new;
end $$;
drop trigger if exists forum_posts_guard on public.forum_posts;
create trigger forum_posts_guard before update on public.forum_posts
  for each row execute function public.forum_posts_guard();

create or replace function public.forum_posts_count() returns trigger
language plpgsql security definer set search_path = public as $$
declare p bigint := coalesce(new.parent_id, old.parent_id);
begin
  if p is null then return null; end if;
  -- Bloquea la pregunta para que dos respuestas a la vez se cuenten bien.
  perform 1 from public.forum_posts where id = p for update;
  update public.forum_posts t set
    replies = (select count(*) from public.forum_posts r where r.parent_id = p),
    coach_re = exists (select 1 from public.forum_posts r where r.parent_id = p and r.by_coach),
    last_at = coalesce((select max(r.created_at) from public.forum_posts r where r.parent_id = p), t.created_at),
    last_by = coalesce((select r.author_id from public.forum_posts r where r.parent_id = p order by r.id desc limit 1), t.author_id)
  where t.id = p;
  return null;
end $$;
drop trigger if exists forum_posts_count on public.forum_posts;
create trigger forum_posts_count after insert or delete on public.forum_posts
  for each row execute function public.forum_posts_count();

create or replace function public.forum_likes_count() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then update public.forum_posts set likes = likes + 1 where id = new.post_id;
  else update public.forum_posts set likes = greatest(likes - 1, 0) where id = old.post_id; end if;
  return null;
end $$;
drop trigger if exists forum_likes_count on public.forum_likes;
create trigger forum_likes_count after insert or delete on public.forum_likes
  for each row execute function public.forum_likes_count();
revoke execute on function public.forum_posts_new(), public.forum_posts_guard(), public.forum_posts_count(), public.forum_likes_count() from public, anon, authenticated;

alter table public.forum_posts enable row level security;
drop policy if exists "dudas: ver" on public.forum_posts;
create policy "dudas: ver" on public.forum_posts for select to authenticated using ((select public.forum_ok()));
drop policy if exists "dudas: escribir" on public.forum_posts;
create policy "dudas: escribir" on public.forum_posts for insert to authenticated
  with check (author_id = (select auth.uid()) and (select public.forum_ok())
    and (public.is_coach() or (select case when parent_id is null then c.open else c.reply end from public.forum_cfg c)));
drop policy if exists "dudas: cambiar" on public.forum_posts;
create policy "dudas: cambiar" on public.forum_posts for update to authenticated
  using ((select public.forum_ok()) and (author_id = (select auth.uid()) or public.is_coach()))
  with check ((select public.forum_ok()) and (author_id = (select auth.uid()) or public.is_coach()));
-- El coach borra lo que quiera. Cada uno, lo suyo, salvo una pregunta que ya tenga respuestas de otros.
drop policy if exists "dudas: borrar" on public.forum_posts;
create policy "dudas: borrar" on public.forum_posts for delete to authenticated
  using ((select public.forum_ok()) and (public.is_coach() or (author_id = (select auth.uid()) and (parent_id is not null or replies = 0))));
revoke all on public.forum_posts from anon, authenticated;
grant select, delete, insert (parent_id, cat, title, body), update (cat, title, body, pinned, answer_id) on public.forum_posts to authenticated;

-- Cada uno solo ve sus propios «me sirve»; de los demás se ve el total.
alter table public.forum_likes enable row level security;
drop policy if exists "me sirve: propios" on public.forum_likes;
create policy "me sirve: propios" on public.forum_likes for all to authenticated
  using (user_id = (select auth.uid()) and (select public.forum_ok()))
  with check (user_id = (select auth.uid()) and (select public.forum_ok()));
revoke all on public.forum_likes from anon, authenticated;
grant select, delete, insert (post_id) on public.forum_likes to authenticated;

-- En directo
do $$ begin
  alter publication supabase_realtime add table public.forum_posts;
exception when duplicate_object then null; end $$;

-- Mensajes programados a varios clientes, y fotos y audios en el chat.
-- Pega TODO esto en Supabase > SQL Editor > New query y pulsa Run. Se puede ejecutar más de una vez.
-- Necesita que el chat ya esté instalado (chat.sql). No borra ni cambia datos de nadie.
create extension if not exists pg_cron;
create extension if not exists pg_net;

-- 1. Fotos y audios: el mensaje guarda dónde está el archivo, y el archivo va a un almacén privado.
alter table public.messages add column if not exists att jsonb;
create index if not exists messages_att_idx on public.messages ((att->>'p')) where att is not null;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat', 'chat', false, 5242880, array['image/jpeg','audio/mp4','audio/webm','audio/ogg'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- Cada persona sube a su carpeta. Un archivo lo abre quien lo envió y quien puede ver el mensaje donde está.
drop policy if exists "chat archivos: ver" on storage.objects;
create policy "chat archivos: ver" on storage.objects for select to authenticated
  using (bucket_id = 'chat' and (split_part(name, '/', 1) = (select auth.uid())::text
         or exists (select 1 from public.messages m where m.att->>'p' = objects.name
                    and m.sender_id::text = split_part(objects.name, '/', 1))));
drop policy if exists "chat archivos: subir" on storage.objects;
create policy "chat archivos: subir" on storage.objects for insert to authenticated
  with check (bucket_id = 'chat' and split_part(name, '/', 1) = (select auth.uid())::text);
drop policy if exists "chat archivos: borrar" on storage.objects;
create policy "chat archivos: borrar" on storage.objects for delete to authenticated
  using (bucket_id = 'chat' and (split_part(name, '/', 1) = (select auth.uid())::text or public.is_coach()));

-- 2. Mensajes programados: solo los ve y los toca el coach.
create table if not exists public.msg_prog (
  id bigint generated always as identity primary key,
  coach_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  athletes uuid[] not null check (cardinality(athletes) between 1 and 500),
  body text not null check (length(body) between 1 and 3900),
  at timestamptz not null,
  weekly boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.msg_prog enable row level security;
drop policy if exists "programados: coach" on public.msg_prog;
create policy "programados: coach" on public.msg_prog for all to authenticated
  using (coach_id = auth.uid() and public.is_coach()) with check (coach_id = auth.uid() and public.is_coach());
revoke all on public.msg_prog from anon, authenticated;
grant select, insert, delete on public.msg_prog to authenticated;

-- Mensajes que ha escrito la base de datos y aún no han sonado en el móvil.
create table if not exists public.auto_push (
  message_id bigint primary key references public.messages(id) on delete cascade,
  created_at timestamptz not null default now(),
  pushed_at timestamptz
);
alter table public.auto_push enable row level security;
revoke all on public.auto_push from anon, authenticated;
grant select, update on public.auto_push to service_role;

create or replace function public.msg_prog_enviar() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; a record; mid bigint; n integer := 0; sig timestamptz;
begin
  for r in select * from public.msg_prog where at <= now() order by at for update skip locked loop
    for a in select p.id, coalesce(nullif(trim(p.name), ''), split_part(p.email, '@', 1)) as nombre
      from public.profiles p where p.id = any(r.athletes) and p.role = 'athlete' loop
      begin
        insert into public.messages (athlete_id, sender_id, body)
        values (a.id, r.coach_id, regexp_replace(r.body, '\{nombre\}', replace(split_part(a.nombre, ' ', 1), '\', '\\'), 'gi'))
        returning id into mid;
        insert into public.auto_push (message_id) values (mid);
        n := n + 1;
      exception when others then raise warning 'mensaje programado % para %: %', r.id, a.id, sqlerrm;
      end;
    end loop;
    if r.weekly then
      -- Misma hora de reloj en España, también cuando cambia la hora.
      sig := r.at;
      while sig <= now() loop sig := ((sig at time zone 'Europe/Madrid') + interval '7 days') at time zone 'Europe/Madrid'; end loop;
      update public.msg_prog set at = sig where id = r.id;
    else delete from public.msg_prog where id = r.id;
    end if;
  end loop;
  delete from public.auto_push where created_at < now() - interval '2 days';
  return n;
end $$;
revoke execute on function public.msg_prog_enviar() from public, anon, authenticated;

-- Aviso en el móvil: pide a la función chat-push que avise de esos mensajes.
create or replace function public.msg_prog_push() returns void
language plpgsql security definer set search_path = public as $$
declare r record; f text;
begin
  for r in select message_id from public.auto_push where pushed_at is null and created_at > now() - interval '30 minutes' loop
    foreach f in array array['chat-push','Chat-push'] loop
      perform net.http_post(url := 'https://hbwhovzkgupgtgvfzred.supabase.co/functions/v1/' || f,
        headers := '{"Content-Type":"application/json"}'::jsonb, body := jsonb_build_object('id', r.message_id));
    end loop;
  end loop;
end $$;
revoke execute on function public.msg_prog_push() from public, anon, authenticated;

-- Mira cada 5 minutos si toca enviar alguno, y un minuto después avisa a los móviles.
select cron.schedule('msg-prog-enviar', '*/5 * * * *', 'select public.msg_prog_enviar()');
select cron.schedule('msg-prog-push', '1-59/5 * * * *', 'select public.msg_prog_push()');

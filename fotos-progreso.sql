-- Pega esto en Supabase > SQL Editor > New query y pulsa Run.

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

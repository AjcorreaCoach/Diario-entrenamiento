-- Biblioteca de ejercicios: deja que tus clientes VEAN los vídeos y explicaciones que guarda el coach.
-- Pega TODO esto en Supabase > SQL Editor > New query y pulsa Run. Se puede ejecutar más de una vez.
-- No borra ni cambia datos de nadie. Solo el coach puede añadir, cambiar o quitar ejercicios.

-- ¿Puede esta persona ver la biblioteca? Si está puesto el control de acceso (acceso.sql), solo quien tiene el acceso activo.
create or replace function public.biblio_ok() returns boolean
language plpgsql stable security definer set search_path = public as $$
declare r text;
begin
  if auth.uid() is null then return false; end if;
  if to_regprocedure('public.my_access()') is not null then
    execute 'select public.my_access()' into r;
    return r = 'ok';
  end if;
  return true;
end $$;
revoke execute on function public.biblio_ok() from public, anon;
grant execute on function public.biblio_ok() to authenticated;

create or replace function public.is_coach_id(u uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = u and role = 'coach');
$$;
revoke execute on function public.is_coach_id(uuid) from public, anon;
grant execute on function public.is_coach_id(uuid) to authenticated;

-- Solo lectura, y solo de la biblioteca: el resto de datos del coach sigue siendo privado.
drop policy if exists "biblioteca: ver" on public.docs;
create policy "biblioteca: ver" on public.docs for select to authenticated
  using (col = 'biblio' and public.is_coach_id(user_id) and (select public.biblio_ok()));

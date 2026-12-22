-- Control de acceso: aceptar a cada cliente nuevo y cortar el acceso a quien no paga.
-- Pega TODO esto en Supabase > SQL Editor > New query y pulsa Run. Se puede ejecutar más de una vez.
-- No borra ni cambia datos de nadie. Las cuentas que ya existen siguen entrando igual.

-- Desde este momento, las cuentas nuevas esperan a que el coach las acepte.
insert into public.docs (user_id, col, id, data)
select id, 'acceso', 'config', jsonb_build_object('from', now()) from public.profiles where role = 'coach'
on conflict (user_id, col, id) do nothing;

-- Estado de una cuenta: 'ok', 'pend' (sin aceptar), 'off' (cortado por el coach) o 'pago' (cortado por pago).
-- Lo decide lo que el coach guarda en SUS datos (docs, col "acceso" y "pagos"), que el cliente no puede ver ni tocar.
create or replace function public.access_of(u uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare
  p record; dias int; a jsonb; g jsonb; f jsonb; c jsonb;
  hoy date := (now() at time zone 'Europe/Madrid')::date;
  fecha constant text := '^\d{4}-\d{2}-\d{2}$';
begin
  -- La fecha de alta se lee de auth.users: la de profiles la podría cambiar el propio cliente.
  select k.role, x.created_at into p from public.profiles k join auth.users x on x.id = k.id where k.id = u;
  if not found then return 'pend'; end if;
  if p.role = 'coach' then return 'ok'; end if;
  select max(d.data::text) filter (where d.col = 'acceso' and d.id = u::text)::jsonb,
         max(d.data::text) filter (where d.col = 'pagos'  and d.id = u::text)::jsonb,
         max(d.data::text) filter (where d.col = 'acceso' and d.id = 'config')::jsonb,
         max(d.data::text) filter (where d.col = 'pagos'  and d.id = 'tarifas')::jsonb
    into a, g, f, c
  from public.docs d join public.profiles k on k.id = d.user_id and k.role = 'coach'
  where d.col in ('acceso','pagos') and d.id in (u::text, 'config', 'tarifas');

  if a->>'st' = 'off' then return case when a->>'why' = 'pago' then 'pago' else 'off' end; end if;
  if a->>'st' is distinct from 'ok' and p.created_at >= (f->>'from')::timestamptz then return 'pend'; end if;
  -- Corte automático: pasado el día de pago y los días de cortesía (4 si el coach no ha puesto otros; 0 = no se corta solo).
  dias := case when jsonb_typeof(c->'cut') = 'number' then (c->>'cut')::numeric::int else 4 end;
  if dias > 0 and coalesce(g->>'nocut','false') <> 'true' and g->>'due' ~ fecha
     and hoy > (g->>'due')::date + dias
     and not (coalesce(a->>'hold','') ~ fecha and hoy <= (a->>'hold')::date)
  then return 'pago'; end if;
  return 'ok';
end $$;
revoke execute on function public.access_of(uuid) from public, anon, authenticated;
grant execute on function public.access_of(uuid) to service_role;

-- Cada persona solo puede preguntar por su propia cuenta.
create or replace function public.my_access() returns text
language sql stable security definer set search_path = public as $$ select public.access_of(auth.uid()) $$;
revoke execute on function public.my_access() from public, anon;
grant execute on function public.my_access() to authenticated;

-- Reglas que se SUMAN a las que ya hay (restrictive): sin acceso no se lee ni se guarda nada propio.
-- Mientras espera a ser aceptado, el cliente nuevo sí puede rellenar su cuestionario y subir sus fotos iniciales.
drop policy if exists "acceso activo" on public.docs;
create policy "acceso activo" on public.docs as restrictive for all to authenticated
  using (user_id <> (select auth.uid()) or (select public.my_access()) = 'ok'
         or (col = 'intake' and (select public.my_access()) = 'pend'))
  with check (user_id <> (select auth.uid()) or (select public.my_access()) = 'ok'
         or (col = 'intake' and (select public.my_access()) = 'pend'));

drop policy if exists "acceso activo: fotos" on storage.objects;
create policy "acceso activo: fotos" on storage.objects as restrictive for all to authenticated
  using (bucket_id <> 'progreso' or split_part(name, '/', 1) <> (select auth.uid())::text
         or (select public.my_access()) = 'ok'
         or (split_part(name, '/', 2) like 'ini\_%' and (select public.my_access()) = 'pend'))
  with check (bucket_id <> 'progreso' or split_part(name, '/', 1) <> (select auth.uid())::text
         or (select public.my_access()) = 'ok'
         or (split_part(name, '/', 2) like 'ini\_%' and (select public.my_access()) = 'pend'));

-- Chat: sin acceso no se ve el grupo del equipo. El chat privado con el coach sigue abierto para poder arreglarlo.
drop policy if exists "acceso activo: grupo" on public.messages;
create policy "acceso activo: grupo" on public.messages as restrictive for all to authenticated
  using (athlete_id is not null or (select public.my_access()) = 'ok')
  with check (athlete_id is not null or (select public.my_access()) = 'ok');

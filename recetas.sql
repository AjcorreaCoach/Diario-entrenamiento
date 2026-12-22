-- Lifestyle (recetas con IA): contador de uso, para que el gasto tenga un tope.
-- Pega TODO esto en Supabase > SQL Editor > New query y pulsa Run. Se puede ejecutar más de una vez.
-- No toca los datos de nadie.
create table if not exists public.recetas_uso (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists recetas_uso_fecha on public.recetas_uso (created_at);
alter table public.recetas_uso enable row level security;
-- Sin reglas a propósito: solo la función "recetas" lee y escribe aquí. Nadie puede borrarse el contador desde la app.
revoke all on public.recetas_uso from anon, authenticated;
grant select, insert, delete on public.recetas_uso to service_role;

-- Cuántas veces se ha usado hoy (esa persona) y este mes (todos), en hora de España.
create or replace function public.recetas_cuenta(u uuid) returns table (hoy bigint, mes bigint)
language sql stable security definer set search_path = public as $$
  select count(*) filter (where user_id = u and created_at >= date_trunc('day', now() at time zone 'Europe/Madrid') at time zone 'Europe/Madrid'),
         count(*)
  from public.recetas_uso
  where created_at >= date_trunc('month', now() at time zone 'Europe/Madrid') at time zone 'Europe/Madrid';
$$;
revoke execute on function public.recetas_cuenta(uuid) from public, anon, authenticated;
grant execute on function public.recetas_cuenta(uuid) to service_role;

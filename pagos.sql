-- Avisos automáticos de pago. Pega TODO esto en Supabase > SQL Editor > New query y pulsa Run.
-- Se puede ejecutar más de una vez sin problema. Necesita que el chat ya esté instalado (chat.sql).
create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Registro de avisos enviados: evita mandar dos veces el mismo.
create table if not exists public.pay_log (
  athlete_id uuid not null references auth.users(id) on delete cascade,
  due date not null,
  kind text not null check (kind in ('antes','hoy')),
  message_id bigint references public.messages(id) on delete set null,
  sent_at timestamptz not null default now(),
  pushed_at timestamptz,
  primary key (athlete_id, due, kind)
);
alter table public.pay_log enable row level security;
drop policy if exists "avisos de pago: ver" on public.pay_log;
create policy "avisos de pago: ver" on public.pay_log for select to authenticated
  using (athlete_id = auth.uid() or public.is_coach());
revoke all on public.pay_log from anon, authenticated;
grant select on public.pay_log to authenticated;
grant select, update on public.pay_log to service_role;

-- Cada mañana: mira los pagos que apuntó el coach y escribe al cliente por el chat privado.
-- Dos avisos por pago: unos días antes (los que diga el coach en la app) y el mismo día.
create or replace function public.pagos_avisar() returns integer
language plpgsql security definer set search_path = public as $$
declare
  r record; hoy date := (now() at time zone 'Europe/Madrid')::date;
  k text; msg text; mid bigint; que text; precio text; n integer := 0;
  meses text[] := array['enero','febrero','marzo','abril','mayo','junio','julio','agosto','septiembre','octubre','noviembre','diciembre'];
begin
  for r in
    select x.coach, x.athlete, x.nombre, x.due, x.ahead, x.parte, t.tar, coalesce(x.precio, t.precio) as precio
    from (
      select d.user_id as coach, p.id as athlete, coalesce(nullif(trim(p.name),''), split_part(p.email,'@',1)) as nombre,
        case when d.data->>'due' ~ '^\d{4}-\d{2}-\d{2}$' then (d.data->>'due')::date end as due,
        case when jsonb_typeof(d.data->'price') = 'number' then (d.data->>'price')::numeric end as precio,
        d.data->>'tar' as tid, d.data->'split'->>'k' as parte, cf.data as cfg,
        case when jsonb_typeof(cf.data->'ahead') = 'number' then (cf.data->>'ahead')::numeric::int else 7 end as ahead
      from public.docs d
      join public.profiles c on c.id = d.user_id and c.role = 'coach'
      join public.profiles p on p.id::text = d.id and p.role = 'athlete'
      left join public.docs cf on cf.user_id = d.user_id and cf.col = 'pagos' and cf.id = 'tarifas'
      where d.col = 'pagos' and coalesce(d.data->>'auto','true') <> 'false'
    ) x
    left join lateral (
      select i->>'n' as tar, case when jsonb_typeof(i->'price') = 'number' then (i->>'price')::numeric end as precio
      from jsonb_array_elements(coalesce(x.cfg->'items',
        '[{"id":"t3","n":"Trimestral"},{"id":"t6","n":"Semestral"},{"id":"t12","n":"Anual"}]'::jsonb)) i
      where i->>'id' = x.tid limit 1
    ) t on true
    where x.due is not null and hoy between x.due - x.ahead and x.due + 2
  loop
    begin
      k := case when hoy < r.due then 'antes' else 'hoy' end;
      insert into public.pay_log (athlete_id, due, kind) values (r.athlete, r.due, k) on conflict do nothing;
      if not found then continue; end if;
      precio := case when r.precio is null then '' when r.precio = trunc(r.precio) then ' (' || trunc(r.precio)::text || ' €)'
        else ' (' || replace(round(r.precio, 2)::text, '.', ',') || ' €)' end;
      -- Pago en 2 veces: parte = '1' o '2'; el precio ya es el de esa parte.
      que := case when r.parte = '2' then 'el segundo pago de' else 'renovar' end || ' tu tarifa' || coalesce(' ' || lower(r.tar), '')
        || case when r.parte = '1' then ', primer pago' else '' end || precio;
      msg := 'Hola ' || split_part(trim(r.nombre), ' ', 1) || ' 👋 '
        || case when hoy = r.due then 'Hoy toca '
                else 'El ' || extract(day from r.due)::int || ' de ' || meses[extract(month from r.due)::int]
                     || case when hoy < r.due then ' toca ' else ' tocaba ' end end
        || que || '. Cuando lo tengas hecho, avísame por aquí. ¡Gracias!';
      insert into public.messages (athlete_id, sender_id, body) values (r.athlete, r.coach, msg) returning id into mid;
      update public.pay_log set message_id = mid where athlete_id = r.athlete and due = r.due and kind = k;
      n := n + 1;
    exception when others then raise warning 'aviso de pago %: %', r.athlete, sqlerrm;
    end;
  end loop;
  return n;
end $$;
revoke execute on function public.pagos_avisar() from public, anon, authenticated;

-- Aviso en el móvil: pide a la función chat-push que avise de los mensajes recién escritos.
create or replace function public.pagos_push() returns void
language plpgsql security definer set search_path = public as $$
declare r record; f text;
begin
  for r in select message_id from public.pay_log
    where message_id is not null and pushed_at is null and sent_at > now() - interval '1 hour' loop
    foreach f in array array['chat-push','Chat-push'] loop
      perform net.http_post(url := 'https://hbwhovzkgupgtgvfzred.supabase.co/functions/v1/' || f,
        headers := '{"Content-Type":"application/json"}'::jsonb, body := jsonb_build_object('id', r.message_id));
    end loop;
  end loop;
end $$;
revoke execute on function public.pagos_push() from public, anon, authenticated;

-- Todos los días a las 9:00 UTC (10:00 en invierno y 11:00 en verano en la península).
select cron.schedule('pagos-avisar', '0 9 * * *', 'select public.pagos_avisar()');
select cron.schedule('pagos-push', '2 9 * * *', 'select public.pagos_push()');

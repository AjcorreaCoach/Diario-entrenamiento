// Supabase Edge Function "chat-push": manda un aviso al móvil cuando llega un mensaje del chat.
// La app la llama justo después de enviar un mensaje. Solo avisa de mensajes reales y recientes,
// y solo si quien llama es quien escribió el mensaje (o si lo escribió la base de datos: aviso de pago o mensaje programado aún sin avisar).
import { buildPushHTTPRequest } from "npm:@pushforge/builder@2.0.5";
import { createClient } from "npm:@supabase/supabase-js@2";

const APP = "https://ajcorreacoach.github.io/Diario-entrenamiento/";
// Clave privada VAPID (formato JWK). No la subas a GitHub: pégala aquí solo en Supabase,
// o guárdala como secreto VAPID_PRIVATE_JWK en Edge Functions > Secrets.
const JWK = JSON.parse(Deno.env.get("VAPID_PRIVATE_JWK") ?? "null");

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const out = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { ...CORS, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (!JWK) return out({ error: "falta la clave VAPID" }, 500);
  let id: number;
  try { id = Number((await req.json()).id); } catch { return out({ error: "bad request" }, 400); }

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer /, "");
  // Aviso automático de pago: lo escribió la base de datos (está en pay_log). Se avisa una sola vez.
  const { data: auto } = await sb.from("pay_log").update({ pushed_at: new Date().toISOString() })
    .eq("message_id", id).is("pushed_at", null).select("athlete_id");
  // Mensaje programado (mejoras.sql): también lo escribió la base de datos y se avisa una sola vez.
  const { data: prog } = auto?.length ? { data: null } : await sb.from("auto_push")
    .update({ pushed_at: new Date().toISOString() }).eq("message_id", id).is("pushed_at", null).select("message_id");
  const pago = !!auto?.length || !!prog?.length;
  const { data: u } = pago ? { data: null } : await sb.auth.getUser(token);
  if (!pago && !u?.user) return out({ error: "no autorizado" }, 401);

  const { data: m } = await sb.from("messages").select("*").eq("id", id).maybeSingle();
  if (!m || (!pago && (m.sender_id !== u!.user!.id || Date.now() - Date.parse(m.created_at) > 120000))) return out({ sent: 0 });

  const { data: profs } = await sb.from("profiles").select("id,role");
  const coaches = (profs ?? []).filter((p) => p.role === "coach").map((p) => p.id);
  let to = [...new Set(m.athlete_id ? [m.athlete_id, ...coaches] : (profs ?? []).map((p) => p.id))]
    .filter((x) => x !== m.sender_id);
  // Grupo del equipo: no avisa a quien no tiene acceso (acceso.sql).
  if (!m.athlete_id) {
    const st = await Promise.all(to.map((u) => sb.rpc("access_of", { u })));
    to = to.filter((_, i) => st[i].error || st[i].data === "ok");
  }
  if (!to.length) return out({ sent: 0 });

  const { data: subs } = await sb.from("push_subs").select("endpoint,user_id,sub").in("user_id", to);
  const grp = !m.athlete_id;
  let sent = 0;
  await Promise.all((subs ?? []).map(async (s) => {
    const title = grp ? "Grupo del equipo" : coaches.includes(s.user_id) ? (m.sender_name || "Atleta") : "Tu coach";
    const body = ((grp ? `${m.sender_name || "Alguien"}: ` : "") + m.body).slice(0, 200);
    try {
      const r = await buildPushHTTPRequest({
        privateJWK: JWK,
        subscription: s.sub,
        message: { payload: { title, body, chat: m.athlete_id || "grupo" }, adminContact: APP, options: { ttl: 86400, urgency: "high" } },
      });
      const res = await fetch(r.endpoint, { method: "POST", headers: r.headers, body: r.body });
      if (res.status === 404 || res.status === 410) await sb.from("push_subs").delete().eq("endpoint", s.endpoint);
      else if (res.ok) sent++;
      else console.error("push", res.status, await res.text());
    } catch (e) { console.error(e); }
  }));
  return out({ sent });
});

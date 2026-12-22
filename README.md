# Diario de entrenamiento · AJ Correa Coach

App web instalable (móvil y ordenador) para registrar entreno, dieta, suplementación, terapia, salud y analíticas.
Coach y atletas: el primer usuario que se registra es el coach; los demás son atletas y solo ven lo suyo.

## Puesta en marcha (una vez)
1. Supabase > SQL Editor > New query: pega `setup.sql` y pulsa Run.
2. Supabase > Authentication > URL Configuration: pon como Site URL la dirección de la app (p. ej. https://TUUSUARIO.github.io/diario/).
3. Rellena `config.js` con la Project URL y la clave anon/publishable (Project Settings > API).
4. Publica la carpeta en GitHub Pages.
5. Entra en la app y crea tu cuenta la primera (así quedas como coach).
6. Para pasar tus datos de la versión de Claude: en esa app, Historial > Descargar copia; en esta, Historial > Importar copia.

## Instalar en el móvil
- iPhone (Safari): Compartir > Añadir a pantalla de inicio.
- Android (Chrome): menú > Instalar app.

## Chat (mensajes)
Botón 💬 abajo a la derecha: chat privado coach ↔ cada atleta y un "Grupo del equipo" que ven todos.
Para activarlo, pega `chat.sql` en Supabase > SQL Editor y pulsa Run (una vez). Hasta entonces el botón no aparece.
Avisos en el móvil: en Supabase > Edge Functions crea la función `chat-push` con el código de `supabase/functions/chat-push/index.ts`
y la clave privada VAPID (en el secreto `VAPID_PRIVATE_JWK`, o pegada en el código solo en Supabase). Luego cada usuario pulsa «Activar avisos» en el chat.
En iPhone los avisos solo funcionan con la app añadida a la pantalla de inicio (iOS 16.4 o posterior).

## Clientes y cuestionario inicial
Pestaña «Clientes» (solo coach): invita con un enlace (`?alta=1`), muestra quién ha rellenado el cuestionario y abre su ficha.
Para quien ya era cliente hay otro enlace (`?alta=cliente`): crea su cuenta y entra sin cuestionario. También se le puede quitar o pedir desde su ficha.
Las preguntas están en la constante `INK` de `index.html`. Se guarda en `docs` (col `intake`) y las fotos en el bucket `progreso`: no hace falta SQL nuevo.
Las cuentas creadas desde `INK_FROM` ven el cuestionario al entrar; a las anteriores se lo pide el coach desde su ficha.

## Pagos
Pestaña «Pagos», solo para el coach: tarifa y próximo pago de cada cliente, aviso al abrir la app unos días antes, recordatorio por el chat e historial.
Se guarda en los datos del propio coach (`docs`, col `pagos`), así que los atletas no pueden leerlo. 
Avisos automáticos al cliente: pega `pagos.sql` en Supabase > SQL Editor y pulsa Run, y vuelve a desplegar `chat-push` con el código actualizado para que también suene el móvil.
Cada mañana la base de datos escribe al cliente por el chat unos días antes del pago y el mismo día.

## Lifestyle (recetas con IA)
Pestaña «Lifestyle»: recetas con los alimentos y cantidades de la dieta pautada. La IA solo elige entre las opciones de cada alimento; los gramos los pone la app. Abierta a todos, con el aviso de que quien compite solo la usa en off-season y en contadas ocasiones.
Para que las recetas salgan dentro de la app: 1) pega `recetas.sql` en Supabase > SQL Editor y pulsa Run; 2) en Edge Functions > Secrets añade `ANTHROPIC_API_KEY` (la clave nunca va en este repositorio, que es público); 3) crea la función `recetas` con el código de `supabase/functions/recetas/index.ts` y desactiva «Verify JWT» (la función comprueba la sesión por su cuenta).
Fotos de los platos (opcional): añade también los secretos `CLOUDFLARE_ACCOUNT_ID` y `CLOUDFLARE_API_TOKEN` (cuenta gratis de Cloudflare > Workers AI > Use REST API). Se crean con FLUX.2 [klein] 4B. En el plan gratis hay un cupo diario; al pasarlo, las recetas salen sin foto y no se cobra. Las de `ejemplos/` están creadas con ese mismo modelo (Apache 2.0).
Topes: 3 usos por persona y día y 200 al mes entre todos (arriba del código de la función). El modelo se cambia con el secreto `RECETAS_MODELO`. Sin activar, solo la ve el coach, con un botón gratis que copia la comida y las instrucciones para pegarlas en cualquier IA. Al activarla les aparece a los clientes.
A la IA se le mandan los alimentos de esa comida, las alergias, los gustos y la petición, sin nombre ni otros datos, y solo si la persona ha dado permiso.

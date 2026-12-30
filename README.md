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

## Control de acceso
Pega `acceso.sql` en Supabase > SQL Editor y pulsa Run (después de `setup.sql`, `chat.sql` y `pagos.sql`). Hasta entonces la app funciona como siempre.
- Las cuentas nuevas esperan a que el coach las acepte en «Clientes». Mientras, solo pueden rellenar el cuestionario y escribirle.
- «Cortar acceso» en Pagos o en la ficha. Marcar «Ya ha pagado» lo devuelve. Además se corta solo pasados los días de cortesía de «Tus tarifas» (4 de serie, 0 para no cortar).
- Lo aplica la base de datos (reglas RLS), no solo la pantalla, y no borra nada. Se guarda en los docs del coach, col `acceso`.
- `chat-push` tiene que llevar el código actual para que los avisos del grupo no lleguen a quien no tiene acceso.

## Hoy, plantillas, hábitos y lista de la compra
- «Hoy» (solo coach): resumen de cada cliente con entrenos, fatiga, revisión semanal, pagos, plan y mensajes. Es lo primero que ve el coach al abrir la app.
- «Mis plantillas» (Plan, solo coach): entrenos y dietas que se ponen a uno o varios clientes. Se guardan en `docs` del coach (col `plantillas`), que los clientes no pueden leer.
- Hábitos y rachas (Dieta y salud): la lista va en `config/main` (`hab`) y lo marcado cada día en `days/<fecha>` (`hab`).
- Lista de la compra (Dieta y salud > Comidas): suma los alimentos de la dieta en vigor.

## Mensajes programados, fotos y audios en el chat
Pega `mejoras.sql` en Supabase > SQL Editor y pulsa Run, y vuelve a desplegar `chat-push` con el código actualizado para que los mensajes programados suenen en el móvil.
Hasta entonces se puede escribir a varios clientes, pero no programar ni enviar fotos o audios: esos botones no aparecen.

## Pausar el plan
Plan > «Pausar el plan» (la pone el coach, para sí mismo o para un cliente). Se guarda en `config/main` (`pauses`: `[{id,from,back}]`, `back` vacío si no hay fecha de vuelta).
- Una semana con 4 días o más de pausa no cuenta: la numeración del plan, los bloques y el inicio de la preparación se retrasan solos.
- No hay fallos de adherencia ni avisos de fatiga o de revisión en pausa, y tras 7 días o más la fatiga se compara solo con lo hecho desde la vuelta.
- Fotos y medidas se guardan por semana de calendario (`calWk`); el número que se muestra es el del plan (`weekOf`).

## Dudas del equipo
Pestaña «Dudas»: preguntas generales con respuestas que ven todos, con buscador, temas y dudas resueltas. Al escribir una nueva, enseña las parecidas que ya existen.
Para activarla, pega `dudas.sql` en Supabase > SQL Editor y pulsa Run (mejor después de `acceso.sql`). Hasta entonces la pestaña no aparece.
- El coach o quien preguntó marca la respuesta que resuelve la duda. El coach puede fijar y borrar cualquiera, y decidir en «Ajustes» si los clientes preguntan y responden.
- Quien no tiene acceso a la app no puede leer ni escribir (reglas RLS). Todavía no avisa en el móvil: marca lo nuevo con un número en la pestaña.

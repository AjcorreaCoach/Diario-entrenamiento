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

## Biblioteca de ejercicios
Pestaña «Ejercicios»: el coach pone a cada ejercicio un vídeo de YouTube (visibilidad «Oculto») y su explicación; el cliente los ve ahí y dentro de su rutina, en Registrar.
La lista parte de una base general (`BCAT` en `index.html`) más los ejercicios de los clientes; el coach quita y añade los que quiera.
Se guarda en `docs` del coach (col `biblio`) y se une a la rutina por el nombre del ejercicio. Para que los clientes puedan leerla, pega `biblioteca.sql` en Supabase > SQL Editor y pulsa Run (una vez).

// Cachea la app para que abra sin conexión. Sube la versión al cambiar archivos.
const V='ajc-v54';
const FILES=['./','index.html','supabase.js','config.js','logo.png','icon-192.png','icon-512.png','manifest.webmanifest'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(V).then(c=>c.addAll(FILES)).then(()=>self.skipWaiting()))});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==V).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const u=new URL(e.request.url);
  if(e.request.method!=='GET'||u.origin!==location.origin)return;
  // Red primero (para recibir mejoras), caché si no hay conexión.
  e.respondWith(fetch(e.request,{cache:'no-cache'}).then(r=>{const cp=r.clone();caches.open(V).then(c=>c.put(e.request,cp));return r}).catch(()=>caches.match(e.request,{ignoreSearch:true}).then(r=>r||caches.match('index.html'))));
});
// Avisos del chat
self.addEventListener('push',e=>{
  let d={};try{d=e.data?e.data.json():{}}catch(x){d={body:e.data&&e.data.text()}}
  e.waitUntil(self.registration.showNotification(d.title||'Nuevo mensaje',{body:d.body||'',icon:'icon-192.png',badge:'icon-192.png',tag:'chat-'+(d.chat||''),renotify:true,data:{chat:d.chat||''}}));
});
self.addEventListener('notificationclick',e=>{
  e.notification.close();const chat=(e.notification.data&&e.notification.data.chat)||'';
  e.waitUntil(self.clients.matchAll({type:'window',includeUncontrolled:true}).then(cs=>{
    for(const c of cs){c.postMessage({chat});return c.focus()}
    return self.clients.openWindow('./?chat='+encodeURIComponent(chat));
  }));
});

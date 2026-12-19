// Red primero, caché como respaldo sin conexión (solo la app y la librería de Excel; nunca las llamadas a APIs).
const C = 'tagmargin-v2';
const CDN = ['https://cdnjs.cloudflare.com/ajax/libs/xlsx/0.18.5/xlsx.full.min.js', 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.min.js'];
// Una versión nueva de este archivo toma el control al tiro, sin esperar a que se cierren todas las pestañas de la app.
self.addEventListener('install', e => { self.skipWaiting(); e.waitUntil(caches.open(C).then(c => c.addAll(['./', 'manifest.json', 'icon.svg', ...CDN]))) });
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => {
  const u = e.request.url, propio = u.startsWith(self.location.origin);
  if (e.request.method !== 'GET' || !(propio || CDN.includes(u))) return;
  // Lo propio se revisa siempre con el servidor (no-cache): GitHub Pages deja guardar la página 10 minutos y, tras publicar un cambio, se seguía viendo la versión anterior.
  const red = propio ? fetch(u, { cache: 'no-cache', credentials: 'same-origin' }).then(r => r.redirected ? fetch(e.request) : r) : fetch(e.request);
  e.respondWith(red.then(r => {
    const copy = r.clone();
    caches.open(C).then(c => c.put(e.request, copy));
    return r;
  }).catch(() => caches.match(e.request)));
});

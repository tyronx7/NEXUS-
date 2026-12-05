/* Service Worker — soporte offline (PWA).
   · Recursos estáticos locales: precarga + stale-while-revalidate (carga instantánea, también en modo avión).
   · Cualquier petición a otro origen (API de Supabase): NO se intercepta -> va siempre a la red, sin caché.
   · Para publicar una versión nueva de los archivos, sube CACHE_NAME (los cachés antiguos se borran en "activate").
   · La versión nueva queda en espera; la página muestra «Nueva versión disponible» y al pulsar «Actualizar» envía SKIP_WAITING. */
const CACHE_NAME = 'app-cache-v7';
const PRECACHE = [
  './',
  './index.html',
  './manifest.json',
  './assets/icons/icon-32.png',
  './assets/icons/icon-180.png',
  './assets/icons/icon-192.png',
  './assets/icons/icon-512.png',
  './assets/icons/logo-128.png',
  './assets/js/chart.umd.min.js',
  './assets/js/supabase.js',
  './assets/js/web-notifications.js',
  './assets/fonts/fonts.css',
  './assets/fonts/oswald-bold.ttf',
  './assets/fonts/LDI2apCSOBg7S-QT7pa8FvOleef2kg.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pa8FvOqeef2kg.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pa8FvOreec.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pb0EPOleef2kg.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pb0EPOqeef2kg.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pb0EPOreec.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pbYF_Oleef2kg.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pbYF_Oqeef2kg.woff2',
  './assets/fonts/LDI2apCSOBg7S-QT7pbYF_Oreec.woff2',
  './assets/fonts/LDIxapCSOBg7S-QT7p4GM-aUWA.woff2',
  './assets/fonts/LDIxapCSOBg7S-QT7p4HM-Y.woff2',
  './assets/fonts/LDIxapCSOBg7S-QT7p4JM-aUWA.woff2',
  './assets/fonts/yMJRMIlzdpvBhQQL_Qq7dy0.woff2',
];

// Copia limpia: una respuesta con redirección no puede servirse a una navegación.
async function clean(res){
  if(!res.redirected) return res;
  return new Response(await res.blob(), { status: res.status, statusText: res.statusText, headers: res.headers });
}

self.addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE_NAME);
    await Promise.all(PRECACHE.map(async url => {
      try {
        const res = await fetch(url, { cache: 'reload' });
        if(res.ok) await cache.put(url, await clean(res));
      } catch(_e) { /* un fallo puntual no impide instalar */ }
    }));
    // Sin skipWaiting automático: la versión nueva espera hasta que el usuario pulse «Actualizar» (mensaje SKIP_WAITING).
  })());
});

self.addEventListener('message', event => {
  if(event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting();
});

self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    await Promise.all(names.filter(n => n !== CACHE_NAME).map(n => caches.delete(n)));
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', event => {
  const req = event.request;
  if(req.method !== 'GET') return;
  const url = new URL(req.url);
  if(url.origin !== self.location.origin) return;     // Supabase y demás: red directa, sin caché
  event.respondWith((async () => {
    const cache = await caches.open(CACHE_NAME);
    const isNav = req.mode === 'navigate';
    const key = isNav ? './' : req;                    // toda navegación se sirve con la app precargada
    const cached = await cache.match(key, { ignoreSearch: isNav });
    const network = fetch(req).then(async res => {
      if(res && res.ok) cache.put(key, (await clean(res.clone())));
      return res;
    }).catch(() => null);
    if(cached){ event.waitUntil(network); return cached; }   // stale-while-revalidate
    const res = await network;
    return res || (isNav ? (await cache.match('./index.html')) : null) || new Response('Sin conexión', { status: 503, statusText: 'Offline' });
  })());
});

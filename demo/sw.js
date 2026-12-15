// Network first, so edits show at once. The cache only covers being offline.
const CACHE = 'skylite-demo'
self.addEventListener('install', () => self.skipWaiting())
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()))
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET' || new URL(e.request.url).origin !== location.origin) return
  e.respondWith(fetch(e.request).then(r => {
    const copy = r.clone()
    caches.open(CACHE).then(c => c.put(e.request, copy))
    return r
  }).catch(() => caches.match(e.request, { ignoreSearch: true })))
})

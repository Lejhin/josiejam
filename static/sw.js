const CACHE = "josiejam-shell-v24";
const ASSETS = [
  "/static/style.css",
  "/static/app.js",
  "/static/brand-mark.png",
  "/static/icon-192.png",
  "/static/icon-512.png",
  "/static/images/record.png",
  "/static/images/turntable-full.png",
  "/static/images/turntable-open.png",
  "/static/images/turntable-open-lid.png",
  "/static/images/turntable-deck-only.png",
  "/static/manifest.webmanifest"
];
self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(ASSETS)));
  self.skipWaiting();
});
self.addEventListener("activate", event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(key => key !== CACHE).map(key => caches.delete(key)))));
  self.clients.claim();
});
self.addEventListener("fetch", event => {
  const url = new URL(event.request.url);
  if (event.request.method === "GET" && url.origin === self.location.origin && url.pathname.startsWith("/static/")) {
    event.respondWith(fetch(event.request).then(response => {
      const copy = response.clone();
      caches.open(CACHE).then(cache => cache.put(event.request, copy));
      return response;
    }).catch(() => caches.match(event.request)));
  }
});

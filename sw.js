/* Gulistan — offline cache (static files only; data always fresh) */
const C = "gulistan-v2";
const CORE = ["./", "index.html", "config.js", "assets/seed.js", "assets/db.js", "assets/lenis.min.js", "assets/rose.png", "assets/logo-full-light.png", "manifest.webmanifest"];
self.addEventListener("install", (e) => { e.waitUntil(caches.open(C).then((c) => c.addAll(CORE)).then(() => self.skipWaiting())); });
self.addEventListener("activate", (e) => { e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== C).map((k) => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener("fetch", (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== "GET" || u.origin !== location.origin || u.pathname.endsWith("admin.html")) return;
  if (/\.(webp|png|jpg|jpeg|svg|woff2?)$/.test(u.pathname)) {
    e.respondWith(caches.match(e.request).then((r) => r || fetch(e.request).then((res) => { const cp = res.clone(); caches.open(C).then((c) => c.put(e.request, cp)); return res; })));
  } else {
    e.respondWith(fetch(e.request).then((res) => { const cp = res.clone(); caches.open(C).then((c) => c.put(e.request, cp)); return res; }).catch(() => caches.match(e.request)));
  }
});

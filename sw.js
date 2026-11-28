/* Gulistan — versioned public storefront cache; never cache API or admin data. */
const CACHE = "gulistan-v9-mobile-navigation";
const CORE = ["index.html","config.js","assets/seed.js","assets/db.js","assets/lenis.min.js","assets/rose.png","assets/logo-full-light.png","assets/icon-192.png","assets/icon-512.png","manifest.webmanifest","assets/scrub-bundle-400.webp","assets/kojic-400.webp","assets/herbal-oil.webp","assets/balm-cupcake.webp","assets/rose-water.webp"].map(p=>new URL(p,self.registration.scope).href);
const HOME=CORE[0];
self.addEventListener("install",e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(CORE)).then(()=>self.skipWaiting())));
self.addEventListener("activate",e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith("gulistan-")&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
async function save(req,res){if(res.ok && res.type==="basic"){try{const c=await caches.open(CACHE);await c.put(req,res.clone());}catch{}}return res;}
self.addEventListener("fetch",e=>{
 const req=e.request,u=new URL(req.url),base=new URL(self.registration.scope);
 if(req.method!=="GET"||u.origin!==base.origin||!u.pathname.startsWith(base.pathname))return;
 const path=u.pathname.slice(base.pathname.length);
 if(path==="admin.html"||path.startsWith("admin")||path.startsWith("supabase/")||u.search)return;
 if(req.mode==="navigate" && (path===""||path==="index.html")){
   e.respondWith(fetch(req).then(r=>save(HOME,r)).catch(async()=>await caches.match(HOME)||Response.error()));return;
 }
 if(/^assets\/[a-zA-Z0-9._/-]+\.(webp|png|jpg|jpeg|svg|woff2?)$/.test(path)){
   e.respondWith(caches.match(req).then(r=>r||fetch(req).then(v=>save(req,v))));return;
 }
 if(CORE.includes(u.href))e.respondWith(fetch(req).then(r=>save(req,r)).catch(async()=>await caches.match(req)||Response.error()));
});

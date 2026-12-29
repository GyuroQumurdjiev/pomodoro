const CACHE='pomodoro-v5-dropbox-20261229-1';
const BASE=new URL('./',self.registration.scope);
const FILES=['','index.html','app.js','config.js','manifest.webmanifest','icon.ico','icon-192.png','icon-512.png','F1.wav','F2.wav','S1.wav','S2.wav','S3.wav','S4.wav','S6.wav','force.wav'];
const ASSETS=FILES.map(f=>new URL(f,BASE).href);
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(ASSETS.map(url=>new Request(url,{cache:'reload'})))).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('pomodoro-v5-')&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{const u=new URL(e.request.url);if(e.request.method!=='GET'||u.origin!==BASE.origin)return;
  if(e.request.mode==='navigate'&&[BASE.pathname,new URL('index.html',BASE).pathname].includes(u.pathname)){e.respondWith(caches.open(CACHE).then(c=>c.match(new URL('index.html',BASE).href)).then(r=>r||fetch(e.request)));return}
  if(!ASSETS.includes(u.href))return;
  e.respondWith(caches.open(CACHE).then(c=>c.match(u.href)).then(r=>r||fetch(e.request)));
});

// Service worker minimal : rend le site installable, sans cache (toujours la dernière version).
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", e => e.waitUntil(self.clients.claim()));
self.addEventListener("fetch", e => {
  if (e.request.mode === "navigate") e.respondWith(fetch(e.request).catch(() => new Response("<meta charset=utf-8><body style='background:#0a0f1e;color:#fff;font:16px sans-serif;padding:40px'>Pas de connexion. Réessayez dans un instant.", { headers: { "Content-Type": "text/html" } })));
});

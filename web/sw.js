// Only the page itself is cached. Session data and actions always go to the server.
const CACHE = "claude-host";
const PAGE_TIMEOUT_MS = 4000;

self.addEventListener("install", (event) => {
  self.skipWaiting();
  event.waitUntil(caches.open(CACHE).then((cache) => cache.add("/")));
});

self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

self.addEventListener("fetch", (event) => {
  const isPage = event.request.mode === "navigate" && new URL(event.request.url).pathname === "/";
  if (isPage) event.respondWith(latestPage());
});

// The server's page wins, so a deploy shows on the next open. The cached copy
// covers no connection, a stalled one, and a server that is restarting.
async function latestPage() {
  const cache = await caches.open(CACHE);
  try {
    const page = await fetch("/", { signal: AbortSignal.timeout(PAGE_TIMEOUT_MS) });
    if (!page.ok) throw new Error(`The server answered ${page.status}`);
    await cache.put("/", page.clone());
    return page;
  } catch {
    return (await cache.match("/")) || Response.error();
  }
}

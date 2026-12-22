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

self.addEventListener("push", (event) => event.waitUntil(showWaitingSessions()));

// A push carries no text. Browsers require a notification for each one, so a
// session that was answered in the meantime, or an expired login, still shows one.
async function showWaitingSessions() {
  const waiting = await waitingSessions().catch(() => []);
  if (!waiting.length) return notify({ title: "A session needs you", tag: "claude-host", url: "/" });
  await Promise.all(waiting.map((s) => notify({ title: `${s.title || s.id.slice(0, 8)} needs you`, tag: s.session, url: s.remote_url || "/" })));
}

async function waitingSessions() {
  const response = await fetch("/api/state", { cache: "no-store" });
  if (!response.ok) throw new Error(`The server answered ${response.status}`);
  return (await response.json()).data.sessions.filter((s) => s.state === "dialog");
}

function notify({ title, tag, url }) {
  return self.registration.showNotification(title, { tag, icon: "/icon-192.png", data: { url } });
}

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  event.waitUntil(self.clients.openWindow(event.notification.data.url));
});

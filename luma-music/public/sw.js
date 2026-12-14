const SHELL_PREFIX = "luma-shell-";
const CACHE_NAME = SHELL_PREFIX + "v14";
const APP_SHELL = [
  "/",
  "/manifest.webmanifest",
  "/favicon.svg",
  "/report-desk.svg",
  "/icon-192.png",
  "/icon-512.png"
];

function isShellAsset(url) {
  return url.origin === self.location.origin && /^\/_next\/static\/(?:[\w.-]+\/)*[\w.-]+\.(?:js|css|woff2)$/.test(url.pathname);
}

async function installShell() {
  const cache = await caches.open(CACHE_NAME);
  const home = await fetch("/", { cache: "reload" });
  if (!home.ok || !home.headers.get("Content-Type")?.includes("text/html")) throw new Error("Luma’s offline home could not be saved.");
  const html = await home.clone().text();
  const assets = new Set();
  for (const [, path] of html.matchAll(/\b(?:src|href)=["'](\/_next\/static\/[^"'?#]+)["']/g)) {
    if (isShellAsset(new URL(path, self.location.origin))) assets.add(path);
  }
  if (!assets.size) throw new Error("Luma’s offline home has no production assets.");
  await cache.addAll([...APP_SHELL.filter((path) => path !== "/"), ...assets]);
  await cache.put("/", home);
  await self.skipWaiting();
}

self.addEventListener("install", (event) => event.waitUntil(installShell()));

self.addEventListener("activate", (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.filter((key) => key.startsWith(SHELL_PREFIX) && key !== CACHE_NAME).map((key) => caches.delete(key)));
    await self.clients.claim();
  })());
});

async function shellFallback(request, key) {
  try {
    return await fetch(request);
  } catch {
    const cache = await caches.open(CACHE_NAME);
    return await cache.match(key) || Response.error();
  }
}

self.addEventListener("fetch", (event) => {
  const { request } = event;
  const url = new URL(request.url);
  if (request.method !== "GET" || url.origin !== self.location.origin) return;
  if (request.mode === "navigate") {
    if (url.pathname === "/") event.respondWith(shellFallback(request, "/"));
    return;
  }
  if (APP_SHELL.includes(url.pathname) || isShellAsset(url)) event.respondWith(shellFallback(request, request));
});

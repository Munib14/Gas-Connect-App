const files = STATIC_FILES.map(
  (path) => new URL(path, self.registration.scope).href,
);
const prefix = "gc:" + self.registration.scope + ":";
const cacheName = prefix + "BUILD_VERSION";
self.addEventListener("install", (event) =>
  event.waitUntil(caches.open(cacheName).then((cache) => cache.addAll(files))),
);
self.addEventListener("activate", (event) =>
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((key) => key.startsWith(prefix) && key !== cacheName)
            .map((key) => caches.delete(key)),
        ),
      ),
  ),
);
self.addEventListener("message", (event) => {
  if (event.data === "activate") self.skipWaiting();
});
self.addEventListener("fetch", (event) => {
  if (
    event.request.method !== "GET" ||
    event.request.headers.has("authorization")
  )
    return;
  const url = event.request.url;
  const shell =
    event.request.mode === "navigate" && url === self.registration.scope;
  if (!shell && !files.includes(url)) return;
  event.respondWith(
    caches
      .open(cacheName)
      .then(
        async (cache) =>
          (await cache.match(shell ? files[0] : url)) || fetch(event.request),
      ),
  );
});

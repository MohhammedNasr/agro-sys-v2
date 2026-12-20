const cacheName = "agronova-site-kiosk-20261220-v7";
const models = [
  "tiny_face_detector_model",
  "face_landmark_68_tiny_model",
  "face_recognition_model",
];
const files = [
  "./",
  "index.html",
  "station.css",
  "station.js",
  "storage.js",
  "recognition.js",
  "manifest.webmanifest",
  "vendor/face-api.min.js",
  "../assets/assets/fonts/noto-sans-arabic-ui/NotoSansArabicUI.ttf",
  "../icons/Icon-192.png",
  "../icons/Icon-512.png",
  ...models.flatMap((m) => [
    "models/" + m + "-weights_manifest.json",
    "models/" + m + "-shard1",
  ]),
  "models/face_recognition_model-shard2",
];
self.addEventListener("install", (event) =>
  event.waitUntil(
    (async () => {
      const cache = await caches.open(cacheName);
      await cache.addAll(
        files.map(
          (p) =>
            new Request(new URL(p, self.location.href), { cache: "reload" }),
        ),
      );
      await self.skipWaiting();
    })(),
  ),
);
self.addEventListener("activate", (event) =>
  event.waitUntil(
    (async () => {
      for (const key of await caches.keys())
        if (key.startsWith("agronova-site-kiosk-") && key !== cacheName)
          await caches.delete(key);
      await self.clients.claim();
    })(),
  ),
);
const allowed = new Set(
  files.map((file) => new URL(file, self.location.href).href),
);
self.addEventListener("fetch", (event) => {
  if (event.request.method !== "GET") return;
  const url = new URL(event.request.url);
  if (!allowed.has(url.href)) return;
  event.respondWith(
    caches
      .open(cacheName)
      .then(
        async (cache) =>
          (await cache.match(event.request)) || fetch(event.request),
      ),
  );
});

// The key is non-extractable and tied to this browser profile. Camera frames are never persisted.
function result(request) {
  return new Promise((resolve, reject) => {
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}
function done(tx) {
  return new Promise((resolve, reject) => {
    tx.oncomplete = resolve;
    tx.onabort = tx.onerror = () => reject(tx.error || Error("storage"));
  });
}
const database = new Promise((resolve, reject) => {
  const req = indexedDB.open("agronova-field-station", 2);
  req.onupgradeneeded = () => {
    for (const name of ["settings", "faces", "outbox", "recent", "held"])
      if (!req.result.objectStoreNames.contains(name))
        req.result.createObjectStore(name);
  };
  req.onsuccess = () => {
    req.result.onversionchange = () => req.result.close();
    resolve(req.result);
  };
  req.onerror = () => reject(req.error);
});
async function read(store, key) {
  const db = await database;
  return result(db.transaction(store).objectStore(store).get(key));
}
async function put(store, key, value) {
  const db = await database;
  const tx = db.transaction(store, "readwrite");
  const complete = done(tx);
  tx.objectStore(store).put(value, key);
  await complete;
}
async function remove(store, key) {
  const db = await database;
  const tx = db.transaction(store, "readwrite");
  const complete = done(tx);
  tx.objectStore(store).delete(key);
  await complete;
}
async function keys(store, limit) {
  const db = await database;
  return result(
    db.transaction(store).objectStore(store).getAllKeys(null, limit),
  );
}
const keyReady = (async () => {
  const found = await read("settings", "crypto");
  if (found) return found;
  const proposed = await crypto.subtle.generateKey(
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt", "decrypt"],
  );
  const db = await database,
    tx = db.transaction("settings", "readwrite"),
    store = tx.objectStore("settings"),
    complete = done(tx);
  const existing = await result(store.get("crypto"));
  if (!existing) store.put(proposed, "crypto");
  await complete;
  return existing || proposed;
})();
async function seal(value) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const payload = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    await keyReady,
    new TextEncoder().encode(JSON.stringify(value)),
  );
  return { iv, payload };
}
async function clear(record) {
  if (!record) return null;
  const data = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: record.iv },
    await keyReady,
    record.payload,
  );
  return JSON.parse(new TextDecoder().decode(data));
}
export const setting = async (key) => clear(await read("settings", key));
export const saveSetting = async (key, value) =>
  put("settings", key, await seal(value));
export const saveFace = async (worker, descriptors) =>
  put("faces", worker.id, await seal({ worker, descriptors }));
export const enrolled = async () =>
  Promise.all(
    (await keys("faces")).map(async (id) => clear(await read("faces", id))),
  );
export const dropFace = (id) => remove("faces", id);
export const queueSize = async () => {
  const db = await database;
  return result(db.transaction("outbox").objectStore("outbox").count());
};
export const pendingBatch = async () =>
  Promise.all(
    (await keys("outbox", 30)).map(async (id) =>
      clear(await read("outbox", id)),
    ),
  );
export const acknowledge = (id) => remove("outbox", id);
export async function recordPunch(worker, direction, now = new Date()) {
  const event = {
    id: crypto.randomUUID(),
    worker: worker.id,
    direction,
    at: now.toISOString(),
    revision: worker.face_revision,
  };
  const encrypted = await seal(event),
    db = await database;
  const tx = db.transaction(["recent", "outbox"], "readwrite", {
      durability: "strict",
    }),
    complete = done(tx),
    recent = tx.objectStore("recent");
  const key = worker.id + ":" + direction,
    prior = await result(recent.get(key));
  if (prior != null && Math.abs(now.getTime() - prior) < 120000) {
    await complete;
    return false;
  }
  recent.put(now.getTime(), key);
  tx.objectStore("outbox").add(encrypted, event.id);
  await complete;
  return true;
}

async function moveEvent(id, source, target) {
  const db = await database,
    tx = db.transaction([source, target], "readwrite", {
      durability: "strict",
    }),
    complete = done(tx);
  const store = tx.objectStore(source),
    entry = await result(store.get(id));
  if (entry) {
    tx.objectStore(target).put(entry, id);
    store.delete(id);
  }
  await complete;
}
export const holdEvent = (id) => moveEvent(id, "outbox", "held");
export const heldCount = async () => {
  const db = await database;
  return result(db.transaction("held").objectStore("held").count());
};
export async function retryHeld() {
  for (const id of await keys("held")) await moveEvent(id, "held", "outbox");
}

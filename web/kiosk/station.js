import {
  setting,
  saveSetting,
  saveFace,
  enrolled,
  dropFace,
  queueSize,
  pendingBatch,
  recordPunch,
  acknowledge,
  holdEvent,
  heldCount,
  retryHeld,
} from "./storage.js";
import { loadModels, detect, identify, FaceChallenge } from "./recognition.js";
const $ = (id) => document.getElementById(id);
const fmt = new Intl.NumberFormat("ar-EG");
const time = new Intl.DateTimeFormat("ar-EG", {
  hour: "2-digit",
  minute: "2-digit",
  timeZone: "Africa/Cairo",
});
let config,
  faces = [],
  direction = "in",
  stream = null,
  epoch = 0,
  arming = false,
  syncing = null,
  registration = null;
let challenge = new FaceChallenge(),
  mustLeave = false,
  emptySince = 0,
  lastRoster = 0,
  validDevice = true;
const warning = (msg, error = false) => {
  const s = $("status");
  s.textContent = msg;
  s.classList.toggle("error", error);
};
const cairoDay = () =>
  new Intl.DateTimeFormat("en-CA", { timeZone: "Africa/Cairo" }).format(
    new Date(),
  );
const receipt = (msg) => {
  $("receipt").textContent = msg;
};
async function rpc(name, params) {
  const url = new URL("/rest/v1/rpc/" + name, config.url);
  const headers = { "Content-Type": "application/json", apikey: config.apiKey };
  if (config.apiKey.split(".").length === 3)
    headers.Authorization = "Bearer " + config.apiKey;
  const abort = new AbortController(),
    timer = setTimeout(() => abort.abort(), 12000);
  try {
    const response = await fetch(url, {
      method: "POST",
      headers,
      body: JSON.stringify(params),
      signal: abort.signal,
      cache: "no-store",
      referrerPolicy: "no-referrer",
    });
    if (!response.ok) {
      const e = new Error("rpc");
      e.status = response.status;
      try {
        const issue = await response.json();
        e.reason = issue.message;
        e.code = issue.code;
      } catch {}
      throw e;
    }
    const body = await response.text();
    return body ? JSON.parse(body) : null;
  } finally {
    clearTimeout(timer);
  }
}
const credentials = () => ({ p_device: config.device, p_key: config.key });
async function count() {
  const [waiting, held] = await Promise.all([queueSize(), heldCount()]);
  $("pending").textContent = fmt.format(waiting);
  $("heldRow").hidden = !held;
  $("held").textContent = fmt.format(held);
}
function paint() {
  const paired = Boolean(config?.paired);
  $("pairPanel").hidden = paired;
  $("station").hidden = !paired;
  $("connection").textContent = navigator.onLine ? "متصل بالشبكة" : "دون اتصال";
  for (const b of document.querySelectorAll("[data-direction]"))
    b.setAttribute("aria-pressed", String(b.dataset.direction === direction));
}
async function refreshEnrollments() {
  const current = new Map();
  let after = 0;
  for (;;) {
    const rows = await rpc("wf_roster", { ...credentials(), p_after: after });
    for (const w of rows) current.set(w.id, w);
    if (rows.length < 100) break;
    after = rows.at(-1).serial;
  }
  for (const f of await enrolled()) {
    const w = current.get(f.worker.id);
    if (!w || w.face_revision !== f.worker.face_revision)
      await dropFace(f.worker.id);
    else if (w.name !== f.worker.name) await saveFace(w, f.descriptors);
  }
  faces = await enrolled();
  lastRoster = Date.now();
}
function stop() {
  epoch++;
  stream?.getTracks().forEach((t) => t.stop());
  stream = null;
  $("video").srcObject = null;
  $("lens").hidden = true;
  $("camera").textContent = "تشغيل الكاميرا";
  registration = null;
  challenge.reset();
  mustLeave = false;
}
async function sync(force = false) {
  if (!config?.paired || !navigator.onLine) {
    await count();
    paint();
    return;
  }
  if (syncing) return syncing;
  syncing = (async () => {
    try {
      if (force || Date.now() - lastRoster > 120000) await refreshEnrollments();
      for (;;) {
        const batch = (await pendingBatch()).filter(Boolean);
        if (!batch.length) break;
        for (const item of batch) {
          try {
            await rpc("wf_punch", {
              ...credentials(),
              p_id: item.id,
              p_worker: item.worker,
              p_direction: item.direction,
              p_at: item.at,
              p_revision: item.revision,
            });
            await acknowledge(item.id);
          } catch (e) {
            if (
              e.reason === "worker_not_enrolled_on_device" ||
              e.reason === "event_id_conflict" ||
              ["23514", "P0002", "22007", "22P02"].includes(e.code)
            ) {
              await holdEvent(item.id);
            } else {
              throw e;
            }
          }
        }
      }
      validDevice = true;
      $("connection").textContent = "تمت المزامنة";
      if (force) warning("تم تحديث المحطة.");
    } catch (e) {
      if (e.reason === "invalid_device") {
        validDevice = false;
        stop();
        await saveSetting("disabled", true);
        warning("أوقف المدير هذا الجهاز. الحركات المعلّقة محفوظة عليه.", true);
      } else {
        $("connection").textContent = "المزامنة معلّقة";
        if (force)
          warning("تعذّرت المزامنة. سيعيد الجهاز المحاولة تلقائيًا.", true);
      }
    } finally {
      await count();
      syncing = null;
    }
  })();
  return syncing;
}
async function setup() {
  if (!isSecureContext || !navigator.serviceWorker)
    throw Error("يلزم فتح المحطة عبر HTTPS أو localhost.");
  const sw = await navigator.serviceWorker.register("./sw.js", { scope: "./" });
  const worker = sw.installing || sw.waiting;
  if (!sw.active && worker)
    await new Promise((resolve, reject) => {
      const check = () => {
        if (["activated", "installed"].includes(worker.state)) resolve();
        else if (worker.state === "redundant")
          reject(
            Error(
              "تعذّر تنزيل المحطة دون اتصال. أعد فتح الصفحة عند توفر الشبكة.",
            ),
          );
      };
      worker.addEventListener("statechange", check);
      check();
    });
  await navigator.serviceWorker.ready;
  config = await setting("station");
  validDevice = !(await setting("disabled"));
  const mode = await setting("direction");
  direction = mode?.day === cairoDay() ? mode.value : "in";
  faces = await enrolled();
  paint();
  await count();
  if (!validDevice) {
    warning("أوقف المدير هذا الجهاز. الحركات السابقة محفوظة.", true);
    return;
  }
  if (config && !config.paired && config.token) {
    try {
      await completePair();
    } catch {
      warning("أعد إدخال رمز ربط صالح.", true);
    }
  }
  if (config?.paired) {
    warning("المحطة جاهزة للعمل دون اتصال.");
    await sync(true);
  } else warning("ملفات المحطة جاهزة. اربط الجهاز أثناء الاتصال.");
}
async function completePair() {
  await rpc("wf_pair", { ...credentials(), p_token: config.token });
  delete config.token;
  config.paired = true;
  await saveSetting("station", config);
  $("pairCode").value = "";
  paint();
  await sync(true);
}
$("pairForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  const b = e.submitter;
  if (b.disabled) return;
  b.disabled = true;
  try {
    const bytes = Uint8Array.from(
      atob(
        $("pairCode").value.trim().replaceAll("-", "+").replaceAll("_", "/"),
      ),
      (ch) => ch.charCodeAt(0),
    );
    const p = JSON.parse(new TextDecoder().decode(bytes));
    const url = new URL(p.url);
    if (
      !p.device ||
      !p.token ||
      !p.apiKey ||
      (url.protocol !== "https:" &&
        !["localhost", "127.0.0.1", "[::1]"].includes(url.hostname))
    )
      throw Error();
    if ((await queueSize()) || faces.length || config?.paired) throw Error();
    if (!config || config.token !== p.token) {
      config = {
        ...p,
        key: crypto.randomUUID() + crypto.randomUUID(),
        paired: false,
      };
      await saveSetting("station", config);
    }
    await completePair();
    await navigator.storage?.persist?.();
    warning("تم ربط المحطة. سجّل وجه العامل بإذن المدير.");
  } catch {
    warning(
      "تعذّر ربط الجهاز. تحقق من الرمز والاتصال وصلاحية الدقائق الخمس عشرة.",
      true,
    );
  } finally {
    b.disabled = false;
  }
});
for (const b of document.querySelectorAll("[data-direction]"))
  b.addEventListener("click", async () => {
    direction = b.dataset.direction;
    challenge.reset();
    await saveSetting("direction", { day: cairoDay(), value: direction });
    paint();
    receipt("");
  });
$("retry").addEventListener("click", async () => {
  await retryHeld();
  await count();
  await sync(true);
});
$("sync").addEventListener("click", () => sync(true));
async function scan(run) {
  const video = $("video");
  while (stream && run === epoch) {
    try {
      const found = await detect(video);
      if (!stream || run !== epoch) return;
      if (found.length !== 1) {
        challenge.reset();
        if (!found.length) {
          emptySince ||= Date.now();
          if (Date.now() - emptySince > 750) mustLeave = false;
        } else emptySince = 0;
        $("guide").textContent = found.length
          ? "يقف عامل واحد فقط أمام الكاميرا"
          : "قف أمام الكاميرا";
      } else {
        emptySince = 0;
        if (mustLeave) {
          $("guide").textContent = "ابتعد عن الكاميرا للعامل التالي";
        } else if (registration && Date.now() > registration.until) {
          registration = null;
          challenge.reset();
          warning("انتهى إذن التسجيل. اطلب رمزًا جديدًا.", true);
        } else {
          const face = found[0],
            match = identify(face.descriptor, faces);
          if (!registration && !match) {
            challenge.reset();
            $("guide").textContent = "وجه غير مسجّل أو غير واضح";
          } else {
            const pair = challenge.step(face, Date.now());
            $("guide").textContent = challenge.prompt;
            if (pair) {
              if (registration) {
                const other = faces.filter(
                  (f) => f.worker.id !== registration.worker.id,
                );
                if (pair.some((v) => identify(v, other))) {
                  warning("الوجه مرتبط بعامل آخر. راجع المدير.", true);
                } else {
                  await saveFace(registration.worker, pair);
                  faces = await enrolled();
                  receipt(
                    "تم تسجيل وجه " +
                      registration.worker.name +
                      " على هذا الجهاز",
                  );
                }
                registration = null;
              } else {
                const same = identify(pair[0], faces);
                if (same && same.id === match.id) {
                  const now = new Date();
                  const added = await recordPunch(match, direction, now);
                  receipt(
                    added
                      ? (direction === "in"
                          ? "تم تسجيل حضور "
                          : "تم تسجيل انصراف ") +
                          match.name +
                          " · " +
                          time.format(now)
                      : "الحركة مسجّلة بالفعل",
                  );
                  await count();
                  void sync();
                }
              }
              mustLeave = true;
            }
          }
        }
      }
    } catch {
      stop();
      warning(
        "تعذّر قراءة الكاميرا أو حفظ الحركة على الجهاز. راجع المدير قبل المغادرة.",
        true,
      );
      return;
    }
    await new Promise((resolve) => setTimeout(resolve, 120));
  }
}
async function start() {
  if (!validDevice) throw Error("أوقف المدير هذا الجهاز.");
  if (stream) return;
  if (arming) throw Error("جارٍ تشغيل الكاميرا.");
  arming = true;
  try {
    await loadModels();
    stream = await navigator.mediaDevices.getUserMedia({
      video: {
        facingMode: "user",
        width: { ideal: 640 },
        height: { ideal: 480 },
      },
      audio: false,
    });
    $("video").srcObject = stream;
    $("lens").hidden = false;
    await $("video").play();
    $("camera").textContent = "إيقاف الكاميرا";
    warning("");
    void scan(++epoch);
  } catch (e) {
    stop();
    throw e;
  } finally {
    arming = false;
  }
}
$("camera").addEventListener("click", async () => {
  if (stream) {
    stop();
    return;
  }
  try {
    await start();
  } catch {
    warning(
      "تعذّر تشغيل الكاميرا. تحقّق من إذن الكاميرا أو استخدم الجهاز الاحتياطي.",
      true,
    );
  }
});
$("enrollForm").addEventListener("submit", async (e) => {
  e.preventDefault();
  const b = e.submitter;
  if (b.disabled) return;
  b.disabled = true;
  try {
    await start();
    const worker = await rpc("wf_enrollment", {
      ...credentials(),
      p_token: $("enrollCode").value.trim(),
    });
    registration = { worker, until: Date.now() + 120000 };
    challenge.reset();
    mustLeave = false;
    $("enrollCode").value = "";
    $("consent").checked = false;
    $("enrollPanel").open = false;
    receipt("تسجيل وجه " + worker.name + " · " + worker.code);
  } catch {
    warning("تعذّر بدء تسجيل الوجه. راجع إذن المدير والاتصال والكاميرا.", true);
  } finally {
    b.disabled = false;
  }
});
window.addEventListener("online", () => sync(true));
window.addEventListener("offline", paint);
document.addEventListener("visibilitychange", () => {
  if (document.hidden) stop();
  else void sync(true);
});
window.addEventListener("pagehide", stop);
setInterval(() => {
  if (validDevice) void sync();
}, 30000);
setup().catch((e) => warning(e.message || "تعذّر تجهيز التخزين المحلي.", true));

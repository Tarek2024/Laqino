// Service worker: caches only the static app shell. /api/* is NEVER cached (live data, tokens, private files).
const V = "laqino-v203", SHELL = ["/community.html", "/community.css", "/js/community.js", "/js/community-admin.js", "/community-admin.css", "/", "/js/index.js", "/register.html", "/js/register.js", "/courier.html", "/js/courier.js", "/pharmacy.html", "/js/pharmacy.js", "/shop.html", "/js/shop.js", "/fmt.js", "/cart-store.js", "/shops.html", "/js/shops.js", "/js/region-gate.js", "/shop-identity.js", "/admin.html", "/js/admin.js", "/js/admin-b.js", "/assets/logo.jpg", "/assets/mascot.jpg", "/assets/icon-192.png", "/manifest.webmanifest", "/offline.html", "/theme.css", "/app.css", "/panel.css", "/notif.js", "/native.js", "/app-install-prompt.js", "/perm.js", "/location.js", "/market.html", "/js/market.js", "/market-ui.css", "/market-ui.css?v=1", "/market-enhancements.css", "/market-enhancements.css?v=9", "/shell.css", "/shell.js", "/assets/mascot-cut.webp", "/pdelivery.js", "/pdelivery.css", "/pdelivery-admin.js", "/pdelivery-courier.js", "/pdelivery-dash.js", "/pdelivery-admin-dash.js", "/theme.js", "/i18n.js", "/i18n-en.js", "/lq-prefs.js", "/lq-ui.css", "/lq-ltr.css", "/dark-base.css", "/dark-extra.css", "/admin-redesign.css", "/dark/admin.css", "/dark/community.css", "/dark/contact.css", "/dark/courier.css", "/dark/delete-account.css", "/dark/index.css", "/dark/market.css", "/dark/offline.css", "/dark/pharmacy.css", "/dark/privacy.css", "/dark/register.css", "/dark/shop.css", "/dark/shops.css", "/dark/terms.css"];
self.addEventListener("install", e => {
  e.waitUntil((async () => {
    // Cache each shell file independently: one missing/failed asset must not block the whole app update.
    let cache = null;
    try { cache = await caches.open(V); } catch (_) {}
    if (cache) {
      await Promise.all(SHELL.map(async path => {
        try {
          const response = await fetch(path, { cache: "reload" });
          if (response.ok && response.type !== "opaque") await cache.put(path, response);
        } catch (_) {}
      }));
    }
    await self.skipWaiting();
  })());
});
self.addEventListener("activate", e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k.startsWith("laqino-v") && k !== V).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener("fetch", e => {
  const r = e.request, u = new URL(r.url);
  if (r.method !== "GET" || u.origin !== location.origin || u.pathname.startsWith("/api/")) return;
  // Let the browser handle APK downloads and the external release redirect directly; never cache the binary in the app shell.
  if (u.pathname === "/download" || u.pathname === "/download/") return;
  // network first, fall back to cache, then to the offline page for navigations
  e.respondWith(fetch(r).then(res => { if (res.ok) { const cp = res.clone(); caches.open(V).then(c => c.put(r, cp)); } return res; })
    .catch(() => caches.match(r).then(m => m || (r.mode === "navigate" ? caches.match("/offline.html") : Response.error()))));
});

// Web Push: the push carries no data (privacy). On every push the worker asks the server for COUNTS only (POST /api/push/state):
//   pending = delivery orders still waiting for THIS device's courier, chat = unread chat messages (Phase 4), courier = is the account an approved courier.
// pending>0 -> loud, repeating order alert (always wins); pending==0 and chat>0 -> a plain chat notification; both 0 -> the order was taken/cancelled/expired, so the alert is cleared.
// If the server cannot be reached the worker FAILS CLOSED: a neutral notification, never the courier order alert — an order alert is shown only when the server confirms
// pending>0 for an approved, available courier in the order's region. (Fail-open used to show «طلب توصيل جديد» to any account with no order at all.)
const ALERT_TAG = "laqino-order", CHAT_TAG = "laqino-chat", MEDICAL_TAG = "laqino-medical", PORDER_TAG = "laqino-porder", GENERIC_TAG = "laqino-generic", ICON = "/assets/icon-192.png", META_CACHE = "laqino-meta", META_KEY = "/__laqino_meta";
const metaGet = async () => { try { const r = await (await caches.open(META_CACHE)).match(META_KEY); return r ? await r.json() : null; } catch (_) { return null; } };
const metaSet = async o => { try { await (await caches.open(META_CACHE)).put(META_KEY, new Response(JSON.stringify(o), { headers: { "Content-Type": "application/json" } })); } catch (_) {} };
self.addEventListener("push", e => {
  e.waitUntil((async () => {
    let pending = null, chat = 0, medical = 0, porders = 0, notCourier = false, rxUrl = null;  // pending null = unknown
    try {
      const sub = await self.registration.pushManager.getSubscription();
      if (sub) {
        const r = await fetch("/api/push/state", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ endpoint: sub.endpoint }), cache: "no-store" });
        if (r.ok) { const j = await r.json(); pending = j.pending; chat = j.chat || 0; medical = j.medical || 0; porders = j.orders || 0; if (typeof j.rx_url === "string") rxUrl = j.rx_url; if (typeof j.courier === "boolean") await metaSet({ courier: j.courier }); }
      }
    } catch (_) {}
    if (pending === null) { const m = await metaGet(); notCourier = !!m && m.courier === false; }
    const clear = async () => { for (const n of await self.registration.getNotifications({ tag: ALERT_TAG })) n.close(); };
    const cs = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    const onScreen = path => cs.some(c => c.visibilityState === "visible" && new URL(c.url).pathname === path);
    const courierOnScreen = onScreen("/courier.html");
    if (courierOnScreen) { await clear(); if (medical === 0 && chat === 0 && porders === 0) return; pending = 0; }  // suppress courier alert, but still show medical/chat updates
    const medicalNote = () => self.registration.showNotification("لاقينو — تحديث طبي", { body: medical > 1 ? "لديك " + medical + " تحديثات بخصوص طلباتك الطبية" : "لديك تحديث بخصوص طلبك الطبي", tag: MEDICAL_TAG, renotify: true, icon: ICON, badge: ICON, dir: "rtl", lang: "ar", data: { url: rxUrl || "/" } });
    const porderNote = n => self.registration.showNotification(n > 1 ? "لاقينو — طلبات منتجات جديدة" : "لاقينو — طلب منتجات جديد", { body: n > 1 ? "لديك " + n + " طلبات منتجات من عملاء بانتظار ردك" : "لديك طلب منتجات من عميل بانتظار ردك", tag: PORDER_TAG, renotify: true, icon: ICON, badge: ICON, dir: "rtl", lang: "ar", data: { url: "/pharmacy.html" } });  // م87: الصيدلية
    const chatNote = n => self.registration.showNotification(n > 1 ? "لاقينو — رسائل جديدة" : "لاقينو — رسالة جديدة", { body: n > 1 ? n + " رسائل جديدة في سوق لاقينو" : "لديك رسالة جديدة في سوق لاقينو", tag: CHAT_TAG, renotify: true, icon: ICON, badge: ICON, dir: "rtl", lang: "ar", data: { url: "/market.html#/chats" } });
    const genericNote = () => self.registration.showNotification("لاقينو", { body: "عندك تحديث جديد — افتح التطبيق", tag: GENERIC_TAG, silent: true, icon: ICON, dir: "rtl", lang: "ar", data: { url: "/" } });
    // حالة السيرفر مش معروفة (أوفلاين/فشل الطلب): ممنوع تنبيه «طلب توصيل جديد» من غير أوردر مؤكد — كان بيوصل لكل الحسابات من غير أي طلب.
    if (pending === null) { if (chat > 0) { if (onScreen("/market.html")) return; return chatNote(chat); } if (onScreen("/market.html")) return; return genericNote(); }
    if (pending === 0) {  // browsers require a visible notification per push
      if (porders > 0) { await clear(); if (onScreen("/pharmacy.html")) return; return porderNote(porders); }  // م87: طلب منتجات جديد عند الصيدلية (الجرس يكفي لو اللوحة مفتوحة)
      if (medical > 0) { await clear(); return medicalNote(); }
      if (chat > 0) { await clear(); if (onScreen("/market.html")) return; return chatNote(chat); }
      await self.registration.showNotification("لاقينو", { body: "لا توجد طلبات متاحة الآن", tag: ALERT_TAG, silent: true, icon: ICON, dir: "rtl", lang: "ar" });
      await new Promise(r => setTimeout(r, 2500)); await clear(); return;
    }
    await self.registration.showNotification("لاقينو — طلب توصيل جديد", { body: pending > 1 ? pending + " طلبات توصيل تنتظر قبولك" : "افتح التطبيق لمشاهدة الطلب وقبوله", tag: ALERT_TAG, renotify: true, requireInteraction: true, icon: ICON, badge: ICON, dir: "rtl", lang: "ar", vibrate: [500, 200, 500, 200, 500, 200, 900], data: { url: "/courier.html" } });
    if (medical > 0) await medicalNote();  // do not hide a medical update behind a simultaneous courier alert
    return;
  })());
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const url = (e.notification.data && e.notification.data.url) || "/courier.html", path = new URL(url, location.origin).pathname;
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(cs => {
    const c = cs.find(x => new URL(x.url).pathname === path);
    if (!c) return self.clients.openWindow(url);
    const want = new URL(url, location.origin).href;
    const nav = (new URL(c.url).href === want) ? Promise.resolve() : (c.navigate ? c.navigate(want).catch(() => {}) : Promise.resolve());  // نفس التاب: نوصل للروشتة بعينها مش الصفحة الرئيسية
    return nav.then(() => c.focus());
  }));
});


"use strict";
var PAGE = 20, state = {offset: 0, total: 0, busy: false};
var $ = function (id) { return document.getElementById(id); };
// كل النصوص القادمة من الخادم تُدرج عبر textContent فقط (لا innerHTML) منعًا لحقن HTML.
function h(tag, attrs, kids) {
  var e = document.createElement(tag);
  Object.keys(attrs || {}).forEach(function (k) { if (k === "text") e.textContent = attrs[k]; else if (k.slice(0, 2) === "on") e.addEventListener(k.slice(2), attrs[k]); else e.setAttribute(k, attrs[k]); });
  (kids || []).forEach(function (c) { if (c) e.appendChild(c); });
  return e;
}
var REASONS = [["spam", "مكرر أو إعلان مزعج"], ["scam", "احتيال أو نصب"], ["prohibited", "سلعة أو محتوى ممنوع"], ["wrong_info", "بيانات أو صور مضللة"], ["sold", "تم البيع ولم يُغلق الإعلان"], ["other", "سبب آخر (اكتب التفاصيل)"]];
function socialBox(d) {
  var box = h("div", {class: "cbox"}), out = h("div", {class: "m"}), fav = !!d.is_favorite, reported = !!d.reported;
  if (d.is_owner) return box;
  var fb = h("button", {type: "button", "aria-pressed": fav ? "true" : "false"});
  function paintFav() { fb.textContent = fav ? "♥ في المفضلة (إزالة)" : "♡ أضف للمفضلة"; fb.setAttribute("aria-pressed", fav ? "true" : "false"); }
  paintFav();
  fb.addEventListener("click", function () {
    if (!TOKEN) { out.textContent = ""; out.appendChild(needLogin()); return; }
    api("/api/listings/" + d.id + "/favorite", {method: "POST", body: {on: !fav}}).then(function (r) { fav = r.data.favorite; paintFav(); out.textContent = ""; }).catch(function (e) { out.textContent = e.message; });
  });
  var rb = h("button", {type: "button", text: reported ? "تم إرسال بلاغك" : "إبلاغ عن الإعلان"});
  rb.disabled = reported;
  rb.addEventListener("click", function () {
    if (!TOKEN) { out.textContent = ""; out.appendChild(needLogin()); return; }
    var sel = h("select", {"aria-label": "سبب البلاغ"}, [h("option", {value: "", text: "اختر السبب…"})].concat(REASONS.map(function (x) { return h("option", {value: x[0], text: x[1]}); })));
    var det = h("textarea", {maxlength: "300", placeholder: "تفاصيل (اختياري، إلزامية عند «سبب آخر»)", "aria-label": "تفاصيل البلاغ"});
    var form = h("div", {class: "row"}, [sel, det, h("button", {type: "button", class: "pri", text: "إرسال البلاغ", onclick: function () {
      if (!sel.value) { out.textContent = "اختر سبب البلاغ"; return; }
      api("/api/listings/" + d.id + "/report", {method: "POST", body: {reason: sel.value, details: det.value}}).then(function () { reported = true; form.remove(); rb.textContent = "تم إرسال بلاغك"; rb.disabled = true; out.textContent = "شكرًا، وصل البلاغ للإدارة"; }).catch(function (e) { out.textContent = e.message; });
    }})]);
    box.appendChild(form); rb.disabled = true;
  });
  box.appendChild(h("div", {class: "row"}, [fb, rb])); box.appendChild(out); return box;
}
function favView() {
  var app = $("app"); app.textContent = ""; app.appendChild(h("a", {class: "back", onclick: function () { location.hash = "#/"; }, text: "→ كل الإعلانات"}));
  if (!TOKEN) { app.appendChild(needLogin()); return; }
  app.appendChild(h("h2", {text: "مفضلتي"})); var g = h("div", {class: "grid"}); app.appendChild(g);
  api("/api/my/favorites").then(function (r) {
    if (!r.data.length) { app.appendChild(h("div", {class: "empty", text: "لا توجد إعلانات في المفضلة بعد"})); return; }
    r.data.forEach(function (x) { g.appendChild(card(x)); });
  }).catch(function (e) { app.appendChild(h("div", {class: "err", text: e.message})); });
}
var TOKEN = ""; try { TOKEN = localStorage.getItem("t") || ""; } catch (e) {}
var __API_MS=30000,__apiSig=function(ms){try{if(typeof AbortSignal!=='undefined'&&AbortSignal.timeout)return AbortSignal.timeout(ms);if(typeof AbortController!=='undefined'){var c=new AbortController();setTimeout(function(){c.abort()},ms);return c.signal}}catch(e){}return undefined};
function api(path, opt) {
  opt = opt || {}; var hd = {Accept: "application/json"}; if (TOKEN) hd.Authorization = "Bearer " + TOKEN;
  try { var _rg = localStorage.getItem("rg"); if (_rg) hd["X-Region-Id"] = _rg; } catch (e) {}
  var init = {method: opt.method || "GET", headers: hd, signal: opt.signal || __apiSig(__API_MS)};
  if (opt.body !== undefined) { hd["Content-Type"] = "application/json"; init.body = JSON.stringify(opt.body); }
  return fetch(path, init).catch(function (e) { if (e && e.name === "AbortError") throw new Error("الطلب اتأخر عن الرد، جرّب تاني"); throw e; }).then(function (r) {
    return r.json().catch(function () { return null; }).then(function (d) {
      if (!r.ok) { var er = new Error((d && d.error) || "تعذّر التحميل"); er.status = r.status; if (d && d.code) { er.code = d.code; er.data = d; } throw er; }  /* كود الرد يتسجل دايمًا — كان بيتسجل بس لما الرد فيه code، فالصفحة ما كانتش تفرّق 404 من عطل اتصال */
      return {data: d, total: parseInt(r.headers.get("X-Total-Count") || "0", 10), scope: r.headers.get("X-Laqino-Scope") || ""};
    });
  });
}
/* بوابة المنطقة (region-gate.js): صفحة الإعلان — لو رجعت REGION_REQUIRED أو OUT_OF_REGION بتفتح اختيار المنطقة
   وبتعيد نفس الطلب تلقائيًا بعد ما المستخدم يختار، من غير ريفريش. */
var apiGate = window.LaqRegionGate ? LaqRegionGate.guard(api) : api;
function money(v) { return v == null ? "بدون سعر" : fmtPrice(v); }
function ago(ts) { var d = Math.max(0, Date.now() / 1000 - ts), m = Math.floor(d / 60); if (m < 1) return "الآن"; if (m < 60) return "منذ " + m + " دقيقة"; var hr = Math.floor(m / 60); if (hr < 24) return "منذ " + hr + " ساعة"; return "منذ " + Math.floor(hr / 24) + " يوم"; }
function isFeatured(x) { return !!x && (x.featured === true || x.featured === 1 || x.featured === "1"); }
function img(lid, fid) { return "/api/listings/" + lid + "/images/" + fid; }

function query(offset) {
  var p = [];
  function add(k, v) { if (v !== "" && v != null) p.push(k + "=" + encodeURIComponent(v)); }
  add("q", $("q").value.trim()); add("category_id", $("cat").value); add("region_id", $("reg").value);
  add("condition", $("cond").value); add("sort", $("sort").value); add("min_price", $("min").value); add("max_price", $("max").value);
  add("limit", PAGE); add("offset", offset);
  return "/api/listings?" + p.join("&");
}
function card(x) {
  var ph = x.images.length ? h("img", {src: img(x.id, x.images[0]), alt: "", loading: "lazy"}) : h("span", {text: "بلا صورة"});
  if (x.images.length) { var ld = function () { ph.classList.add("ld"); }; ph.addEventListener("load", ld); ph.addEventListener("error", ld); if (ph.complete && ph.naturalWidth) ld(); }
  var fresh = isFeatured(x) ? h("span", {class: "gold", text: "إعلان"}) : ((Date.now() / 1000 - x.created_at) < 86400 && !x.closed_kind ? h("span", {class: "fresh", text: "جديد الآن"}) : null);
  var tags = [];
  if (x.closed_kind) tags.push(h("span", {class: "tag closed", text: x.closed_kind === "sold" ? "تم البيع" : "تم التأجير"}));
  var seller = x.seller ? h("div", {class: "seller-only", text: x.seller}) : null;
  return h("div", {class: "card" + (isFeatured(x) ? " featured-card" : ""), role: "link", tabindex: "0", onclick: function () { location.hash = "#/l/" + x.id; }, onkeydown: function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); location.hash = "#/l/" + x.id; } }}, [
    h("div", {class: "ph"}, [ph, fresh]),
    h("div", {class: "b"}, [h("p", {class: "t", text: x.title}), h("div", {class: "p", text: money(x.price)}), h("div", {}, tags), seller])
  ]);
}
function featCard(x) {
  var ph = x.images.length ? h("img", {src: img(x.id, x.images[0]), alt: ""}) : h("span", {text: "بلا صورة"});
  if (x.images.length) { var ld = function () { ph.classList.add("ld"); }; ph.addEventListener("load", ld); ph.addEventListener("error", ld); if (ph.complete && ph.naturalWidth) ld(); }
  var open = function () { location.hash = "#/l/" + x.id; };
  return h("div", {class: "fc", role: "link", tabindex: "0", "aria-label": "إعلان مميز: " + x.title, onclick: open, onkeydown: function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); open(); } }}, [h("div", {class: "in"}, [
    h("div", {class: "ph"}, [ph, h("span", {class: "star", text: "★ مميز"})]),
    h("div", {class: "bd"}, [h("div", {class: "ft", text: x.title}), h("div", {class: "fr"}, [h("div", {class: "fp", text: money(x.price)}), h("div", {class: "fm", text: ago(x.created_at)})])])
  ])]);
}
function loadFeatured() {
  api(query(0) + "&featured=1").then(function (r) {
    var app = $("app"), g = $("grid"); if (!g || !r.data.length || $("feat")) return;
    var row = h("div", {class: "feat-row"}); r.data.slice(0, 12).forEach(function (x) { row.appendChild(featCard(x)); });
    app.insertBefore(h("section", {id: "feat", class: "feat", "aria-label": "الإعلانات المميزة"}, [h("h2", {text: "إعلانات مميزة"}), row]), g);
  }).catch(function () {});
}
function list(reset) {
  if (state.busy) { if (reset) state.pendingReset = true; return; }  /* تغيير فلتر وقت تحميل شغّال كان بيتـرمي بصمت (فلتر جديد ونتايج قديمة) — بقى يتنفذ بعد ما التحميل يخلص */
  state.busy = true;
  var app = $("app"); if (reset) { state.offset = 0; app.textContent = ""; app.appendChild(h("div", {class: "grid", id: "grid"})); app.appendChild(h("div", {id: "foot"})); }
  api(query(state.offset)).then(function (r) {
    var g = $("grid"); if (!g) return;
    r.data.forEach(function (x) { g.appendChild(card(x)); }); state.offset += r.data.length; state.total = r.total;
    var foot = $("foot"); foot.textContent = "";
    if (!state.total && r.scope === "none") foot.appendChild(h("div", {class: "empty need-region", id: "needRegion"}, [h("b", {text: "اختار منطقتك الأول"}), h("p", {text: "عشان نوريك إعلانات منطقتك. اختار المحافظة من القائمة، أو من الصفحة الرئيسية."}), h("button", {type: "button", class: "pri", text: "اختار منطقتك", onclick: function () { var s = $("reg"); s.scrollIntoView({block: "center"}); s.focus(); try { if (s.showPicker) s.showPicker(); } catch (e) {} }}), h("a", {href: "/", text: "الصفحة الرئيسية", style: "display:block;margin-top:10px"})]));
    else if (!state.total) foot.appendChild(h("div", {class: "empty", text: "لا توجد إعلانات مطابقة"}));
    else if (state.offset < state.total) foot.appendChild(h("button", {id: "more", class: "pri", onclick: function () { list(false); }, text: "عرض المزيد (" + (state.total - state.offset) + ")"}));
  }).catch(function (e) { var f = $("foot"); if (f) { f.textContent = ""; f.appendChild(h("div", {class: "err", text: e.message})); } }).then(function () { state.busy = false; if (state.pendingReset) { state.pendingReset = false; list(true); } });
}
function needLogin() { const next=location.pathname+location.search+location.hash; return h("div", {class: "m"}, [document.createTextNode("سجّل الدخول أولًا للمتابعة. "), h("a", {href: "/?account=1&next="+encodeURIComponent(next), text: "تسجيل الدخول / إنشاء حساب"})]); }
function contactBox(d) {
  var box = h("div", {class: "cbox"}), out = h("div", {class: "m"});
  if (d.is_owner) {
    var sel = h("select", {"aria-label": "طريقة تواصل المشترين"}, [h("option", {value: "both", text: "محادثة داخل التطبيق + الرقم"}), h("option", {value: "chat", text: "محادثة داخل التطبيق فقط (الرقم مخفي)"}), h("option", {value: "phone", text: "الرقم فقط"})]);
    sel.value = d.contact_mode || "both"; box.appendChild(h("div", {class: "m", text: "طريقة تواصل المشترين معك:"})); box.appendChild(sel);
    box.appendChild(h("button", {class: "pri", text: "حفظ", onclick: function () { var btn = this; btn.disabled = true; api("/api/listings/" + d.id + "/contact-mode", {method: "POST", body: {mode: sel.value}}).then(function () { d.contact_mode = sel.value; var fresh = contactBox(d); if (box.parentNode) box.parentNode.replaceChild(fresh, box); fresh.lastChild.textContent = "تم الحفظ"; }).catch(function (e) { btn.disabled = false; out.textContent = e.message; }); }}));  /* "تم الحفظ" كانت بتطلع والخيارات المعروضة فضلة على الوضع القديم — بنعيد بناء الخيارات من الوضع الجديد */
    box.appendChild(out); return box;
  }
  var mode = d.contact_mode || "both";
  if (mode !== "phone") box.appendChild(h("button", {class: "pri", text: "راسل البائع", onclick: function () {
    if (!TOKEN) { out.textContent = ""; out.appendChild(needLogin()); return; }
    api("/api/listings/" + d.id + "/chat", {method: "POST"}).then(function (r) { location.hash = "#/chat/" + r.data.thread_id; }).catch(function (e) { out.textContent = e.message; });
  }}));
  if (mode !== "chat") box.appendChild(h("button", {class: "alt", text: "إظهار رقم البائع", onclick: function () {
    if (!TOKEN) { out.textContent = ""; out.appendChild(needLogin()); return; }
    api("/api/listings/" + d.id + "/contact").then(function (r) { out.textContent = ""; var ph = String(r.data.phone || ""); out.appendChild(/^[0-9+]+$/.test(ph) ? h("a", {href: "tel:" + ph}, [document.createTextNode(r.data.seller + " — "), h("span", {dir: "ltr", text: ph})]) : h("span", {}, [document.createTextNode(r.data.seller + " — "), h("span", {dir: "ltr", text: ph})])); }).catch(function (e) { out.textContent = e.message; });
  }}));
  box.appendChild(out); return box;
}
function b64u(x) { x = (x + "=".repeat((4 - x.length % 4) % 4)).replace(/-/g, "+").replace(/_/g, "/"); return Uint8Array.from(atob(x), function (c) { return c.charCodeAt(0); }); }
function pushState() {
  if (typeof navigator === "undefined" || !navigator.serviceWorker || typeof PushManager === "undefined" || typeof Notification === "undefined") return Promise.resolve("unsupported");
  if (Notification.permission === "denied") return Promise.resolve("denied");
  return navigator.serviceWorker.ready.then(function (r) { return r.pushManager.getSubscription(); }).then(function (s) { return s ? "on" : "off"; }).catch(function () { return "off"; });
}
function pushBox() {
  var box = h("div", {class: "cbox"}), msg = h("div", {class: "m"});
  function paint() {
    pushState().then(function (st) {
      box.textContent = "";
      if (st === "on") { box.appendChild(h("div", {class: "m", text: "إشعارات الرسائل مفعّلة على هذا الجهاز"})); box.appendChild(h("button", {text: "إيقاف", onclick: off})); }
      else if (st === "off") box.appendChild(h("button", {text: "تفعيل إشعارات الرسائل", onclick: on}));
      else box.appendChild(h("div", {class: "m", text: st === "denied" ? "الإشعارات محظورة من إعدادات المتصفح لهذا الموقع" : "هذا المتصفح لا يدعم الإشعارات (على الآيفون: أضف التطبيق للشاشة الرئيسية أولًا)"}));
      box.appendChild(msg);
    });
  }
  function on() {
    Notification.requestPermission().then(function (p) {
      if (p !== "granted") throw new Error("لم يتم السماح بالإشعارات من إعدادات المتصفح");
      return Promise.all([navigator.serviceWorker.ready, api("/api/push/key")]);
    }).then(function (x) { return x[0].pushManager.subscribe({userVisibleOnly: true, applicationServerKey: b64u(x[1].data.key)}); })
      .then(function (sub) { return api("/api/push/subscribe", {method: "POST", body: {endpoint: sub.endpoint}}); })
      .then(function () { msg.textContent = "تم تفعيل إشعارات الرسائل"; paint(); }).catch(function (e) { msg.textContent = e.message || "تعذّر التفعيل"; paint(); });
  }
  function off() {
    navigator.serviceWorker.ready.then(function (r) { return r.pushManager.getSubscription(); }).then(function (sub) {
      if (!sub) return; return api("/api/push/unsubscribe", {method: "POST", body: {endpoint: sub.endpoint}}).then(function () { return sub.unsubscribe(); });
    }).then(paint).catch(function (e) { msg.textContent = e.message || "تعذّر الإيقاف"; });
  }
  paint(); return box;
}
var poll = null; function stopPoll() { if (poll) { clearInterval(poll); poll = null; } }
function chatsView() {
  var app = $("app"); app.textContent = ""; app.appendChild(h("a", {class: "back", onclick: function () { location.hash = "#/"; }, text: "→ كل الإعلانات"}));
  if (!TOKEN) { app.appendChild(needLogin()); return; }
  app.appendChild(h("h2", {text: "محادثاتي"})); app.appendChild(pushBox()); var box = h("div"); app.appendChild(box);
  api("/api/chats").then(function (r) {
    if (!r.data.length) { box.appendChild(h("div", {class: "empty", text: "لا توجد محادثات بعد"})); return; }
    r.data.forEach(function (t) { box.appendChild(h("div", {class: "card", style: "margin-bottom:8px;padding:10px", onclick: function () { location.hash = "#/chat/" + t.id; }}, [h("div", {class: "t", text: t.listing_title}), h("div", {class: "m", text: t.other_name + (t.unread ? " — " + t.unread + " جديدة" : "")}), h("div", {class: "m", text: t.last ? t.last.body : "لا رسائل"})])); });
  }).catch(function (e) { box.appendChild(h("div", {class: "err", text: e.message})); });
}
function chatImg(tid, mid, box) {
  fetch("/api/chats/" + tid + "/images/" + mid, {headers: {Authorization: "Bearer " + TOKEN}}).then(function (r) { if (!r.ok) throw 0; return r.blob(); }).then(function (b) {
    var u = URL.createObjectURL(b), im = h("img", {class: "ci", src: u, alt: "صورة", onclick: function () { window.open(u, "_blank"); }}); box.insertBefore(im, box.firstChild);
  }).catch(function () { box.insertBefore(h("div", {class: "ph", text: "تعذّر تحميل الصورة"}), box.firstChild); });
}
function shrinkImg(file, cb, fail) {  // تصغير في المتصفح (حتى 1280px، JPEG) قبل الرفع
  var rd = new FileReader();
  rd.onerror = function () { fail("تعذّر قراءة الصورة"); };
  rd.onload = function () {
    var im = new Image();
    im.onerror = function () { fail("الصورة غير مدعومة، جرّب JPG أو PNG"); };
    im.onload = function () {
      var k = Math.min(1, 1280 / Math.max(im.width, im.height)), cv = document.createElement("canvas");
      cv.width = Math.max(1, Math.round(im.width * k)); cv.height = Math.max(1, Math.round(im.height * k));
      cv.getContext("2d").drawImage(im, 0, 0, cv.width, cv.height);
      cb(cv.toDataURL("image/jpeg", 0.82).split(",")[1]);
    };
    im.src = rd.result;
  };
  rd.readAsDataURL(file);
}
function chatView(id) {
  var app = $("app"), last = 0, title = h("h2", {class: "chat-listing-title"}), listingLink = h("a", {class: "chat-listing-link", text: "عرض الإعلان"}), context = h("div", {class: "chat-context"}), note = h("div", {class: "m chat-note"}), reportNotice = h("div", {class: "m chat-report-notice", "aria-live": "polite"}), list = h("div", {class: "msgs chat-messages"}), inp = h("textarea", {class: "chat-input", maxlength: "1000", "aria-label": "اكتب رسالة", placeholder: "اكتب رسالتك هنا…"}), blockBtn = h("button", {text: "حظر"}), th = null;
  app.textContent = ""; app.appendChild(h("a", {class: "back", onclick: function () { location.hash = "#/chats"; }, text: "→ محادثاتي"}));
  if (!TOKEN) { app.appendChild(needLogin()); return; }
  function add(ms) { ms.forEach(function (m) { last = Math.max(last, m.id); var b = h("div", {class: "msg" + (m.mine ? " mine" : "")}); if (m.body) b.appendChild(h("span", {text: m.body})); if (m.image) chatImg(id, m.id, b); list.appendChild(b); }); if (ms.length) list.scrollTop = list.scrollHeight; }
  function state(t) { th = t; title.textContent = "المحادثة بخصوص: " + t.listing_title; listingLink.setAttribute("href", "/market.html#/l/" + t.listing_id); blockBtn.textContent = t.blocked_by_me ? "رفع الحظر" : "حظر"; blockBtn.disabled = t.blocked && !t.blocked_by_me; note.textContent = t.blocked ? "المحادثة موقوفة" : (t.listing_status !== "approved" ? "الإعلان لم يعد متاحًا" : ""); }
  function load() { return api("/api/chats/" + id + "?after=" + last).then(function (r) { state(r.data.thread); add(r.data.messages); }).catch(function (e) { note.textContent = e.message; }); }
  var send = h("button", {class: "pri", text: "إرسال", onclick: function () { var v = inp.value.trim(); if (!v) return; api("/api/chats/" + id + "/messages", {method: "POST", body: {text: v}}).then(function () { inp.value = ""; note.textContent = ""; return load(); }).catch(function (e) { note.textContent = e.message; }); }});
  blockBtn.addEventListener("click", function () { api("/api/chats/" + id + "/block", {method: "POST", body: {block: !(th && th.blocked_by_me)}}).then(load).catch(function (e) { note.textContent = e.message; }); });
  var rep = h("button", {text: "إبلاغ", onclick: function () { var why = window.prompt("سبب البلاغ"); if (!why) return; reportNotice.textContent = "جارٍ إرسال البلاغ…"; api("/api/chats/" + id + "/report", {method: "POST", body: {reason: why}}).then(function () { reportNotice.textContent = "تم إرسال البلاغ للإدارة"; }).catch(function (e) { reportNotice.textContent = e.message; }); }});
  var file = h("input", {type: "file", accept: "image/jpeg,image/png,image/*", style: "display:none", "aria-label": "اختر صورة"});
  var pic = h("button", {text: "📷 صورة", onclick: function () { file.click(); }});
  file.addEventListener("change", function () {
    var f = file.files && file.files[0]; file.value = ""; if (!f) return;
    note.textContent = "جارٍ إرسال الصورة…"; pic.disabled = true;
    shrinkImg(f, function (b64) {
      var cap = inp.value.trim();
      api("/api/chats/" + id + "/images", {method: "POST", body: {data: b64, text: cap}}).then(function () { inp.value = ""; note.textContent = ""; return load(); }).catch(function (e) { note.textContent = e.message; }).then(function () { pic.disabled = false; });
    }, function (m) { note.textContent = m; pic.disabled = false; });
  });
  context.appendChild(title); context.appendChild(listingLink); app.appendChild(context); [list, inp, h("div", {class: "row chat-actions"}, [send, pic, file, blockBtn, rep]), note, reportNotice].forEach(function (e) { app.appendChild(e); });
  load(); poll = setInterval(function () { if (!document.hidden) load(); }, 5000);
}
function detail(id) {
  var app = $("app"); app.textContent = ""; app.appendChild(h("div", {class: "empty", text: "جارٍ التحميل…"}));
  apiGate("/api/listings/" + id).then(function (r) {
    var d = r.data, box = h("div", {class: "det"}), main = h("img", {class: "main", alt: ""}), thumbs = h("div", {class: "thumbs"});
    if (d.images.length) {
      main.src = img(d.id, d.images[0]); box.appendChild(main);
      var cur = 0, cnt = h("div", {class: "cnt"});
      var show = function (i) { cur = (i + d.images.length) % d.images.length; main.src = img(d.id, d.images[cur]); Array.prototype.forEach.call(thumbs.children, function (c, k) { c.className = k === cur ? "on" : ""; }); cnt.textContent = d.images.length > 1 ? "الصورة " + (cur + 1) + " من " + d.images.length : ""; };
      if (d.images.length > 1) d.images.forEach(function (f, i) { var t = h("img", {src: img(d.id, f), alt: "", class: i ? "" : "on", onclick: function () { show(i); }}); thumbs.appendChild(t); });
      var sx = null, didSwipe = false, swipeReset = 0;
      main.setAttribute("tabindex", "0"); main.setAttribute("role", "button"); main.setAttribute("aria-label", "افتح معرض صور الإعلان");
      main.addEventListener("touchstart", function (e) { sx = e.touches[0].clientX; didSwipe = false; }, {passive: true});
      main.addEventListener("touchend", function (e) {
        if (sx == null || d.images.length < 2) { sx = null; return; }
        var dx = e.changedTouches[0].clientX - sx; sx = null;
        if (Math.abs(dx) > 40) { didSwipe = true; clearTimeout(swipeReset); swipeReset = setTimeout(function () { didSwipe = false; }, 650); show(cur + (dx < 0 ? 1 : -1)); }
      }, {passive: true});
      main.addEventListener("click", function () { if (didSwipe) { didSwipe = false; return; } openGallery(); });
      main.addEventListener("keydown", function (e) { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); openGallery(); } });
      function openGallery() {
        var oldOverflow = document.body.style.overflow, zoomed = false, sx = null;
        var photo = h("img", {class: "lb-photo", src: img(d.id, d.images[cur]), alt: "صورة " + (cur + 1) + " من " + d.images.length});
        var count = h("div", {class: "lb-count", "aria-live": "polite"});
        var strip = h("div", {class: "lb-thumbs", "aria-label": "صور الإعلان"});
        var prev = h("button", {type: "button", class: "lb-prev", text: "السابق", "aria-label": "الصورة السابقة"});
        var next = h("button", {type: "button", class: "lb-next", text: "التالي", "aria-label": "الصورة التالية"});
        var zoom = h("button", {type: "button", class: "lb-zoom", text: "تكبير", "aria-label": "تكبير الصورة"});
        var closeBtn = h("button", {type: "button", class: "lb-close", text: "إغلاق", "aria-label": "إغلاق معرض الصور"});
        var controls = h("div", {class: "lb-controls"}, [prev, zoom, next]);
        var lb = h("div", {class: "lb", role: "dialog", "aria-modal": "true", "aria-label": "معرض صور الإعلان"}, [closeBtn, count, photo, controls, strip]);
        function paintGallery() {
          photo.src = img(d.id, d.images[cur]);
          photo.alt = "صورة " + (cur + 1) + " من " + d.images.length;
          count.textContent = "الصورة " + (cur + 1) + " من " + d.images.length;
          prev.disabled = next.disabled = d.images.length < 2;
          Array.prototype.forEach.call(strip.children, function (node, index) {
            node.classList.toggle("on", index === cur);
            if (index === cur) node.setAttribute("aria-current", "true");
            else node.removeAttribute("aria-current");
          });
          var active = strip.children[cur];
          if (active && active.scrollIntoView) active.scrollIntoView({block: "nearest", inline: "center"});
        }
        function move(step) { if (d.images.length > 1) { cur = (cur + step + d.images.length) % d.images.length; show(cur); paintGallery(); } }
        function close() {
          if (!lb.parentNode) return;
          lb.remove(); document.body.style.overflow = oldOverflow;
          document.removeEventListener("keydown", onKey);
          main.focus && main.focus();
        }
        function onKey(e) {
          if (e.key === "Escape") { e.preventDefault(); close(); }
          else if (e.key === "ArrowRight") { e.preventDefault(); move(1); }
          else if (e.key === "ArrowLeft") { e.preventDefault(); move(-1); }
          else if (e.key === "Tab") {
            var focusable = lb.querySelectorAll('button:not([disabled]),a[href],input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex="-1"])');
            if (!focusable.length) { e.preventDefault(); return; }
            var first = focusable[0], last = focusable[focusable.length - 1];
            if (!lb.contains(document.activeElement)) { e.preventDefault(); first.focus(); }
            else if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
            else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
          }
        }
        prev.addEventListener("click", function (e) { e.stopPropagation(); move(-1); });
        next.addEventListener("click", function (e) { e.stopPropagation(); move(1); });
        zoom.addEventListener("click", function (e) { e.stopPropagation(); zoomed = !zoomed; photo.classList.toggle("zoomed", zoomed); lb.classList.toggle("zoomed", zoomed); zoom.textContent = zoomed ? "تصغير" : "تكبير"; });
        closeBtn.addEventListener("click", function (e) { e.stopPropagation(); close(); });
        lb.addEventListener("click", function (e) { if (e.target === lb) close(); });
        photo.addEventListener("click", function (e) { e.stopPropagation(); });
        photo.addEventListener("touchstart", function (e) { sx = e.touches[0].clientX; }, {passive: true});
        photo.addEventListener("touchend", function (e) {
          if (sx == null || zoomed || d.images.length < 2) return;
          var dx = e.changedTouches[0].clientX - sx; sx = null;
          if (Math.abs(dx) > 45) move(dx < 0 ? 1 : -1);
        }, {passive: true});
        d.images.forEach(function (file, index) {
          var thumb = h("button", {type: "button", class: "lb-thumb" + (index === cur ? " on" : ""), "aria-label": "عرض الصورة " + (index + 1)}, [
            h("img", {src: img(d.id, file), alt: ""})
          ]);
          thumb.addEventListener("click", function (e) { e.stopPropagation(); cur = index; show(cur); paintGallery(); });
          strip.appendChild(thumb);
        });
        document.body.style.overflow = "hidden";
        document.body.appendChild(lb);
        document.addEventListener("keydown", onKey);
        paintGallery();
        closeBtn.focus();
      }
      box.appendChild(cnt); show(0); box.appendChild(thumbs);
    }
    box.appendChild(h("h2", {text: d.title})); box.appendChild(h("div", {class: "p", text: money(d.price)}));
    var tags = h("div", {}); if (isFeatured(d)) tags.appendChild(h("span", {class: "tag gold", text: "★ مميز"})); if (d.condition) tags.appendChild(h("span", {class: "tag " + (d.condition === "new" ? "new" : "used"), text: d.condition === "new" ? "جديد" : "مستعمل"})); if (d.negotiable) tags.appendChild(h("span", {class: "tag neg", text: "قابل للتفاوض"})); box.appendChild(tags);
    box.appendChild(h("div", {class: "m", text: d.category.map(function (c) { return c.name; }).join(" ‹ ") + " — " + d.region.map(function (c) { return c.name; }).join(" ‹ ")}));
    var tb = h("table"); d.fields.forEach(function (f) { if (f.type !== "price") tb.appendChild(h("tr", {}, [h("td", {text: f.label}), h("td", {text: String(f.value)})])); });
    tb.appendChild(h("tr", {}, [h("td", {text: "البائع"}), h("td", {text: d.seller})])); box.appendChild(tb);
    if (d.description) box.appendChild(h("p", {text: d.description, style: "white-space:pre-wrap"}));
    box.appendChild(h("div", {class: "m", text: "نُشر " + ago(d.created_at)}));
    var shareUrl = location.origin + "/share/listing/" + d.id;
    var shareText = ["شوف الإعلان ده على سوق لاقينو:", d.title, money(d.price), shareUrl].join(String.fromCharCode(10));
    box.appendChild(h("a", {class: "share-whatsapp", href: "https://wa.me/?text=" + encodeURIComponent(shareText), target: "_blank", rel: "noopener", text: "مشاركة الإعلان على واتساب"}));
    box.appendChild(contactBox(d)); box.appendChild(socialBox(d));
    app.textContent = ""; app.appendChild(h("a", {class: "back", onclick: function () { history.length > 1 ? history.back() : (location.hash = "#/"); }, text: "→ رجوع"})); app.appendChild(box);
    document.title = d.title + " — سوق لاقينو"; window.scrollTo(0, 0);
  }).catch(function (e) {
    /* كل فشل كان بيقول «الإعلان غير موجود أو غير متاح» — حتّى الشبكة القاطعة أو عطل السيرفر. */
    var st = e && e.status;
    var text = st === 404 ? "الإعلان غير موجود أو غير متاح" : st === 403 ? ((e && e.message) || "الإعلان مش متاح لمنطقتك") : "تعذّر تحميل الإعلان — راجع الاتصال وجرّب تاني";
    app.textContent = ""; app.appendChild(h("div", {class: "err", text: text}));
    if (st !== 404 && st !== 403) app.appendChild(h("button", {class: "pri", text: "جرّب تاني", onclick: function () { detail(id); }}));
    app.appendChild(h("a", {class: "back", onclick: function () { location.hash = "#/"; }, text: "→ كل الإعلانات"}));
  });
}
function chrome(show) { var display = show ? "" : "none"; $("filters").style.display = display; $("q").style.display = display; $("mychats").style.display = display; $("myfav").style.display = display; var searchRow = document.querySelector(".market-search-row"); if (searchRow) searchRow.style.display = display; }
function route() { stopPoll(); var m = /^#\/l\/(\d+)$/.exec(location.hash), ch = /^#\/chat\/(\d+)$/.exec(location.hash); if (m) { chrome(false); detail(m[1]); } else if (ch) { chrome(false); chatView(ch[1]); } else if (location.hash === "#/chats") { chrome(false); chatsView(); } else if (location.hash === "#/fav") { chrome(false); favView(); } else { chrome(true); document.title = "سوق لاقينو"; list(true); } }  /* loadFeatured (96-102) مكتوبة ومش مستدعاة: قسم «إعلانات مميزة» ميت في صفحة السوق. ما اتوصلتش لأن tests/test_phase_marketplace_ad_management.py بيثبت إن صفحة السوق بكارات فردية بلا رف مميز — القرار للمالك. */
function fillCats() {
  api("/api/categories?section=souq").then(function (r) {
    r.data.filter(function (c) { return c.parent_id != null; }).forEach(function (c) { $("cat").appendChild(h("option", {value: c.id, text: c.name_ar})); });
  }).catch(function () {});
}
var REGIONS_TREE = null;
function pool(items, limit, fn) {  // تشغيل المهام بالتوازي بحد أقصى limit
  var i = 0, out = [], runners = [];
  function next() { if (i >= items.length) return Promise.resolve(); var k = i++; return Promise.resolve(fn(items[k], k)).then(function (v) { out[k] = v; return next(); }); }
  for (var j = 0; j < Math.min(limit, items.length); j++) runners.push(next());
  return Promise.all(runners).then(function () { return out; });
}
function paintRegions(list) { var sel = $("reg"); if (!sel) return; list.forEach(function (r) { sel.appendChild(h("option", {value: r.id, text: r.label})); }); }
function fillRegions() {
  /* فلتر المنطقة كان بيجيب مراكز أول محافظة بس (مستوى واحد) — أي محافظة تانية ما كانتش في الفلتر.
     بقى الشجرة كاملة: كل المحافظات ومراكزها، 6 طلبات مع بعض، ومرة واحدة وبتتحفظ في الذاكرة. */
  if (REGIONS_TREE) { paintRegions(REGIONS_TREE); return; }
  api("/api/regions").then(function (r) {
    var govs = (r.data || []).filter(function (g) { return g.parent_id != null; });
    return pool(govs, 6, function (g) { return api("/api/regions?parent_id=" + g.id).then(function (x) { return {g: g, kids: (x && x.data) || []}; }); });
  }).then(function (groups) {
    REGIONS_TREE = [];
    groups.forEach(function (grp) {
      if (grp.kids.length) grp.kids.forEach(function (k) { REGIONS_TREE.push({id: k.id, label: grp.g.name_ar + " / " + k.name_ar}); });
      else REGIONS_TREE.push({id: grp.g.id, label: grp.g.name_ar});
    });
    paintRegions(REGIONS_TREE);
  }).catch(function () {});
}
var timer; function soon() { clearTimeout(timer); timer = setTimeout(function () { if (!/^#\/l\//.test(location.hash)) list(true); }, 350); }
["q", "min", "max"].forEach(function (i) { $(i).addEventListener("input", soon); });
["cat", "reg", "cond", "sort"].forEach(function (i) { $(i).addEventListener("change", function () { if (/^#\/l\//.test(location.hash)) location.hash = "#/"; else list(true); }); });
if (typeof navigator !== "undefined" && navigator.serviceWorker) window.addEventListener("load", function () { navigator.serviceWorker.register("/sw.js").catch(function () {}); });
$("mychats").addEventListener("click", function () { location.hash = "#/chats"; }); $("myfav").addEventListener("click", function () { location.hash = "#/fav"; }); window.addEventListener("hashchange", route); /* الموقع الموحد: لو للمستخدم منطقة محفوظة (يدويًا أو بالـGPS) تُحدَّد تلقائيًا في فلتر المنطقة؛ ويقدر يرجع لـ«كل المناطق». */
function myRegion() { try { var id = +localStorage.getItem("rg") || 0; if (!id) return; var o = h("option", {value: id, text: "منطقتي: " + (localStorage.getItem("rgn") || "المحفوظة")}); $("reg").insertBefore(o, $("reg").children[1] || null); $("reg").value = String(id); } catch (e) {} }
myRegion(); fillCats(); fillRegions(); route();

/* لاقينو: سلة واحدة موحّدة محفوظة في localStorage (مفتاح laq_cart_v1) تعيش مع التنقل بين الصفحات وإعادة التحميل، وتشتغل في الشل الرئيسي وshops/shop/pharmacy.
   لا منطق أجرة/عمولة/دليفري هنا: بس تخزين الأصناف + شريط السلة العايم (#pcbar). الإرسال الفعلي لسه بنفس المسارات القديمة (/shops/<id>/order و/medical/pharmacies/<id>/order)
   والأسعار الحقيقية بيحسبها الخادم عند الإرسال. الحالة: {v:1, shops:{<id>:{name,at,lines:{<key>:{item_id,name,p,q,option_ids,options}}}}, pharm:{ph,pn,at,it:{<offer_id>:{t,p,q}}}}.
   كل كتابة قراءة-ثم-تعديل-ثم-كتابة لجزء واحد فقط (تبويبين مفتوحين ما يمسحوش بعض). تنتهي صلاحية أي مجموعة بعد 12 ساعة بلا تعديل. */
(function () {
  if (window.LaqCart) return;
  // السلة لكل حساب لوحده: المفتاح laq_cart_v1:<user_id> (أو :guest قبل الدخول).
  // قبل كده كان مفتاح واحد عام، فحساب B على نفس المتصفح كان يشوف سلة A ويبعتها.
  var K0 = 'laq_cart_v1', OWN = 'laq_cart_uid', TTL = 12 * 3600 * 1000, QMAX = 50, PMAX = 50, lastJson = null;  // PMAX 50 زي سقف كمية الصيدلية في فلاتر (كان 20)
  function owner() { try { return localStorage.getItem(OWN) || 'guest'; } catch (e) { return 'guest'; } }
  function K() { return K0 + ':' + owner(); }
  // ترجمة نص الواجهة لما اللغة إنجليزي (i18n.js بيوفّر window.LQ.tr).
  function T(x) { try { return window.LQ && window.LQ.tr ? window.LQ.tr(x) : x; } catch (e) { return x; } }
  // النسخة القديمة (مفتاح واحد بلا حساب) بتتنقل لمفتاح الضيف مرة واحدة بدل
  // ما تتمسح — نفس قرار الموبايل: سلة قديمة بتتبنّى لأول حساب يدخل الجهاز.
  // ولو فيه سلة ضيف محفوظة أصلًا القديمة ما تدوسش عليها (مفيش overwrite)،
  // والـK0 بيتشال بعد النقل عشان كل جلسة ضيف ما تعيدش التبنّي.
  try {
    var _old = localStorage.getItem(K0);
    if (_old) {
      if (!localStorage.getItem(OWN)) {
        localStorage.setItem(OWN, 'guest');
        if (!localStorage.getItem(K0 + ':guest')) localStorage.setItem(K0 + ':guest', _old);
      }
      localStorage.removeItem(K0);
    }
  } catch (e) {}
  var num = function (x) { x = +x; return isFinite(x) ? x : 0; };
  function read() {
    var s = { v: 1, shops: {}, pharm: null }, raw = null;
    try { raw = JSON.parse(localStorage.getItem(K()) || 'null'); } catch (e) { raw = null; }
    if (!raw || raw.v !== 1) return s;
    var now = Date.now(), live = function (g) { return g && now - num(g.at) < TTL; };
    Object.keys(raw.shops || {}).forEach(function (id) {
      var g = raw.shops[id]; if (!/^\d{1,9}$/.test(id) || !live(g) || !g.lines) return;
      var lines = {}; Object.keys(g.lines).forEach(function (k) {
        var x = g.lines[k], q = Math.floor(num(x && x.q)), p = num(x && x.p);
        if (!x || q < 1 || q > QMAX || p <= 0 || !(+x.item_id > 0)) return;
        lines[String(k).slice(0, 80)] = { item_id: +x.item_id, name: String(x.name || '').slice(0, 200), p: p, q: q, option_ids: Array.isArray(x.option_ids) ? x.option_ids.map(Number).filter(isFinite) : [], options: Array.isArray(x.options) ? x.options : [] };
      });
      if (Object.keys(lines).length) s.shops[id] = { name: String(g.name || '').slice(0, 120), at: num(g.at), lines: lines };
    });
    var p = raw.pharm;
    if (p && live(p) && +p.ph > 0 && p.it) {
      var it = {}; Object.keys(p.it).forEach(function (id) { var x = p.it[id], q = Math.floor(num(x && x.q)); if (x && /^\d{1,12}$/.test(id) && q >= 1 && q <= PMAX && num(x.p) > 0) it[id] = { t: String(x.t || '').slice(0, 200), p: num(x.p), q: q }; });
      if (Object.keys(it).length) s.pharm = { ph: +p.ph, pn: String(p.pn || '').slice(0, 120), at: num(p.at), it: it };
    }
    return s;
  }
  function write(s) { try { var j = JSON.stringify(s); if (j !== lastJson) { localStorage.setItem(K(), j); lastJson = j; } } catch (e) {} bar(); }
  var money = function (x) { return Math.round(x * 100) / 100; };
  var fmt = function (x) { return Number(x).toLocaleString('ar-EG'); };
  var esc = function (x) { return String(x == null ? '' : x).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); };
  function groups() {
    var s = read(), out = [];
    Object.keys(s.shops).forEach(function (id) {
      var ls = Object.keys(s.shops[id].lines).map(function (k) { return s.shops[id].lines[k]; });
      out.push({ type: 'shop', id: +id, name: s.shops[id].name || ('محل #' + id), n: ls.reduce(function (a, x) { return a + x.q; }, 0), total: money(ls.reduce(function (a, x) { return a + x.p * x.q; }, 0)) });
    });
    if (s.pharm) { var ps = Object.keys(s.pharm.it).map(function (k) { return s.pharm.it[k]; }); out.push({ type: 'pharm', id: s.pharm.ph, name: s.pharm.pn, n: ps.reduce(function (a, x) { return a + x.q; }, 0), total: money(ps.reduce(function (a, x) { return a + x.p * x.q; }, 0)) }); }
    return out;
  }
  var C = {
    shopLines: function (sid) { var g = read().shops[String(sid)]; return g ? g.lines : {}; },
    saveShop: function (sid, lines, name) {
      var s = read(), k = String(sid), keys = Object.keys(lines || {});
      if (!keys.length) delete s.shops[k]; else s.shops[k] = { name: name || (s.shops[k] && s.shops[k].name) || '', at: Date.now(), lines: JSON.parse(JSON.stringify(lines)) };
      write(s);
    },
    setShopName: function (sid, name) { var s = read(), g = s.shops[String(sid)]; if (g && name && g.name !== name) { g.name = name; write(s); } },
    clearShop: function (sid) { var s = read(); delete s.shops[String(sid)]; write(s); },
    getPharm: function () { var p = read().pharm; return p ? { ph: p.ph, pn: p.pn, it: p.it } : null; },
    setPharm: function (pc) { var s = read(); if (!pc || !pc.ph || !Object.keys(pc.it || {}).length) s.pharm = null; else { var same = s.pharm && JSON.stringify([s.pharm.ph, s.pharm.pn, s.pharm.it]) === JSON.stringify([pc.ph, pc.pn, pc.it]); s.pharm = { ph: +pc.ph, pn: pc.pn || '', at: same ? s.pharm.at : Date.now(), it: JSON.parse(JSON.stringify(pc.it)) }; } write(s); },
    groups: groups, bar: bar, owner: owner,
    /// ربط السلة بالحساب الحالي. القاعدة زي فلاتر: سلة الضيف بتكمّل مع أول
    /// حساب يدخل، وسلة حساب تاني بتتشال من الجهاز، والضيف ما بيشوفش سلة حساب.
    setOwner: function (uid) {
      var next = (uid == null || uid === '') ? 'guest' : String(uid).slice(0, 40);
      var prev = owner();
      if (next === prev) return;
      var prevRaw = null;
      try { prevRaw = localStorage.getItem(K()); } catch (e) {}
      try { localStorage.removeItem(K()); } catch (e) {}
      try { localStorage.setItem(OWN, next); } catch (e) {}
      if (prev === 'guest' && next !== 'guest' && prevRaw) { try { localStorage.setItem(K(), prevRaw); } catch (e) {} }
      lastJson = null;
      bar();
    },
    clearAll: function () { try { localStorage.removeItem(K()); lastJson = null; } catch (e) {} bar(); }
  };
  window.LaqCart = C;
  function openGroup(g) {
    closeSheet();
    if (g.type === 'pharm') { if (typeof window.pcOpen === 'function') window.pcOpen(); else location.href = '/#cart=ph'; return; }
    var onShops = /\/shops\.html$/.test(location.pathname);
    if (onShops) { var same = location.hash === '#s' + g.id, ob = document.getElementById('ob'); if (same && ob) { ob.scrollIntoView({ behavior: 'smooth', block: 'center' }); return; } if (typeof window.sopen === 'function' && !same) { window.sopen(g.id); return; } }
    location.href = '/shops.html#s' + g.id;
  }
  function closeSheet() { var e = document.getElementById('lqcs'); if (e) e.remove(); document.body.classList.remove('lock'); }
  window.lqCartPick = function (i) { var g = groups()[i]; if (g) openGroup(g); };
  window.lqCartDrop = function (i) {
    var g = groups()[i]; if (!g) return;
    if (g.type === 'pharm') { if (typeof window.pcClear === 'function') window.pcClear(); else C.setPharm(null); } else { C.clearShop(g.id); if (typeof window.cartReload === 'function') window.cartReload(g.id); }
    closeSheet(); if (groups().length > 1) sheet();
  };
  function sheet() {
    var gs = groups(); if (!gs.length) return closeSheet();
    var e = document.getElementById('lqcs'); if (!e) { e = document.createElement('div'); e.id = 'lqcs'; e.className = 'sheet'; e.onclick = function (ev) { if (ev.target === e) closeSheet(); }; document.body.appendChild(e); }
    e.hidden = false; document.body.classList.add('lock');
    e.innerHTML = '<div class="pan" role="dialog" aria-modal="true" aria-labelledby="lqct"><div class="grab"></div><h2 id="lqct">' + esc(T('سلتك')) + '</h2><p class="n">' + esc(T('كل مكان بيتبعت طلبه لوحده زي ما هو؛ كمّل واحد واحد.')) + '</p>' + gs.map(function (g, i) { return '<div class="lqr"><span>' + esc(g.name) + '<small>' + fmt(g.n) + ' ' + esc(T(g.type === 'pharm' ? 'منتج' : 'صنف')) + ' · ' + esc(fmt(g.total)) + ' ج</small></span><span class="lqb"><button onclick="lqCartPick(' + i + ')">' + esc(T('كمّل')) + '</button><button class="lqg" aria-label="' + esc(T('تفريغ')) + '" onclick="lqCartDrop(' + i + ')">' + esc(T('تفريغ')) + '</button></span></div>'; }).join('') + '<button class="lqx full" onclick="document.getElementById(\'lqcs\').remove();document.body.classList.remove(\'lock\')">' + esc(T('إغلاق')) + '</button></div>';
  }
  function bar() {
    if (!document.body) return;
    var gs = groups(), on = gs.length > 0, b = document.getElementById('pcbar');
    if (!b) { if (!on) return; b = document.createElement('div'); b.id = 'pcbar'; b.setAttribute('role', 'region'); b.setAttribute('aria-label', T('سلتك')); document.body.appendChild(b); }
    var html = '';
    if (on) {
      if (gs.length === 1 && gs[0].type === 'pharm') html = '<div><b>' + fmt(gs[0].n) + ' ' + esc(T('منتج')) + '</b> ' + esc(T('من')) + ' ' + esc(gs[0].name) + ' <span>' + esc(fmt(gs[0].total)) + ' ج</span></div><button onclick="lqCartPick(0)">' + esc(T('كمّل الطلب')) + '</button>';
      else if (gs.length === 1) html = '<div><b>' + fmt(gs[0].n) + ' ' + esc(T('صنف')) + '</b> ' + esc(T('من')) + ' ' + esc(gs[0].name) + ' <span>' + esc(fmt(gs[0].total)) + ' ج</span></div><button onclick="lqCartPick(0)">' + esc(T('كمّل الطلب')) + '</button>';
      else html = '<div><b>' + fmt(gs.reduce(function (a, g) { return a + g.n; }, 0)) + ' ' + esc(T('عنصر')) + '</b> ' + esc(T('من')) + ' ' + fmt(gs.length) + ' ' + esc(T('أماكن')) + ' <span>' + esc(fmt(money(gs.reduce(function (a, g) { return a + g.total; }, 0)))) + ' ج</span></div><button onclick="lqCartSheet()">' + esc(T('كمّل الطلب')) + '</button>';
    }
    if (b.dataset.h !== html) { b.innerHTML = html; b.dataset.h = html; }
    b.hidden = !on; document.body.classList.toggle('pcb', on);
  }
  window.lqCartSheet = sheet;
  var css = document.createElement('style');
  css.textContent = '#pcbar{position:fixed;inset-inline:10px;bottom:calc(12px + env(safe-area-inset-bottom));z-index:40;display:flex;align-items:center;justify-content:space-between;gap:10px;max-width:560px;margin-inline:auto;padding:10px 12px;border-radius:16px;background:#0f2a5c;color:#fff;box-shadow:0 6px 20px #0f2a5c55;font-size:.9rem}body.app #pcbar{bottom:calc(74px + env(safe-area-inset-bottom))}#pcbar[hidden]{display:none}#pcbar span{color:#ffd9a8;font-weight:700}#pcbar button{flex:none;min-height:40px;padding:6px 16px;border:0;border-radius:12px;background:#f28c1b;color:#fff;font-weight:700;cursor:pointer}body.pcb:not(.app){padding-bottom:calc(84px + env(safe-area-inset-bottom))}body:not(.app) #lqcs.sheet{position:fixed;inset:0;z-index:1001;background:rgba(8,20,38,.62);display:flex;align-items:flex-end;justify-content:center}body:not(.app) #lqcs .pan{background:#fff;color:#17243a;border-radius:18px 18px 0 0;width:min(100%,560px);max-height:85vh;overflow:auto;padding:16px}#lqcs[hidden]{display:none}#lqcs .lqr{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px 0;border-bottom:1px solid #edf0f5}#lqcs .lqr small{display:block;color:#667}#lqcs .lqb{display:flex;gap:6px}#lqcs .lqb button{width:auto;white-space:nowrap;min-width:64px;min-height:36px;padding:4px 12px;border-radius:10px;border:0;background:#f28c1b;color:#fff;font-weight:700}#lqcs .lqb button.lqg{background:#eef2f9;color:#0f2a5c}#lqcs button.lqx{width:100%;margin-top:10px;min-height:40px;border-radius:12px;border:0;background:#eef2f9;color:#0f2a5c}';
  document.head.appendChild(css);
  if (typeof addEventListener === 'function') addEventListener('storage', function (e) { if (e.key === K() || e.key === OWN || e.key === null) { lastJson = null; bar(); } });
  // تغيير اللغة بيعيد رسم الشريط والشيت فورًا، وإلا يفضلوا بلغة قديمة لحد أول
  // تعديل على السلة.
  if (typeof addEventListener === 'function') addEventListener('lq-lang', function () { lastJson = null; bar(); var e = document.getElementById('lqcs'); if (e && !e.hidden) sheet(); });
  if (typeof addEventListener === 'function') addEventListener('pageshow', function (e) { if (e.persisted) location.reload(); });
  // ربط السلة بالحساب: فيه صفحات (shops/shop/pharmacy) مبتحمّلش شل index.js،
  // فلو فيه توكن والمالك لسه 'guest' بنسأل /api/me مرة ونحط معرّف الحساب.
  function bindOwner() {
    var t = null;
    try { t = localStorage.getItem('t'); } catch (e) {}
    if (!t || owner() !== 'guest') return;
    try {
      fetch('/api/me', { headers: { Authorization: 'Bearer ' + t } }).then(function (r) { return r.ok ? r.json() : null; }).then(function (me) {
        if (me && me.id != null) C.setOwner(me.id);
      }).catch(function () {});
    } catch (e) {}
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', function () { bar(); bindOwner(); }); else { bar(); bindOwner(); }
})();

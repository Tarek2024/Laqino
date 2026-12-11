// تستات إصلاحات فحص الجافاسكريبت (فرع fix/audit-web) — node test_audit_web_fixes.js
// كل تست بيحمّل الملف الحقيقي في sandbox بـDOM وfetch مزيّفين، وبيتحقق من السلوك مش من نص الكود.
'use strict';
const fs = require('fs'), vm = require('vm'), path = require('path');
// رفض غير معالج جوه الصفحة (زي go() القديمة اللي كانت بترمي الخطأ) ما يوقفش باقي التستات
process.on('unhandledRejection', e => { console.log('UNHANDLED ' + String((e && e.message) || e)); });

let pass = 0, fail = 0; const failed = [];
function ok(name, cond, extra) {
  if (cond) { pass++; console.log('PASS ' + name); }
  else { fail++; failed.push(name); console.log('FAIL ' + name + (extra !== undefined ? ' — ' + extra : '')); }
}
const sleep = ms => new Promise(r => setTimeout(r, ms || 0));

// ---------- DOM مزيّف ----------
class El {
  constructor(tag, auto) {
    this.tagName = String(tag || 'div').toUpperCase(); this.children = []; this.parentNode = null;
    this._html = ''; this._text = null; this.hidden = false; this.disabled = false;
    this.dataset = {}; this.attrs = {}; this._ev = {}; this.files = []; this.auto = !!auto;
    this.style = { setProperty() { }, overflow: '' };
    this._valueWrites = 0; this._value = '';
    const set = new Set();
    this.classList = { add: (...c) => c.forEach(x => set.add(x)), remove: (...c) => c.forEach(x => set.delete(x)), toggle: (c, on) => { if (on === undefined) on = !set.has(c); on ? set.add(c) : set.delete(c); }, contains: c => set.has(c) };
    this._classes = set;
  }
  get innerHTML() { return this._html; }
  set innerHTML(v) { this._html = String(v); this.children = []; }
  get outerHTML() { return this._html; }
  set outerHTML(v) { this._html = String(v); }
  get textContent() { return this._text != null ? this._text : this._html.replace(/<[^>]*>/g, ''); }
  set textContent(v) { this._text = String(v); }
  get value() { return this._value; }
  set value(v) { this._valueWrites++; this._value = v; }
  get className() { return [...this._classes].join(' '); }
  set className(v) { this._classes.clear(); String(v).split(/\s+/).filter(Boolean).forEach(c => this._classes.add(c)); }
  get lastChild() { return this.children[this.children.length - 1] || null; }
  get firstChild() { return this.children[0] || null; }
  appendChild(c) { c.parentNode = this; this.children.push(c); return c; }
  insertBefore(c, ref) { c.parentNode = this; const i = this.children.indexOf(ref); this.children.splice(i < 0 ? this.children.length : i, 0, c); return c; }
  replaceChild(n, o) { const i = this.children.indexOf(o); if (i >= 0) { this.children[i] = n; n.parentNode = this; o.parentNode = null; } return o; }
  removeChild(c) { const i = this.children.indexOf(c); if (i >= 0) this.children.splice(i, 1); return c; }
  remove() { if (this.parentNode) this.parentNode.removeChild(this); }
  insertAdjacentHTML(pos, html) { this._html += String(html); }
  setAttribute(k, v) { this.attrs[k] = String(v); }
  getAttribute(k) { return this.attrs[k] === undefined ? null : this.attrs[k]; }
  removeAttribute(k) { delete this.attrs[k]; }
  addEventListener(t, f) { (this._ev[t] = this._ev[t] || []).push(f); }
  removeEventListener() { }
  click() { const ev = { target: this, preventDefault() { }, stopPropagation() { } }; return Promise.all((this._ev.click || []).map(f => f.call(this, ev))); }
  focus() { } blur() { } scrollIntoView() { } setSelectionRange() { }
  contains() { return false; } closest() { return null; }
  getBoundingClientRect() { return { top: 0, left: 0, right: 0, bottom: 0, width: 0, height: 0 }; }
  querySelector() { return null; } querySelectorAll() { return []; }
  find(pred) { // بحث في الشجرة (مساعد للاختبارات)
    if (pred(this)) return this;
    for (const c of this.children) { const r = c.find ? c.find(pred) : null; if (r) return r; }
    return null;
  }
  findAll(pred, out) { out = out || []; if (pred(this)) out.push(this); this.children.forEach(c => c.findAll && c.findAll(pred, out)); return out; }
}

function makeDoc(opts) {
  opts = opts || {};
  const els = {}; const qmap = {};
  const doc = {
    hidden: false, title: '', activeElement: { tagName: 'BODY' }, _listeners: {},
    body: new El('body'), documentElement: new El('html'),
    getElementById(id) { if (!els[id]) { if (!opts.autoEls) return null; els[id] = new El('div'); els[id].id = id; } return els[id]; },
    createElement(t) { return new El(t); },
    createTextNode(t) { const e = new El('#text'); e.textContent = t; return e; },
    querySelector(sel) { return qmap[sel] !== undefined ? qmap[sel] : null; },
    querySelectorAll(sel) { const v = qmap[sel]; if (v === undefined) return []; return Array.isArray(v) ? v : [v]; },
    addEventListener(t, f) { (this._listeners[t] = this._listeners[t] || []).push(f); },
    removeEventListener() { },
    _set(id) { const e = new El('div'); e.id = id; els[id] = e; return e; },
    _els: els, _qmap: qmap
  };
  return doc;
}

function makeStore() {
  const m = new Map();
  return {
    getItem: k => (m.has(String(k)) ? m.get(String(k)) : null),
    setItem: (k, v) => m.set(String(k), String(v)),
    removeItem: k => m.delete(String(k)),
    key: i => [...m.keys()][i] || null,
    get length() { return m.size; },
    _map: m
  };
}

function makeSandbox(file, opts) {
  opts = opts || {};
  const doc = makeDoc(opts);
  const calls = [];
  const timers = [];
  const intervals = [];
  const store = makeStore();
  (opts.storage || []).forEach(([k, v]) => store.setItem(k, v));
  const sess = makeStore();
  const answers = { confirm: true, prompt: null, alert: [] };
  const opened = [];
  const fetchImpl = (url, init) => {
    const u = String(url);
    calls.push({ url: u, init: init || {} });
    const handler = opts.route || (() => ({ status: 200, body: {} }));
    let res;
    try { res = handler(u, init || {}); } catch (e) { return Promise.reject(e); }
    if (res && res.promise) return res.promise;
    if (res && res.reject) return Promise.reject(res.reject);
    const status = res.status === undefined ? 200 : res.status;
    const body = res.body === undefined ? {} : res.body;
    return Promise.resolve({
      ok: status >= 200 && status < 300, status,
      json: () => Promise.resolve(body),
      text: () => Promise.resolve(JSON.stringify(body)),
      headers: { get: () => null },
      blob: () => Promise.resolve({})
    });
  };
  (opts.els || []).forEach(id => doc._set(id));
  const ctx = {
    console, JSON, Math, Date, Promise, Object, Array, String, Number, Boolean, RegExp, Error, Set, Map,
    parseInt, parseFloat, isNaN, encodeURIComponent, decodeURIComponent, escape, unescape,
    setTimeout: (f, ms) => { const t = { f, ms, id: timers.length + 1 }; timers.push(t); return t.id; },
    clearTimeout: id => { const t = timers.find(x => x.id === id); if (t) t.dead = true; },
    setInterval: (f, ms) => { intervals.push({ f, ms }); return intervals.length; },
    clearInterval: id => { if (intervals[id - 1]) intervals[id - 1].dead = true; },
    fetch: fetchImpl,
    localStorage: store, sessionStorage: sess,
    location: { search: '', hash: '', pathname: '/', href: 'https://laqino.tech/', origin: 'https://laqino.tech' },
    history: { pushState() { }, replaceState() { }, back() { }, state: null, length: 1 },
    navigator: { userAgent: 'node', vibrate() { } },
    crypto: { randomUUID: () => 'rk-' + Math.random().toString(16).slice(2) },
    URL, URLSearchParams,
    atob: s => Buffer.from(String(s), 'base64').toString('binary'),
    btoa: s => Buffer.from(String(s), 'binary').toString('base64'),
    Uint8Array, Blob: function () { }, FormData: function () { },
    FileReader: function () { const self = this; this.readAsDataURL = () => { self.result = 'data:x;base64,AA=='; setTimeout(() => self.onload && self.onload()); }; },
    Image: function () { },
    MutationObserver: function () { this.observe = () => { }; this.disconnect = () => { }; },
    IntersectionObserver: function () { this.observe = () => { }; this.disconnect = () => { }; },
    requestIdleCallback: undefined,
    Notification: { permission: 'granted', requestPermission: () => Promise.resolve('granted') },
    PushManager: undefined,
    alert: m => answers.alert.push(String(m)),
    confirm: () => answers.confirm,
    prompt: () => answers.prompt,
    open: u => { opened.push(String(u)); },
    document: doc,
    addEventListener() { }, removeEventListener() { }
  };
  ctx.window = ctx; ctx.globalThis = ctx; ctx.self = ctx;
  vm.createContext(ctx);
  const code = fs.readFileSync(path.join(__dirname, file), 'utf8');
  vm.runInContext(code, ctx, { filename: file });
  return { ctx, doc, calls, timers, intervals, answers, store, opened, file,
    run: expr => vm.runInContext(expr, ctx),
    count: p => calls.filter(c => c.url.indexOf(p) === 0 || c.url.indexOf(p) > -1).length };
}

const settled = async (ms) => { for (let i = 0; i < (ms || 6); i++) await sleep(2); };

(async () => {
  // ================= index.js =================
  const baseRoute = (extra) => (u, init) => {
    if (extra) { const r = extra(u, init); if (r) return r; }
    if (u.indexOf('/api/me') === 0) return { body: { id: 1, name: 'مستخدم', region_id: 3 } };
    if (u.indexOf('/api/my/applications') === 0) return { body: { courier: null, pharmacy: null } };
    if (u.indexOf('/api/owner/shops') === 0) return { body: { items: [], enabled: false } };
    if (u.indexOf('/api/features') === 0) return { body: { products: true, labs: true } };
    if (u.indexOf('/api/delivery/orders') === 0) return { body: [] };
    if (u.indexOf('/api/my/listings') === 0) return { body: [] };
    if (u.indexOf('/api/my/product-orders') === 0) return { body: [] };
    if (u.indexOf('/api/notifications') === 0) return { body: { items: [], unread: 0 } };
    if (u.indexOf('/api/regions') === 0) return { body: [] };
    return { body: {} };
  };

  // 1) فشل تاب ما يسبش هياكل عظمية (بند ٢)
  {
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: baseRoute((u) => { if (u.indexOf('/api/delivery/orders') === 0) return { status: 500, body: { error: 'تعطّل مؤقت' } }; })
    });
    await settled();
    await S.ctx.go(3); await settled();
    const html = S.run('V.innerHTML');
    ok('index: فشل التاب بيرسم رسالة + زر إعادة (بند ٢)', /تعذّر تحميل الصفحة/.test(html) && /جرّب تاني/.test(html) && !/class="sk/.test(html), html.slice(0, 120));
  }

  // 2) تحذير «مفيش مندوب» ما يتمسحش (بند ١)
  {
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: baseRoute((u) => {
        if (u.indexOf('/api/delivery/orders') === 0 && (u === '/api/delivery/orders')) return { body: [] };
        return null;
      })
    });
    await settled();
    S.ctx.document.getElementById('pk').value = 'من';
    S.ctx.document.getElementById('dr').value = 'إلى';
    S.ctx.document.getElementById('dt').value = 'تفاصيل';
    S.ctx.document.getElementById('of').value = '';
    // order() بينادي POST /api/delivery/orders
    S.calls.length = 0;
    const S2 = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: (u, init) => {
        if (u.indexOf('/api/delivery/orders') === 0 && init && init.method === 'POST') return { body: { id: 9, courier_coverage: { region_name: 'مركز الرياض' } } };
        return baseRoute(null)(u, init);
      }
    });
    await settled();
    ['pk', 'dr', 'dt', 'of'].forEach(id => { S2.ctx.document.getElementById(id).value = 'قيمة'; });
    await S2.ctx.order(); await settled();
    ok('index: تحذير تغطية المندوب ما بيتمسحش بعد الطلب (بند ١)', /مفيش مندوب معتمد/.test(S2.run('warn')), S2.run('warn'));
  }

  // 3) إلغاء الطلب وتأكيد الاستلام محتاجين تأكيد (بند ١١)
  {
    const S = makeSandbox('static/js/index.js', { autoEls: true, storage: [['t', 'tok'], ['rg', '3']], route: baseRoute() });
    await settled();
    S.answers.confirm = false; S.calls.length = 0;
    await S.ctx.oa(5, 'cancel'); await settled();
    const cancelBlocked = S.count('/api/delivery/orders/5/cancel') === 0;
    await S.ctx.oa(5, 'confirm'); await settled();
    const confirmBlocked = S.count('/api/delivery/orders/5/confirm') === 0;
    S.answers.confirm = true;
    await S.ctx.oa(5, 'cancel'); await settled();
    const cancelAllowed = S.count('/api/delivery/orders/5/cancel') === 1;
    ok('index: إلغاء الطلب وتأكيد الاستلام بيتطلبوا تأكيد (بند ١١)', cancelBlocked && confirmBlocked && cancelAllowed);
  }

  // 4) مؤقت واحد لـ/delivery/orders (بند ١٠)
  {
    const S = makeSandbox('static/js/index.js', { autoEls: true, storage: [['t', 'tok'], ['rg', '3']], route: baseRoute() });
    await settled();
    await S.ctx.go(3); await settled();
    S.calls.length = 0;
    // تشغيل كل المؤقتات مرة واحدة زي ما الصفحة بتحصل
    for (const it of S.intervals) { if (it.dead) continue; try { it.f(); } catch (e) { } }
    await settled(12);
    const n = S.calls.filter(c => c.url === '/api/delivery/orders').length;
    ok('index: نداء /delivery/orders من مؤقت واحد بس (بند ١٠)', n === 1, 'عدد النداءات في دورة واحدة: ' + n);
  }

  // 5) ترحيل نطاق الرياض مرة واحدة (بند ٨)
  {
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['rg', '77'], ['t', 'tok']],
      route: (u) => {
        if (u === '/api/regions?parent_id=1') return { body: [{ id: 2, slug: 'eg-kfs', name_ar: 'كفر الشيخ' }] };
        if (u === '/api/regions?parent_id=2') return { body: [{ id: 3, slug: 'eg-kfs-riyad', name_ar: 'مركز الرياض' }] };
        if (u === '/api/regions?parent_id=3') return { body: [{ id: 77, name_ar: 'قرية قديمة' }] };
        return baseRoute(null)(u);
      }
    });
    await settled(12);
    const first = S.count('/api/regions?parent_id=1');
    await S.ctx.normalizeRiyadScope(); await settled();
    const second = S.count('/api/regions?parent_id=1');
    const moved = S.store.getItem('rg') === '3';
    const told = /اتظبطت على/.test(S.run('warn') || '');
    ok('index: ترحيل نطاق الرياض مرة واحدة + بيقول للمستخدم (بند ٨)', first === 1 && second === 1 && moved && told, 'أول=' + first + ' تاني=' + second + ' rg=' + S.store.getItem('rg') + ' warn=' + S.run('warn'));
  }

  // 6) إجمالي سلة الصيدلية من أسعار السيرفر (بند ١٢)
  {
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: (u) => {
        if (/^\/api\/medical\/pharmacies\/9\?/.test(u)) return { body: { id: 9, items: [{ id: 5, price: 120, title: 'دوا' }] } };
        return baseRoute(null)(u);
      }
    });
    await settled();
    S.run("PC={ph:9,pn:'صيدلية',it:{5:{t:'دوا',p:100,q:2}}}");
    await S.ctx.pcOpen(); await settled(12);
    const total = S.run('pcT()');
    ok('index: إجمالي سلة الصيدلية بيتحدّث من أسعار السيرفر (بند ١٢)', total === 240, 'الإجمالي: ' + total + ' (المخزّن 100)');
  }

  // 7) بولينج الخدمات الطبية ما بيعيدش الرسم/الـquotes من غير تغيير (بند ١٣)
  {
    const rx = [{ id: 4, status: 'open', kind: 'rx', stage: 'at_pharmacies', aggregate_status: 'waiting', search_state: 'searching', updated_at: 1 }];
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: (u) => {
        if (u === '/api/medical/prescriptions') return { body: rx };
        if (/^\/api\/medical\/prescriptions\/4\/quotes/.test(u)) return { body: { quotes: [] } };
        if (u === '/api/medical/inquiries') return { body: [] };
        return baseRoute(null)(u);
      }
    });
    await settled(12);
    S.run("tab=4;mt='rx';rxm='home';msg='';warn='';rxChosen=[];mview=null");
    S.ctx.document.hidden = false;
    S.calls.length = 0;
    await S.ctx.rxPollTick(); await settled(12);
    const first = S.count('/quotes');
    await S.ctx.rxPollTick(); await settled(12);
    const second = S.count('/quotes');
    ok('index: بولينج الخدمات الطبية ما بيجيبش quotes تاني من غير تغيير (بند ١٣)', first >= 1 && second === first, 'quotes بعد الأول=' + first + ' بعد التاني=' + second);
  }

  // 8) رابط الإشعار مش بيتحط جوه onclick (بند ١٤)
  {
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: (u) => {
        if (u.indexOf('/api/notifications') === 0) return { body: { items: [{ id: 1, kind: 'order', title: 'طلب', body: 'x', link: "a');alert(1);//", created_at: 1, read_at: null }], unread: 1 } };
        return baseRoute(null)(u);
      }
    });
    await settled();
    await S.ctx.go(7); await settled(12);
    const html = S.run('V.innerHTML');
    const hasData = /data-ntf-link="a&#39;\);alert\(1\);\/\/"/.test(html);
    const readsData = /onclick="ntfOpen\(1,this\.dataset\.ntfLink\)"/.test(html);
    const injected = /onclick="ntfOpen\(1,'/.test(html);
    ok('index: رابط الإشعار في data-ntf-link مش جوه onclick (بند ١٤)', hasData && readsData && !injected, 'data=' + hasData + ' reads=' + readsData + ' injected=' + injected + ' ' + html.slice(0, 160));
  }

  // 9) تقرير الأعطال فيه سطر جديد حقيقي (بند ١٤)
  {
    const S = makeSandbox('static/js/index.js', { autoEls: true, storage: [['t', 'tok']], route: baseRoute() });
    await settled();
    S.ctx.__laqinoHomeDiagnostics = [{ at: 'x', stage: 's', message: 'm', stack: '', extra: null }];
    S.answers.confirm = true;
    S.ctx.sendHomeDiagnostics();
    const url = S.opened[0] || '';
    const report = decodeURIComponent(url.split('text=')[1] || '');
    ok('index: تقرير الأعطال فيه سطر جديد حقيقي مش \\n حرفي (بند ١٤)', report.indexOf('\n') > 0 && report.indexOf('\\n') < 0, JSON.stringify(report.slice(0, 60)));
  }

  // 10) روشتة: تحقق المنطقة قبل الرفع (بند ١٤)
  {
    const S = makeSandbox('static/js/index.js', { autoEls: true, storage: [['t', 'tok']], route: baseRoute() });
    await settled();
    S.run("R=0;rxChosen=[new Blob()]");
    S.calls.length = 0;
    await S.ctx.rx(); await settled(12);
    ok('index: إرسال الروشتة بيتحقق من المنطقة قبل رفع الصور (بند ١٤)', S.count('/api/files') === 0 && /منطقتك/.test(String(S.run('msg'))), 'files=' + S.count('/api/files') + ' msg=' + S.run('msg'));
  }

  // ================= pharmacy.js =================
  const phRoute = (extra) => (u, init) => {
    if (extra) { const r = extra(u, init); if (r) return r; }
    if (u === '/api/provider/inquiries') return { body: [] };
    if (u === '/api/provider/prescriptions') return { body: [] };
    if (u === '/api/provider/deliveries') return { body: [] };
    if (u === '/api/provider/products') return { body: [] };
    if (u === '/api/medical/product-categories') return { body: [] };
    if (u === '/api/provider/product-orders') return { body: [] };
    if (u === '/api/provider/identity') return { body: { id: 1 } };
    if (u === '/api/provider/exchange?limit=50') return { body: { items: [] } };
    if (u === '/api/provider/exchange/mine') return { body: { items: [] } };
    return { body: {} };
  };

  // 11) فشل نداء ما بيحوّلش اللوحة لفورم انضمام (بند ٣)
  {
    const S = makeSandbox('static/js/pharmacy.js', {
      els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3']],
      route: phRoute(u => (u === '/api/provider/inquiries' ? { status: 500, body: { error: 'خطأ داخلي' } } : null))
    });
    
    await settled(12);
    const html = S.run('m.innerHTML');
    ok('pharmacy: فشل نداء أساسي ما بيعرضش فورم انضمام صيدلية (بند ٣)', !/طلب انضمام صيدلية/.test(html) && /تعذّر تحميل لوحة الصيدلية/.test(html), html.slice(0, 160));
  }
  {
    const S = makeSandbox('static/js/pharmacy.js', {
      els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3']],
      route: phRoute(u => (u === '/api/provider/inquiries' ? { status: 403, body: { error: 'حساب الصيدلية غير معتمد' } } : null))
    });
    
    await settled(12);
    ok('pharmacy: 403 على مسارات الصيدلية بيعرض فورم الانضمام (بند ٣)', /طلب انضمام صيدلية/.test(S.run('m.innerHTML')));
  }

  // 12) تحميل واحد لكل فعل (بند ٥)
  {
    const S = makeSandbox('static/js/pharmacy.js', {
      els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3']],
      route: phRoute(u => (u === '/api/provider/prescriptions/5/accept' ? { body: { claim_minutes: 10 } } : null))
    });
    
    await settled(12);
    S.calls.length = 0;
    await S.ctx.rxAccept(5); await settled(12);
    const loads = S.calls.filter(c => c.url === '/api/provider/inquiries').length;
    ok('pharmacy: الفعل بيعمل تحميل واحد مش اتنين (بند ٥)', loads === 1, 'عدد تحميلات اللوحة: ' + loads);
  }

  // 13) BUSY guard (بند ١٤)
  {
    const S = makeSandbox('static/js/pharmacy.js', {
      els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3']],
      route: phRoute(u => (u === '/api/provider/prescriptions/5/accept' ? { body: { claim_minutes: 10 } } : null))
    });
    
    await settled(12);
    S.calls.length = 0;
    const a = S.ctx.rxAccept(5), b = S.ctx.rxAccept(5);
    await Promise.all([a, b]); await settled(12);
    const posts = S.calls.filter(c => c.url === '/api/provider/prescriptions/5/accept').length;
    ok('pharmacy: ضغطتين ورا بعض = فعل واحد (BUSY)', posts === 1, 'عدد الطلبات: ' + posts);
  }

  // 14) التسعيرة المكتوبة بتفضل بعد إعادة الرسم (بند ٤)
  {
    const S = makeSandbox('static/js/pharmacy.js', {
      els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3']],
      route: phRoute(u => (u === '/api/provider/prescriptions/7/quote' ? { body: { items: [{ name: 'باراسيتامول', qty: 1, unit_price: 10 }] } } : null))
    });
     S.doc._set('qr7');
    await settled(12);
    const offer = { id: 7, offer_state: 'open', claim_expires_at: 9999999999 };
    await S.ctx.qinit(offer);
    S.ctx.qKeep(7, 0, 'unit_price', '25');
    S.ctx.qKeep(7, 0, 'name', 'دوا جديد');
    // إعادة رسم قسرية زي إشعار روشتة بينده load()
    S.doc.getElementById('qr7').dataset.qinit = '0';
    await S.ctx.qinit(offer);
    const html = S.doc.getElementById('qr7').innerHTML;
    ok('pharmacy: التسعيرة المكتوبة بتفضل بعد إعادة الرسم (بند ٤)', /value="25"/.test(html) && /دوا جديد/.test(html), html.slice(0, 200));
  }

  // 15) التحقق قبل الرفع في المنتج (بند ١٤)
  {
    const S = makeSandbox('static/js/pharmacy.js', { els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3']], route: phRoute() });
    
    ['pt', 'pp', 'po', 'pd', 'pte', 'pb'].forEach(id => S.doc._set(id));
    S.doc._set('pk').value = '3';
    S.doc._set('pf').files = [{ size: 1000, type: 'image/jpeg' }];
    await settled(12);
    S.calls.length = 0;
    await S.ctx.pa(); await settled(12);
    ok('pharmacy: التحقق من بيانات المنتج قبل رفع الصور (بند ١٤)', S.count('/api/listings/images') === 0 && /اكتب اسم المنتج/.test(String(S.run('msg'))), 'رفع=' + S.count('/api/listings/images') + ' msg=' + S.run('msg'));
  }

  // 16) رسالة البلاغ ما بتكدبش (بند ١٤)
  {
    const S = makeSandbox('static/js/pharmacy.js', { els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3']], route: phRoute() });
    
    await settled(12);
    S.answers.prompt = '   ';
    S.calls.length = 0;
    await S.ctx.xb(3); await settled(12);
    ok('pharmacy: بلاغ فاضي ما بيقولش «وصل بلاغك» (بند ١٤)', !/وصل بلاغك/.test(String(S.run('msg'))) && S.count('/report') === 0, 'msg=' + S.run('msg'));
  }

  // ================= shop.js =================
  // 17) بولينج الطلبات بيحافظ على الفلتر + cartStops مرة واحدة (بند ٦)
  {
    const S = makeSandbox('static/js/shop.js', {
      autoEls: true, els: ['m', 'tb'], storage: [['t', 'tok'], ['rg', '3'], ['shsel', '5']],
      route: (u) => {
        if (u === '/api/owner/shops') return { body: { items: [{ id: 5, status: 'approved', name_ar: 'محل', type_name: 'سوبر' }], enabled: false } };
        if (/^\/api\/owner\/shops\/5\/orders/.test(u)) return { body: { items: [] } };
        if (/^\/api\/cart\/shop\/5\/stops/.test(u)) return { body: [] };
        if (/^\/api\/owner\/shops\/5\/delivery-requests/.test(u)) return { body: { enabled: false, items: [] } };
        if (/^\/api\/owner\/shops\/5\/items/.test(u)) return { body: { items: [] } };
        if (/^\/api\/owner\/shops\/5\/categories/.test(u)) return { body: { items: [] } };
        if (u === '/api/shop-types') return { body: { items: [] } };
        return { body: {} };
      }
    });
    await settled(12);
    S.doc._set('oslot');
    S.doc._set('item-category').value = 'cat3';
    S.doc._set('order-filters');
    S.run("TAB='o'");
    S.calls.length = 0;
    await S.ctx.poll(); await settled(12);
    const stops = S.calls.filter(c => /\/api\/cart\/shop\/5\/stops/.test(c.url)).length;
    const kept = S.doc.getElementById('item-category').value === 'cat3' && S.doc.getElementById('item-category')._valueWrites >= 2;
    ok('shop: البولينج بيحافظ على الفلتر وبيجيب محطات السلة مرة واحدة (بند ٦)', stops === 1 && kept, 'stops=' + stops + ' قيمة التصنيف=' + S.doc.getElementById('item-category').value);
  }

  // ================= market.js =================
  // 18) تغيير الفلتر وقت تحميل شغّال ما بيضيعش (بند ١٤)
  {
    const S = makeSandbox('static/js/market.js', {
      autoEls: true,
      route: (u) => {
        if (u.indexOf('/api/listings?') === 0) return { body: [] };
        if (u === '/api/categories?section=souq') return { body: [] };
        if (u === '/api/regions') return { body: [] };
        return { body: [] };
      }
    });
    await settled();
    S.run('state.busy=true');
    S.doc.getElementById('q').value = 'كرسي';
    S.ctx.list(true);
    ok('market: تغيير الفلتر وقت التحميل بيتسجل بدل ما يضيع (بند ١٤)', S.run('state.pendingReset') === true);
  }

  // 19) فلتر المناطق بيجيب كل المحافظات (بند ١٤)
  {
    const S = makeSandbox('static/js/market.js', {
      autoEls: true,
      route: (u) => {
        if (u === '/api/regions') return { body: [{ id: 1, parent_id: null, name_ar: 'مصر' }, { id: 2, parent_id: 1, name_ar: 'كفر الشيخ' }, { id: 3, parent_id: 1, name_ar: 'الجيزة' }] };
        if (u === '/api/regions?parent_id=2') return { body: [{ id: 21, name_ar: 'الرياض' }] };
        if (u === '/api/regions?parent_id=3') return { body: [{ id: 31, name_ar: 'الدقي' }] };
        return { body: [] };
      }
    });
    await settled();
    const reg = S.doc._set('reg');
    S.ctx.fillRegions(); await settled(12);
    const labels = reg.children.map(c => c.attrs.value + ':' + c.textContent);
    ok('market: فلتر المنطقة فيه محافظتين مش الأولى بس (بند ١٤)', labels.length === 2 && /21:كفر الشيخ \/ الرياض/.test(labels.join('|')) && /31:الجيزة \/ الدقي/.test(labels.join('|')), labels.join('|'));
  }

  // 20) رسالة فشل الإعلان بتفرّق بين 404 والاتصال (بند ١٤)
  {
    const S1 = makeSandbox('static/js/market.js', { autoEls: true, route: (u) => (u.indexOf('/api/listings/5') === 0 ? { status: 404, body: { error: 'غير موجود' } } : { body: [] }) });
    S1.doc._set('app'); await settled();
    S1.ctx.detail(5); await settled(12);
    const h1 = S1.doc.getElementById('app').innerHTML + S1.doc.getElementById('app').children.map(c => c.textContent + (c.innerHTML || '')).join('|');
    const S2 = makeSandbox('static/js/market.js', { autoEls: true, route: (u) => (u.indexOf('/api/listings/5') === 0 ? { status: 500, body: { error: 'عطل' } } : { body: [] }) });
    S2.doc._set('app'); await settled();
    S2.ctx.detail(5); await settled(12);
    const app2 = S2.doc.getElementById('app');
    const h2 = app2.innerHTML + app2.children.map(c => c.textContent + (c.innerHTML || '')).join('|');
    ok('market: رسالة فشل الإعلان بتفرّق 404 عن عطل الاتصال (بند ١٤)', /غير موجود أو غير متاح/.test(h1) && /تعذّر تحميل الإعلان/.test(h2) && /جرّب تاني/.test(h2), '404: ' + h1.slice(0, 60) + ' | 500: ' + h2.slice(0, 80));
  }

  // 21) حفظ طريقة التواصل بيعرض الوضع الجديد (بند ١٤)
  {
    const S = makeSandbox('static/js/market.js', {
      autoEls: true,
      route: (u) => (u.indexOf('/contact-mode') > 0 ? { body: { ok: true } } : { body: [] })
    });
    await settled();
    const d = { id: 5, is_owner: true, contact_mode: 'both', images: [], category: [], region: [], fields: [] };
    const box = S.ctx.contactBox(d);
    const parent = new El('div'); parent.appendChild(box);
    const saveBtn = box.findAll(e => (e._ev.click || []).length && e.textContent === 'حفظ')[0];
    await saveBtn.click(); await settled(12);
    const fresh = parent.children[0];
    const freshBtn = fresh.findAll(e => (e._ev.click || []).length && e.textContent === 'حفظ')[0];
    const msg = fresh.children[fresh.children.length - 1];
    ok('market: حفظ طريقة التواصل بيعيد بناء الخيارات ويقول تم الحفظ (بند ١٤)', fresh !== box && freshBtn && /تم الحفظ/.test(msg.textContent), 'fresh=' + (fresh !== box) + ' msg=' + (msg && msg.textContent));
  }

  // ================= courier.js =================
  const courierRoute = (u) => {
    if (u === '/api/courier/status') return { body: { status: 'approved', receiving: true, online: true, user_id: 2, reasons: [], region_name: 'الرياض', has_avatar: false } };
    if (u === '/api/courier/available') return { body: [] };
    if (u === '/api/courier/orders') return { body: [] };
    if (u.indexOf('/api/cart/courier') === 0) return { body: [] };
    if (u === '/api/courier/stats') return { body: { completed: 0 } };
    if (u === '/api/courier/wallet') return { body: { balance: 0, available: 0, topups: [], entries: [] } };
    if (u === '/api/courier/ratings') return { body: [] };
    if (u === '/api/couriers/2/profile') return { body: { name: 'مندوب' } };
    return { body: {} };
  };

  // 23) hov بيتعامل مع حقل مش موجود (بند ١٤)
  {
    const S = makeSandbox('static/js/courier.js', { els: ['m'], storage: [['t', 'tok']], route: courierRoute });

    await settled(12);
    S.calls.length = 0; S.answers.alert.length = 0;
    let threw = null;
    try { await S.ctx.hov(9); } catch (e) { threw = e; }
    await settled(6);
    ok('courier: hov ما بيرميش لما حقل الكود مش موجود (بند ١٤)', !threw && S.count('/handover') === 0 && S.answers.alert.length === 1, 'threw=' + threw + ' alerts=' + S.answers.alert.length);
  }

  // 24) setSec force بقى شغال (بند ١٤)
  {
    const S = makeSandbox('static/js/courier.js', { els: ['m'], storage: [['t', 'tok']], route: courierRoute });
    S.doc._set('m'); S.doc._set('c_top');
    await settled(12);
    const a = S.ctx.setSec('c_top', '<b>نفس</b>');
    const b = S.ctx.setSec('c_top', '<b>نفس</b>');
    const c = S.ctx.setSec('c_top', '<b>نفس</b>', { force: true });
    ok('courier: setSec force بقى بيجبر التحديث (بند ١٤)', a === true && b === false && c === true, [a, b, c].join(','));
  }

  // 25) wake مرة واحدة لكل عودة (بند ١٤)
  {
    const S = makeSandbox('static/js/courier.js', { els: ['m'], storage: [['t', 'tok']], route: courierRoute });

    await settled(12);
    S.calls.length = 0;
    S.run('wake()'); S.run('wake()'); S.run('wake()');
    await settled(12);
    const beats = S.calls.filter(c => c.url === '/api/courier/heartbeat' && String((c.init || {}).body || '').indexOf('resume') > 0).length;
    ok('courier: wake المكرر بيتنفذ مرة واحدة (بند ١٤)', beats === 1, 'heartbeats: ' + beats);
  }

  // 26) الطلب الحي بيتسحب كل 4 ثواني وبيتحدّث لما حالته تتغير (تأكيد بند ١٠)
  {
    let status = 'assigned';
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: (u, init) => {
        if (u === '/api/delivery/orders') return { body: [{ id: 1, status, fee: 20, fare_status: 'approved', pickup_text: 'أ', dropoff_text: 'ب' }] };
        if (u.indexOf('/api/me') === 0) return { body: { id: 1, name: 'م', region_id: 3 } };
        if (u.indexOf('/api/my/applications') === 0) return { body: { courier: null, pharmacy: null } };
        if (u.indexOf('/api/notifications') === 0) return { body: { items: [], unread: 0 } };
        return { body: {} };
      }
    });
    await settled(14);
    await S.ctx.go(3); await settled(14);
    const cbs = S.intervals.map(i => i.f);
    S.calls.length = 0;
    for (const f of cbs) { try { f(); } catch (e) { } }
    await settled(10);
    const first = S.calls.filter(c => c.url === '/api/delivery/orders').length;
    for (const f of cbs) { try { f(); } catch (e) { } }
    await settled(10);
    const second = S.calls.filter(c => c.url === '/api/delivery/orders').length;
    const before = S.doc.getElementById('mine-active-orders').innerHTML;
    status = 'heading_pickup';
    for (const f of cbs) { try { f(); } catch (e) { } }
    await settled(14);
    const after = S.doc.getElementById('mine-active-orders').innerHTML;
    ok('index: الطلب الحي بيتسحب كل 4 ثواني وبيتحدّث لما حالته تتغير (بند ١٠)', first === 1 && second === 2 && before !== after, 'دورات: ' + first + '/' + second + ' تحديث=' + (before !== after));
  }

  // 27) تغيير الحالة وقت الفوكس على زرار/ملخص ما بيضيعش — بيترجع في الدورة اللي بعدها
  {
    let status = 'assigned';
    const S = makeSandbox('static/js/index.js', {
      autoEls: true, storage: [['t', 'tok'], ['rg', '3']],
      route: (u, init) => {
        if (u === '/api/delivery/orders') return { body: [{ id: 1, status, fee: 20, fare_status: 'approved', pickup_text: 'أ', dropoff_text: 'ب' }] };
        if (u.indexOf('/api/me') === 0) return { body: { id: 1, name: 'م', region_id: 3 } };
        if (u.indexOf('/api/my/applications') === 0) return { body: { courier: null, pharmacy: null } };
        if (u.indexOf('/api/notifications') === 0) return { body: { items: [], unread: 0 } };
        return { body: {} };
      }
    });
    await settled(14);
    await S.ctx.go(3); await settled(14);
    const cbs = S.intervals.map(i => i.f);
    const cards = S.doc.getElementById('mine-active-orders').innerHTML;
    status = 'heading_pickup';
    S.doc.activeElement = { tagName: 'BUTTON', closest: () => true };  // فوكس على زرار جوه #v
    for (const f of cbs) { try { f(); } catch (e) { } }
    await settled(10);
    const deferred = S.doc.getElementById('mine-active-orders').innerHTML === cards;
    S.doc.activeElement = { tagName: 'BODY' };
    for (const f of cbs) { try { f(); } catch (e) { } }
    await settled(14);
    const applied = S.doc.getElementById('mine-active-orders').innerHTML !== cards;
    ok('index: تحديث مؤجل بسبب الفوكس ما بيضيعش (بيترجع بعد ما الفوكس يتشال)', deferred && applied, 'اتأجل=' + deferred + ' رجع=' + applied);
  }

  console.log('\n== ' + pass + ' ناجح، ' + fail + ' فاشل ==');
  if (fail) { console.log('الفاشلة:\n - ' + failed.join('\n - ')); process.exit(1); }
})();

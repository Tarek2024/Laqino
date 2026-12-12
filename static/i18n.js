/* لاقينو — تبديل اللغة عربي/إنجليزي (طبقة مستقلة، لا تمسّ منطق أي شاشة).
   الفكرة: النصوص تبقى عربية في الكود. لما اللغة English يترجم هذا الملف كل نص ظاهر (نص، placeholder، title، aria-label،
   alert/confirm) من القاموس static/i18n-en.js ويراقب الـDOM فيترجم أي شاشة تتبني بعد كده. الرجوع للعربي يستعيد الأصل.
   نص مش في القاموس يفضل عربي (آمن). الاتجاه: html[dir] يتبدل RTL/LTR + static/lq-ltr.css لتصحيحات الـLTR فقط.
   التفضيل: localStorage.lq_lang ('ar'|'en') ويُحفظ على الحساب عبر lq-prefs.js. أي فشل هنا لا يكسر الصفحة. */
(function () {
  'use strict';
  if (window.LQ) return;
  var KEY = 'lq_lang', root = document.documentElement;
  var get = function () { try { return localStorage.getItem(KEY) === 'en' ? 'en' : 'ar'; } catch (e) { return 'ar'; } };
  var lang = get();
  var HAS_AR = /[\u0600-\u06FF]/, HAS_DIG = /[\u0660-\u0669\u06F0-\u06F9]/, AR_DIG = /[\u0660-\u0669\u06F0-\u06F9]/g;
  // HAS_AR بيشمل خانات الأرقام العربية (U+0660-0669) كمان، فكان بيخلّي القيمة الرقمية جوه «{} ج» تروح لمسار
  // الترجمة بدل تحويل الأرقام، والسعر يفضل «١٬٥٠٠ EGP». ده بيختبر حروف عربية بس (١٢ ديسمبر ٢٠٢٦).
  var HAS_LETTER = /[\u0621-\u064A\u0671-\u06D3]/;
  var ORIG_ATTR = ['placeholder', 'title', 'aria-label', 'alt'];
  var SKIP = { SCRIPT: 1, STYLE: 1, NOSCRIPT: 1, TEXTAREA: 1, CODE: 1, PRE: 1 };

  // نحمّل القاموس واللمسات LTR فورًا (قبل أول رسم) لما اللغة English
  if (lang === 'en' && document.readyState === 'loading') {
    document.write('<script src="/i18n-en.js?v=1"><\/script><link rel="stylesheet" href="/lq-ltr.css?v=1" data-lq-ltr>');
  }
  var dict = null, pats = null;
  function prepare() {
    if (dict || !window.LQ_EN) return !!dict;
    dict = window.LQ_EN.exact || {};
    pats = (window.LQ_EN.pat || []).map(function (p) {
      var parts = p[0].split('{}').map(function (s) { return s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'); });
      return { re: new RegExp('^' + parts.join('(.*?)') + '$', 's'), en: p[1] };
    });
    return true;
  }
  // فاصل الآلاف «٬» (U+066C) والفاصلة العشرية «٫» (U+066B) بيتحولوا كمان: الأرقام لوحدها كانت بتتحول
  // والباقي لأ، فالسعر كان بيطلع «1٬500 EGP» في الوضع الإنجليزي (١٢ ديسمبر ٢٠٢٦).
  var AR_SEP = { "\u066C": ",", "\u066B": "." };
  var latin = function (s) { return s.replace(AR_DIG, function (d) { var c = d.charCodeAt(0); return String.fromCharCode(c >= 0x6F0 ? c - 0x6F0 + 48 : c - 0x660 + 48); }).replace(/[\u066C\u066B]/g, function (c) { return AR_SEP[c]; }); };
  var cache = {};
  function tr(s) {
    if (lang !== 'en' || !s) return s;
    if (!prepare()) return s;
    var lead = s.match(/^\s*/)[0], trail = s.match(/\s*$/)[0], core = s.slice(lead.length, s.length - trail.length);
    if (!core) return s;
    var hit = cache[core];
    if (hit === undefined) {
      hit = null;
      var c0 = core.replace(/\s+/g, ' ');
      if (HAS_AR.test(core)) {
        if (dict[core] != null) hit = dict[core];
        else if (dict[c0] != null) hit = dict[c0];
        else {
          var norm = latin(core);
          for (var i = 0; i < pats.length && hit === null; i++) {
            var m = pats[i].re.exec(core) || pats[i].re.exec(norm);
            if (m) { var k = 0; hit = pats[i].en.replace(/\{\}/g, function () { var g = m[++k] || ''; return HAS_LETTER.test(g) ? tr(g) : latin(g); }); }
          }
          // ثلاث محاولات خفيفة: نص فيه أسطر، أو سطر واحد مترجم
          if (hit === null && core.indexOf('\n') > -1) {
            var lines = core.split('\n'), any = false;
            var out = lines.map(function (l) { var t = tr(l); if (t !== l) any = true; return t; });
            if (any) hit = out.join('\n');
          }
        }
        if (hit !== null && hit.indexOf('\n') > -1 && core.indexOf('\n') === -1) hit = hit.replace(/\n/g, ' ');
      } else if (HAS_DIG.test(core)) hit = latin(core);
      if (hit === null) hit = false;
      if (Object.keys(cache).length < 5000) cache[core] = hit;
    }
    return hit === false ? s : lead + hit + trail;
  }
  // الأرقام العربية في أي نص (حتى لو بدون حروف عربية) تبقى لاتينية في English
  function trText(s) {
    var r = tr(s);
    if (r === s && lang === 'en' && HAS_DIG.test(s)) return latin(s);
    return r;
  }

  // العملة: الشاشات بترسم السعر + «ج». في العربي بتظهر «ج.م» وفي الإنجليزي «EGP».
  // مكان واحد مركزي بدل تعديل كل شاشة على حدة (نصوص بس، مفيش تغيير تصميم).
  function cur(s) {
    if (s.indexOf('\u062C') < 0) return s;
    return s.replace(/(^|[\s(\u00A0])ج(\s*)$/, function (_, a, b) {
      return a + (lang === 'en' ? 'EGP' : 'ج.م') + b;
    });
  }

  var tracked = new WeakMap();  // node -> {o: الأصل, t: المترجَم}
  function doText(n) {
    var v = n.nodeValue; if (!v) return;
    var rec = tracked.get(n);
    if (rec && rec.t === v) return;            // ده اللي كتبناه إحنا
    var t = cur(trText(v));
    if (t !== v) { tracked.set(n, { o: v, t: t }); n.nodeValue = t; } else if (rec) tracked.delete(n);
  }
  function doAttrs(el) {
    for (var i = 0; i < ORIG_ATTR.length; i++) {
      var a = ORIG_ATTR[i], v = el.getAttribute(a); if (v == null) continue;
      var k = '__lqa_' + a, rec = el[k];
      if (rec && rec.t === v) continue;
      var t = trText(v);
      if (t !== v) { el[k] = { o: v, t: t }; el.setAttribute(a, t); } else if (rec) el[k] = null;
    }
    if (el.tagName === 'INPUT' && (el.type === 'button' || el.type === 'submit') && el.value) {
      var rec2 = el.__lqa_value, v2 = el.value;
      if (!(rec2 && rec2.t === v2)) { var t2 = trText(v2); if (t2 !== v2) { el.__lqa_value = { o: v2, t: t2 }; el.value = t2; } }
    }
  }
  function walk(node) {
    if (!node) return;
    if (node.nodeType === 3) { if (!(node.parentNode && SKIP[node.parentNode.nodeName])) doText(node); return; }
    if (node.nodeType !== 1) return;
    if (SKIP[node.nodeName]) { if (node.nodeName === 'TEXTAREA') doAttrs(node); return; }
    if (node.hasAttribute && node.hasAttribute('data-no-i18n')) return;
    doAttrs(node);
    for (var c = node.firstChild; c; c = c.nextSibling) walk(c);
  }
  function restore(node) {
    if (node.nodeType === 3) { var rec = tracked.get(node); if (rec && rec.t === node.nodeValue) node.nodeValue = rec.o; tracked.delete(node); return; }
    if (node.nodeType !== 1) return;
    for (var i = 0; i < ORIG_ATTR.length; i++) {
      var k = '__lqa_' + ORIG_ATTR[i], r = node[k];
      if (r && r.t === node.getAttribute(ORIG_ATTR[i])) node.setAttribute(ORIG_ATTR[i], r.o);
      node[k] = null;
    }
    if (node.__lqa_value) { if (node.__lqa_value.t === node.value) node.value = node.__lqa_value.o; node.__lqa_value = null; }
    for (var c = node.firstChild; c; c = c.nextSibling) restore(c);
  }

  var mo = null, pending = [], scheduled = false;
  function flush() {
    scheduled = false;
    var batch = pending; pending = [];
    for (var i = 0; i < batch.length; i++) {
      var m = batch[i];
      try {
        if (m.type === 'characterData') { if (m.target.parentNode && !SKIP[m.target.parentNode.nodeName]) doText(m.target); }
        else if (m.type === 'attributes') doAttrs(m.target);
        else for (var j = 0; j < m.addedNodes.length; j++) walk(m.addedNodes[j]);
      } catch (e) { }
    }
  }
  function onMut(list) {
    if (lang !== 'en') return;
    // نترجم متزامنًا تقريبًا (microtask) عشان ما يظهرش العربي ثم يتبدل
    for (var i = 0; i < list.length; i++) pending.push(list[i]);
    if (!scheduled) { scheduled = true; Promise.resolve().then(flush); }
  }
  function observe() {
    if (mo) return;
    mo = new MutationObserver(onMut);
    mo.observe(root, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ORIG_ATTR });
  }

  function setDir() {
    root.setAttribute('lang', lang);
    root.setAttribute('dir', lang === 'en' ? 'ltr' : 'rtl');
  }
  function ensureAssets() {
    if (lang !== 'en') return;
    if (!document.querySelector('link[data-lq-ltr]')) { var l = document.createElement('link'); l.rel = 'stylesheet'; l.href = '/lq-ltr.css?v=1'; l.setAttribute('data-lq-ltr', ''); document.head.appendChild(l); }
  }
  function loadDict(cb) {
    if (window.LQ_EN) return cb();
    var s = document.createElement('script'); s.src = '/i18n-en.js?v=1';
    s.onload = function () { if (window.LQ_EN) cb(); else fallbackAr(); };
    s.onerror = fallbackAr;
    document.head.appendChild(s);
  }
  /* القاموس مش موجود أو فشل تحميله: منكملش إنجليزي — كنا بنحط dir=ltr وlq_lang=en
     والنصوص عربي، فالصفحة تطلع عربي من الشمال. نرجع عربي كامل واتجاه rtl. */
  function fallbackAr() {
    try { localStorage.setItem(KEY, 'ar'); } catch (e) { }
    lang = 'ar';
    try { var l = document.querySelector('link[data-lq-ltr]'); if (l) l.remove(); } catch (e) { }
    setDir();
    try { restore(root); } catch (e) { }
    // مبنبعتش {lang:'ar'} للحساب هنا: فشل تحميل عابر للقاموس كان بيلغي تفضيل
    // إنجليزي محفوظ بشكل دائم. بنغيّر الواجهة بس، واللغة بتتبعت لما المستخدم
    // يغيّرها بنفسه.
    try { window.dispatchEvent(new CustomEvent('lq-lang', { detail: 'ar' })); } catch (e) { }
  }

  /* التواريخ في الصفحات القانونية: <time class="lq-upd" datetime="YYYY-MM-DD"> بنص عربي جوه.
     في الإنجليزي بنعرض نفس التاريخ بصيغة إنجليزية — من غير أسماء شهور عربية في الكود. */
  function fmtDates() {
    var els = document.querySelectorAll('time.lq-upd[datetime]');
    for (var i = 0; i < els.length; i++) {
      var e = els[i];
      if (e.__lqAr == null) e.__lqAr = e.textContent;
      if (lang === 'en') {
        var d = new Date(e.getAttribute('datetime') + 'T00:00:00');
        e.textContent = isNaN(d.getTime()) ? e.__lqAr : d.toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric' });
      } else { e.textContent = e.__lqAr; }
    }
  }
  function applyAll() {
    setDir();
    if (lang === 'en') { prepare(); walk(root); } else { restore(root); }
    fmtDates();
    var ev; try { ev = new CustomEvent('lq-lang', { detail: lang }); window.dispatchEvent(ev); } catch (e) { }
  }

  // alert/confirm/prompt
  ['alert', 'confirm', 'prompt'].forEach(function (n) {
    var f = window[n]; if (typeof f !== 'function') return;
    window[n] = function (m, d) { return f.call(window, lang === 'en' ? tr(String(m == null ? '' : m)) : m, d); };
  });
  // أرقام وتواريخ بالعربي -> لاتيني في English
  ['toLocaleString', 'toLocaleDateString', 'toLocaleTimeString'].forEach(function (n) {
    [Number.prototype, Date.prototype].forEach(function (proto) {
      var f = proto[n]; if (!f) return;
      proto[n] = function (loc, o) { if (lang === 'en' && typeof loc === 'string' && /^ar/.test(loc)) loc = 'en-US'; return f.call(this, loc, o); };
    });
  });
  // كل طلب للـAPI يحمل اللغة عشان رسائل الباك اند ترجع بنفس اللغة
  if (window.fetch) {
    var of = window.fetch;
    window.fetch = function (input, init) {
      try {
        var url = typeof input === 'string' ? input : (input && input.url) || '';
        if (url.indexOf('/api/') === 0 || url.indexOf(location.origin + '/api/') === 0) {
          init = init || {};
          var h = new Headers(init.headers || (typeof input !== 'string' && input && input.headers) || {});
          h.set('X-Lang', lang);
          init.headers = h;
        }
      } catch (e) { }
      var p = of.call(window, input, init);
      try {
        var u2 = typeof input === 'string' ? input : (input && input.url) || '';
        if (/\/api\/(login|register)$/.test(u2.split('?')[0]) && window.LQPrefs) p.then(function (r) { if (r && r.ok) r.clone().json().then(function (j) { if (j && j.token) window.LQPrefs.onLogin(j.token); }).catch(function () { }); }).catch(function () { });
      } catch (e) { }
      return p;
    };
  }

  window.LQ = {
    get lang() { return lang; },
    tr: tr,
    setLang: function (l, opts) {
      l = l === 'en' ? 'en' : 'ar';
      if (l === lang) return;
      try { localStorage.setItem(KEY, l); } catch (e) { }
      lang = l; ensureAssets();
      if (l === 'en') loadDict(function () { applyAll(); }); else applyAll();
      if (!(opts && opts.silent) && window.LQPrefs) window.LQPrefs.push({ lang: l });
    }
  };

  setDir();
  observe();
  function ready() {
    if (lang === 'en') { ensureAssets(); loadDict(function () { prepare(); walk(root); fmtDates(); }); }
    var s = document.createElement('script'); s.src = '/lq-prefs.js?v=1'; s.defer = true; document.head.appendChild(s);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', ready); else ready();
})();

var __API_MS=30000,__apiSig=function(ms){try{if(typeof AbortSignal!=='undefined'&&AbortSignal.timeout)return AbortSignal.timeout(ms);if(typeof AbortController!=='undefined'){var c=new AbortController();setTimeout(function(){c.abort()},ms);return c.signal}}catch(e){}return undefined};
/* لاقينو — تفضيلات اللغة والوضع: حفظها على الحساب (GET/POST /api/me/prefs) + أزرار التبديل (الهيدر، حسابي، الصفحات الأخرى، الأدمن).
   مستقل تمامًا: لو أي حاجة هنا فشلت التطبيق يكمل عادي. الأزرار تُحقن في الـDOM ولا تغيّر ملفات الشاشات. */
(function () {
  'use strict';
  if (window.LQPrefs) return;
  var L = function () { return window.LQ; }, T = function () { return window.LQTheme; };
  var token = function () { try { return localStorage.getItem('t') || sessionStorage.getItem('at') || ''; } catch (e) { return ''; } };
  var isAdmin = /\/admin(\.html)?$/.test(location.pathname);
  function call(method, body, tk) {
    tk = tk || token(); if (!tk) return Promise.resolve(null);
    return fetch('/api/me/prefs', { method: method, headers: Object.assign({ Authorization: 'Bearer ' + tk }, body ? { 'Content-Type': 'application/json' } : {}), body: body ? JSON.stringify(body) : undefined, signal: __apiSig(__API_MS) })
      .then(function (r) {
        /* 401 = توكن ميت. لو سيبنا ه في التخزين، كل تحميل صفحة بيضرب 401 تاني
           ويرجّع في سجل الأخطاء (عاصفة 401 — 10 ديسمبر 2026). بنشيله مرة واحدة.
           بنشيل التوكن اللي اتبعت فعلاً بس: لو في التاب ده توكن إدارة سليم في
           sessionStorage['at'] والتوكن الميت في localStorage['t']، مش صح نقفل الإدارة. */
        if (r.status === 401) {
          try {
            if (tk === localStorage.getItem('t')) localStorage.removeItem('t');
            if (tk === sessionStorage.getItem('at')) sessionStorage.removeItem('at');
          } catch (_e) {}
          return null;
        }
        return r.ok ? r.json() : null;
      }).catch(function () { return null; });
  }
  function adopt(p) {
    if (!p) return false;
    var ch = false;
    if (p.lang && L() && p.lang !== L().lang) { L().setLang(p.lang, { silent: true }); ch = true; }
    if (p.theme && T() && p.theme !== T().get()) { T().set(p.theme, { silent: true }); ch = true; }
    return ch;
  }
  var P = window.LQPrefs = {
    push: function (patch) { return call('POST', patch); },
    // نسخة الحساب هي المرجع لما تكون محفوظة؛ لو الحساب لسه من غير تفضيل نرفع اللي على الجهاز
    sync: function (tk) {
      return call('GET', null, tk).then(function (p) {
        if (!p) return;
        var patch = {};
        if (p.lang) adopt({ lang: p.lang }); else if (L()) patch.lang = L().lang;
        if (p.theme) adopt({ theme: p.theme }); else if (T()) patch.theme = T().get();
        if (patch.lang || patch.theme) call('POST', patch, tk);
      });
    },
    onLogin: function (tk) { P.sync(tk); }
  };

  /* ---------- الواجهة ---------- */
  var css = document.createElement('link'); css.rel = 'stylesheet'; css.href = '/lq-ui.css?v=1'; document.head.appendChild(css);
  var SUN = '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>';
  var MOON = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12.8A9 9 0 1111.2 3a7 7 0 009.8 9.8z"/></svg>';
  function langBtn() {
    var b = document.createElement('button'); b.type = 'button'; b.className = 'lq-tg lq-lang'; b.setAttribute('data-no-i18n', '');
    b.onclick = function (e) { e.stopPropagation(); L().setLang(L().lang === 'en' ? 'ar' : 'en'); };
    return b;
  }
  function themeBtn() {
    var b = document.createElement('button'); b.type = 'button'; b.className = 'lq-tg lq-theme';
    b.onclick = function (e) { e.stopPropagation(); T().set(T().get() === 'dark' ? 'light' : 'dark'); };
    return b;
  }
  function label() {
    var en = L().lang === 'en', dk = T().get() === 'dark';
    [].forEach.call(document.querySelectorAll('.lq-lang'), function (b) {
      b.textContent = en ? 'ع' : 'EN'; b.setAttribute('aria-label', en ? 'Switch to Arabic' : 'Switch to English'); b.title = b.getAttribute('aria-label');
    });
    [].forEach.call(document.querySelectorAll('.lq-theme'), function (b) {
      b.innerHTML = dk ? SUN : MOON; var t = dk ? (en ? 'Light mode' : 'الوضع الفاتح') : (en ? 'Dark mode' : 'الوضع الداكن');
      b.setAttribute('aria-label', t); b.title = t; b.setAttribute('data-no-i18n', '');
    });
    [].forEach.call(document.querySelectorAll('.lq-seg [data-lang]'), function (b) { b.classList.toggle('on', b.getAttribute('data-lang') === L().lang); b.setAttribute('aria-pressed', b.getAttribute('data-lang') === L().lang); });
    [].forEach.call(document.querySelectorAll('.lq-seg [data-theme]'), function (b) { b.classList.toggle('on', b.getAttribute('data-theme') === T().get()); b.setAttribute('aria-pressed', b.getAttribute('data-theme') === T().get()); });
  }
  function header() {
    var hd = document.querySelector('header.bar');
    if (!hd || hd.querySelector('.lq-hb')) return;
    var w = document.createElement('span'); w.className = 'lq-hb'; w.appendChild(langBtn()); w.appendChild(themeBtn());
    var rc = hd.querySelector('#rc'); if (rc) rc.insertAdjacentElement('afterend', w); else hd.appendChild(w);
    label();
  }
  function accountCard() {
    var v = document.getElementById('v'); if (!v || document.getElementById('lq-settings')) return;
    var h2 = v.querySelector('.ph h2'); if (!h2) return;
    var t = (h2.textContent || '').trim(); if (t !== 'حسابي' && t !== 'My account') return;
    var c = document.createElement('div'); c.id = 'lq-settings'; c.className = 'card lq-settings';
    c.innerHTML = '<b>الإعدادات</b>' +
      '<div class="lq-row"><span>اللغة</span><div class="lq-seg" role="group" aria-label="اللغة"><button type="button" data-lang="ar" data-no-i18n>العربية</button><button type="button" data-lang="en" data-no-i18n>English</button></div></div>' +
      '<div class="lq-row"><span>المظهر</span><div class="lq-seg" role="group" aria-label="المظهر"><button type="button" data-theme="light">فاتح</button><button type="button" data-theme="dark">داكن</button></div></div>';
    c.addEventListener('click', function (e) {
      var b = e.target.closest('button'); if (!b) return;
      if (b.hasAttribute('data-lang')) L().setLang(b.getAttribute('data-lang'));
      if (b.hasAttribute('data-theme')) T().set(b.getAttribute('data-theme'));
    });
    var ph = h2.closest('.ph'); ph.insertAdjacentElement('afterend', c);
    if (L().lang === 'en') { try { window.dispatchEvent(new Event('lq-refresh')); } catch (e) { } }
    label();
  }
  function floating() {
    if (document.querySelector('.lq-hb, .lq-float')) return;
    var host = isAdmin ? document.querySelector('header') : document.querySelector('header.ph');
    var w = document.createElement('span'); w.className = host ? 'lq-hb lq-inl' : 'lq-float'; w.appendChild(langBtn()); w.appendChild(themeBtn());
    if (host && isAdmin) { var out = host.querySelector('#out'); host.insertBefore(w, out || null); if (!out) w.style.marginInlineStart = 'auto'; else w.style.marginInlineStart = 'auto', out.style.marginInlineStart = '0'; }
    else if (host) { var slot = host.querySelector('.ph-end') || host.querySelector('.in') || host; slot.appendChild(w);
      // على الشاشات الضيقة الأزرار في الهيدر بتزاحم عنوان اللوحة فيُقصّ؛ ننزلها صفًا داخل المحتوى (ثابت مع الصفحة، مش عائم فوق بطاقة)
      try { if (window.innerWidth <= 430) { var m = document.getElementById('m'); if (m) { w.className = 'lq-hb lq-inl lq-rowbar'; m.appendChild(w); } } } catch (e) { } }
    else document.body.appendChild(w);
    label();
  }
  function ui() {
    var isApp = document.body && document.body.classList.contains('app');
    if (isApp) { header(); accountCard(); } else floating();
    // نصوص البطاقة المحقونة بعد الترجمة
    if (L().lang === 'en' && L().tr) { var c = document.getElementById('lq-settings'); if (c) { /* observer الترجمة يتكفل */ } }
  }
  var mo = new MutationObserver(function () { if (!ui.q) { ui.q = 1; setTimeout(function () { ui.q = 0; try { ui(); } catch (e) { } }, 30); } });
  function boot() {
    try { ui(); mo.observe(document.body, { childList: true, subtree: true }); } catch (e) { }
    window.addEventListener('lq-lang', label); window.addEventListener('lq-theme', label); label();
    if (token()) P.sync();
  }
  if (document.body) boot(); else document.addEventListener('DOMContentLoaded', boot);
})();

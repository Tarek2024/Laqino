/* لاقينو — الوضع الداكن (طبقة مستقلة). الافتراضي فاتح كما هو؛ لا يغيّر أي تنسيق إلا لما المستخدم يختار الداكن.
   التفضيل: localStorage.lq_theme ('light'|'dark') ويُحفظ على الحساب عبر lq-prefs.js. أي فشل هنا لا يكسر الصفحة. */
(function () {
  'use strict';
  if (window.LQTheme) return;
  var KEY = 'lq_theme', root = document.documentElement;
  var page = (location.pathname.replace(/^\/+|\/+$/g, '').replace(/\.html$/, '') || 'index').split('/').pop();
  if (!/^[a-z0-9-]+$/i.test(page)) page = 'index';
  var get = function () { try { return localStorage.getItem(KEY) === 'dark' ? 'dark' : 'light'; } catch (e) { return 'light'; } };
  var linked = false;
  function links(sync) {
    if (linked) return; linked = true;
    var hrefs = ['/dark-base.css?v=2', '/dark/' + page + '.css?v=2', '/dark-extra.css?v=2'];  /* v=2: كسر كاش ملفات الوضع الداكن (تعديل ألوان الكروت وقوايم لوحة المنطقة) */
    if (sync && document.readyState === 'loading') { hrefs.forEach(function (h) { document.write('<link rel="stylesheet" href="' + h + '" data-lq-dark>'); }); return; }
    hrefs.forEach(function (h) { var l = document.createElement('link'); l.rel = 'stylesheet'; l.href = h; l.setAttribute('data-lq-dark', ''); (document.head || root).appendChild(l); });
  }
  function meta(t) {
    try {
      var m = document.querySelector('meta[name="theme-color"]');
      if (m) { if (!m.hasAttribute('data-lq-orig')) m.setAttribute('data-lq-orig', m.getAttribute('content') || ''); m.setAttribute('content', t === 'dark' ? '#0a1d44' : m.getAttribute('data-lq-orig')); }
    } catch (e) { }
  }
  function apply(t, sync) {
    if (t === 'dark') { root.setAttribute('data-theme', 'dark'); links(sync); } else root.removeAttribute('data-theme');
    meta(t);
    try { window.dispatchEvent(new CustomEvent('lq-theme', { detail: t })); } catch (e) { }
  }
  window.LQTheme = {
    get: get,
    set: function (t, opts) {
      t = t === 'dark' ? 'dark' : 'light';
      try { localStorage.setItem(KEY, t); } catch (e) { }
      apply(t, false);
      if (!(opts && opts.silent) && window.LQPrefs) window.LQPrefs.push({ theme: t });
    }
  };
  apply(get(), true);
  document.addEventListener('DOMContentLoaded', function () { meta(get()); });
})();

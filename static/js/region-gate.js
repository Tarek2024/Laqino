/* بوابة المنطقة في الويب — مكان واحد بدل ما تتكرر في كل صفحة.
   أي طلب بيرجع 403 بالكود REGION_REQUIRED (مفيش منطقة) أو OUT_OF_REGION (منطقة تانية)
   بيفتح اختيار المنطقة (محافظة ← مركز، نفس اختيار القوايم)، وبعد ما المستخدم يختار
   بيتبعت نفس الطلب تلقائيًا وبنكمّل الصفحة — من غير ريفريش.
   الاستخدام: const apiGate = LaqRegionGate.guard(api); وبعدها أي نداء عليه بيمرّ على البوابة.
   الملف مستقل: بيبني نافذته وستايله بنفسه عشان يشتغل على أي صفحة. */
(function () {
  'use strict';
  if (window.LaqRegionGate) return;

  var CODES = { REGION_REQUIRED: 1, OUT_OF_REGION: 1 };
  var MAX_ROUNDS = 2;  /* أقصى عدد مرات نسأل المستخدم في الطلب الواحد، بعدها الخطأ يظهر زي الأول */

  function codeOf(err) {
    if (!err || typeof err !== 'object') return '';
    if (err.code) return String(err.code);
    if (err.data && err.data.code) return String(err.data.code);
    return '';
  }
  function isGate(err) { return CODES[codeOf(err)] === 1; }
  function msgOf(err) {
    if (!err) return '';
    if (typeof err === 'string') return err;
    return String(err.message || '');
  }
  function regionNameOf(err) {
    if (!err || typeof err !== 'object') return '';
    var d = err.data && err.data.region_name ? err.data : (err.region_name ? err : null);
    return d ? String(d.region_name) : '';
  }
  function token() { try { return localStorage.getItem('t') || ''; } catch (e) { return ''; } }
  function readJSON(url, opt) {
    opt = opt || {};
    var hd = { Accept: 'application/json' };
    if (opt.body !== undefined) hd['Content-Type'] = 'application/json';
    if (token()) hd.Authorization = 'Bearer ' + token();
    return fetch(url, { method: opt.method || 'GET', headers: hd, body: opt.body === undefined ? undefined : JSON.stringify(opt.body) })
      .then(function (r) { return r.json().catch(function () { return {}; }).then(function (j) { if (!r.ok) throw new Error((j && j.error) || 'تعذّر تحميل المناطق'); return j; }); });
  }

  var CSS = '#lqrg{position:fixed;top:0;right:0;bottom:0;left:0;z-index:2147483000;display:flex;align-items:flex-end;justify-content:center;background:rgba(9,20,44,.55);direction:rtl}'
    + '#lqrg[hidden]{display:none}'
    + '#lqrg .lqrg-pan{width:100%;max-width:480px;background:#fff;border-radius:20px 20px 0 0;padding:18px 16px 20px;box-shadow:0 -8px 30px rgba(0,0,0,.25);font-family:inherit;color:#12203c;text-align:right}'
    + '#lqrg h2{margin:0 0 6px;font-size:19px;font-weight:800}'
    + '#lqrg p{margin:0 0 10px;font-size:14px;line-height:1.7;color:#4a5a78}'
    + '#lqrg label{display:block;margin:12px 0 5px;font-size:13px;font-weight:700;color:#33456b}'
    + '#lqrg select{width:100%;box-sizing:border-box;padding:12px;border:1px solid #cfd9ea;border-radius:12px;font:inherit;font-size:15px;background:#f6f9ff;color:#12203c}'
    + '#lqrg .lqrg-err{color:#b3261e;font-size:13px;margin:10px 0 0;min-height:0}'
    + '#lqrg .lqrg-row{display:flex;gap:8px;margin-top:14px}'
    + '#lqrg button{font:inherit;border:0;border-radius:12px;padding:14px;font-weight:800;font-size:15px;cursor:pointer}'
    + '#lqrg .lqrg-go{flex:1;background:#0f2a5c;color:#fff}'
    + '#lqrg .lqrg-go[disabled]{opacity:.55}'
    + '#lqrg .lqrg-cx{background:#eef2f9;color:#33456b;padding:14px 18px}'
    /* وضع الإنجليزية: النافذة كلها تتحاذى شمال (LTR) زي باقي الصفحة */
    + 'html[lang="en"] #lqrg,html[dir="ltr"] #lqrg{direction:ltr}'
    + 'html[lang="en"] #lqrg .lqrg-pan,html[dir="ltr"] #lqrg .lqrg-pan{text-align:left}'
    + 'html[lang="en"] #lqrg .lqrg-row,html[dir="ltr"] #lqrg .lqrg-row{flex-direction:row-reverse}'
    + 'body.lqrg-open{overflow:hidden}';

  var el = null, pending = null, done = null, bodyOverflow = '';

  function q(sel) { return el.querySelector(sel); }
  function setErr(t) { var e = q('#lqrg-err'); if (e) e.textContent = t || ''; }

  function build() {
    if (el) return el;
    var st = document.createElement('style'); st.id = 'lqrg-css'; st.textContent = CSS; document.head.appendChild(st);
    el = document.createElement('div'); el.id = 'lqrg'; el.hidden = true;
    el.innerHTML = '<div class="lqrg-pan" role="dialog" aria-modal="true" aria-labelledby="lqrg-t">'
      + '<h2 id="lqrg-t">اختار منطقتك</h2><p id="lqrg-msg"></p><p id="lqrg-name" hidden></p><p id="lqrg-sub"></p>'
      + '<label for="lqrg-g">المحافظة</label><select id="lqrg-g"><option value="">اختار المحافظة</option></select>'
      + '<div id="lqrg-kw" hidden><label for="lqrg-k">المركز</label><select id="lqrg-k"><option value="">اختار المركز</option></select></div>'
      + '<p class="lqrg-err" id="lqrg-err" role="alert"></p>'
      + '<div class="lqrg-row"><button type="button" class="lqrg-go" id="lqrg-ok">تأكيد المنطقة</button><button type="button" class="lqrg-cx" id="lqrg-cx">إلغاء</button></div></div>';
    document.body.appendChild(el);
    q('#lqrg-g').addEventListener('change', onGov);
    q('#lqrg-ok').addEventListener('click', onOk);
    q('#lqrg-cx').addEventListener('click', function () { finish(null); });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && el && !el.hidden) finish(null); });
    return el;
  }

  /* كل سطر لوحده في عنصر مستقل عشان الترجمة الإنجليزية تلاقي كل نص زي ما هو في القاموس */
  function fillHint(o) {
    q('#lqrg-msg').textContent = o.message || (o.code === 'OUT_OF_REGION' ? 'المحتوى ده مش في منطقتك' : 'اختار منطقتك الأول عشان تشوف المحتوى ده');
    var name = q('#lqrg-name');
    if (o.regionName) { name.textContent = 'المحتوى مسجّل على «' + o.regionName + '».'; name.hidden = false; } else { name.textContent = ''; name.hidden = true; }
    q('#lqrg-sub').textContent = 'اختار المحافظة والمركز وهنكمّل من غير ما تعمل ريفريش.';
  }

  function onGov() {
    var g = q('#lqrg-g'), k = q('#lqrg-k'), kw = q('#lqrg-kw'), ok = q('#lqrg-ok');
    setErr('');
    k.innerHTML = '<option value="">اختار المركز</option>';
    if (!g.value) { kw.hidden = true; ok.disabled = true; return; }
    ok.disabled = true; k.disabled = true;
    readJSON('/api/regions?parent_id=' + encodeURIComponent(g.value)).then(function (rows) {
      var list = rows || [];
      if (!list.length) {  /* محافظة بلا مراكز: المحافظة نفسها هي المنطقة */
        kw.hidden = true; ok.disabled = false; return;
      }
      k.innerHTML = '<option value="">اختار المركز</option>' + list.map(function (x) {
        return '<option value="' + (+x.id) + '">' + String(x.name_ar || x.name || '').replace(/[&<>"]/g, function (c) { return ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]; }) + '</option>';
      }).join('');
      kw.hidden = false; k.disabled = false; ok.disabled = false;
    }).catch(function (e) {
      setErr('تعذّر تحميل المراكز: ' + (e && e.message ? e.message : e));
      ok.disabled = true;
    });
  }

  function onOk() {
    var g = q('#lqrg-g'), k = q('#lqrg-k'), kw = q('#lqrg-kw'), ok = q('#lqrg-ok');
    var useCenter = !kw.hidden, sel = useCenter ? k : g;
    if (!sel.value) { setErr(useCenter ? 'اختار المركز الأول.' : 'اختار المحافظة الأول.'); return; }
    var rid = +sel.value, name = sel.options[sel.selectedIndex] ? sel.options[sel.selectedIndex].text : '';
    setErr(''); ok.disabled = true; ok.textContent = 'جارٍ الحفظ…';
    function restore() { ok.disabled = false; ok.textContent = 'تأكيد المنطقة'; }
    try { localStorage.setItem('rg', String(rid)); localStorage.setItem('rgn', name); } catch (e) {}
    var save = token() ? readJSON('/api/me/region', { method: 'POST', body: { region_id: rid } }) : Promise.resolve(null);
    save.then(function () { restore(); finish(rid); }, function (e) {
      /* الحفظ في الحساب فشل: نرجّع الاختيار القديم ونوضّح السبب بدل ما نعيد الطلب بمنطقة مش محفوظة */
      try { localStorage.removeItem('rg'); localStorage.removeItem('rgn'); } catch (x) {}
      restore(); setErr('تعذّر حفظ المنطقة في حسابك: ' + (e && e.message ? e.message : e));
    });
  }

  function finish(rid) {
    if (!el || el.hidden) return;
    el.hidden = true;
    document.body.classList.remove('lqrg-open');
    document.body.style.overflow = bodyOverflow;
    var d = done; pending = null; done = null;
    if (rid) {
      try { window.dispatchEvent(new CustomEvent('laqino:region', { detail: { region_id: rid, region_name: (function () { try { return localStorage.getItem('rgn') || ''; } catch (e) { return ''; } })() } })); } catch (e) {}
    }
    if (d) d(rid || null);
  }

  /* نافذة واحدة بس: لو أكتر من طلب وقع في نفس الوقت، كلهم بيستنوا نفس اختيار المستخدم */
  function pick(opts) {
    opts = opts || {};
    if (pending) return pending;
    build();
    bodyOverflow = document.body.style.overflow;
    fillHint(opts);
    setErr('');
    var g = q('#lqrg-g'), k = q('#lqrg-k'), kw = q('#lqrg-kw'), ok = q('#lqrg-ok');
    g.innerHTML = '<option value="">اختار المحافظة</option>'; g.disabled = true; g.value = '';
    k.innerHTML = '<option value="">اختار المركز</option>'; kw.hidden = true;
    ok.disabled = true; ok.textContent = 'تأكيد المنطقة';
    el.hidden = false;
    document.body.classList.add('lqrg-open');
    document.body.style.overflow = 'hidden';
    pending = new Promise(function (res) { done = res; });
    readJSON('/api/regions?parent_id=1').then(function (rows) {
      g.innerHTML = '<option value="">اختار المحافظة</option>' + (rows || []).map(function (x) {
        return '<option value="' + (+x.id) + '">' + String(x.name_ar || x.name || '').replace(/[&<>"]/g, function (c) { return ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]; }) + '</option>';
      }).join('');
      g.disabled = false;
      if (g.focus) g.focus();
    }).catch(function (e) {
      g.innerHTML = '<option value="">تعذّر تحميل المحافظات — اقفل النافذة وافتحها تاني</option>';
      setErr(e && e.message ? e.message : 'تعذّر تحميل المناطق');
    });
    return pending;
  }

  /* guard: بيلفّ دالة الطلب — لو رجعت كود البوابة بيسأل عن المنطقة ويعيد نفس الطلب تلقائيًا */
  function guard(fn) {
    return function () {
      var self = this, args = arguments, rounds = 0;
      function attempt() {
        return Promise.resolve().then(function () { return fn.apply(self, args); }).catch(function (err) {
          if (!isGate(err) || rounds >= MAX_ROUNDS) throw err;
          rounds++;
          return pick({ code: codeOf(err), message: msgOf(err), regionName: regionNameOf(err) }).then(function (rid) {
            if (!rid) throw err;
            return attempt();
          });
        });
      }
      return attempt();
    };
  }

  window.LaqRegionGate = { pick: pick, guard: guard, isGate: isGate, codeOf: codeOf, open: function () { return pick({}); } };
})();

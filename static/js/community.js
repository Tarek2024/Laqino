/* لاقينو — «الدايرة» — منطق شاشات العضو (حزمة B)
   يستهلك عقد /api/community/* فقط (v1.1). بدون مكتبات، بدون onclick مضمّن:
   كل الأحداث مفوَّضة عبر data-act. خطتنا: خ2 (واجهة) وخ6-خ13 لمسارات العضو.
   ملاحظات v1.1 المطبَّقة هنا:
   - رفع صور البطاقة وصور البلاغات عبر POST /api/community/id-docs-upload (base64) ← {token}
     وليس /api/files (أسماء الحقول في /id-docs: id_front_token/id_back_token/selfie_token — بانتظار تأكيد المدمج).
   - كود التسليم يظهر مرة واحدة (POST /requests/{id}/code بعد مراجعة A) وإعادة توليد عبر POST .../code/regenerate.
   - GET /penalties/mine لشاشة التظلم، وإعادة رفع البطاقة بعد «retry» عبر POST /requests/{id}/id-docs.
   - POST /requests يرسل request_key لمنع التكرار، وGET /requests يدعم limit/before_id.
*/
(() => {
'use strict';

/* ---------- أساسيات ---------- */
const $ = (s, r) => (r || document).querySelector(s);
const $$ = (s, r) => [...(r || document).querySelectorAll(s)];
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const T = () => { try { return localStorage.getItem('t') || ''; } catch (e) { return ''; } };

const CAT_AR = { road: 'في السكة', market: 'هات من السوق', lost: 'حاجة ضاعت', small_errand: 'مشوار صغير', home_repair: 'تصليح بيت' };
const FIELD_AR = { where: 'فين', note: 'ملاحظة', what: 'إيه', when: 'إمتى' };
const catAr = k => CAT_AR[k] || k || '';
let ME = null;        // بيانات العضو من GET /me
let TEMPLATES = null; // قوالب النشر
let CUR_CAT = '';     // فلتر الفئة الحالي في الرئيسية
let REQ_CURSOR = null;// before_id للترقيم
let API_ERR_STATUS = 0; // حالة آخر خطأ API (لرسائل 409/423 المخصصة — مراجعة B بنود 4 و8)
const el = id => document.getElementById(id);

/* طبقة API — نفس نمط الموقع: Bearer من localStorage['t'] والخطأ نص عربي */
  var __API_MS=30000,__apiSig=function(ms){try{if(typeof AbortSignal!=='undefined'&&AbortSignal.timeout)return AbortSignal.timeout(ms);if(typeof AbortController!=='undefined'){var c=new AbortController();setTimeout(function(){c.abort()},ms);return c.signal}}catch(e){}return undefined};
const api = async (p, body) => {
  API_ERR_STATUS = 0;
  let r;
  try {
    r = await fetch('/api/community' + p, {
      method: body === undefined ? 'GET' : 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + T() },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: __apiSig(__API_MS)
    });
  } catch (e) { if (e && e.name === 'AbortError') throw 'الطلب اتأخر عن الرد، جرّب تاني'; throw 'لا يوجد اتصال بالإنترنت، حاول مرة أخرى'; }
  let j = null;
  try { j = await r.json(); } catch (e) { /* رد فاضي */ }
  if (!r.ok) { API_ERR_STATUS = r.status; throw (j && (j.error && j.error.message || j.error)) || 'خطأ ' + r.status; }
  return j;
};
/* رفع صور: مسارات مخصصة v1.1 (ليس /api/files) ← {token}
   kind: 'id' لبطاقة التوثيق | 'report' لصورة البلاغ — منفصلان لأن id-docs-upload يرد 409 للموثقين (مراجعة B بند 1) */
const uploadImage = async (b64, kind) => {
  const r = await fetch('/api/community/' + (kind === 'report' ? 'report-upload' : 'id-docs-upload'), {
    method: 'POST',
    signal: __apiSig(120000),  /* رفع صورة: مهلة أطول */
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + T() },
    body: JSON.stringify({ data: b64 })
  });
  const j = await r.json().catch(() => null);
  if (!r.ok) throw (j && (j.error && j.error.message || j.error)) || 'تعذّر رفع الصورة';
  return j;
};

/* ضغط الصورة وتحويلها base64 — نفس أسلوب الموقع الحالي */
const imgShrink = async f => {
  let s, w, h;
  try { s = await createImageBitmap(f, { imageOrientation: 'from-image' }); w = s.width; h = s.height; }
  catch (e) {
    s = await new Promise((ok, no) => { const i = new Image(), u = URL.createObjectURL(f); i.onload = () => { URL.revokeObjectURL(u); ok(i); }; i.onerror = () => no('تعذّر قراءة الصورة، جرّب صورة أخرى'); i.src = u; });
    w = s.naturalWidth; h = s.naturalHeight;
  }
  if (!w || !h) throw 'تعذّر قراءة الصورة، جرّب صورة أخرى';
  const r = Math.min(1, 1400 / Math.max(w, h)), c = document.createElement('canvas');
  c.width = Math.max(1, Math.round(w * r)); c.height = Math.max(1, Math.round(h * r));
  const x = c.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height);
  x.drawImage(s, 0, 0, c.width, c.height);
  const b = await new Promise(ok => c.toBlob(ok, 'image/jpeg', .85));
  if (!b) throw 'تعذّرت معالجة الصورة';
  if (b.size > 3900000) throw 'الصورة أكبر من 4 ميجابايت بعد الضغط؛ جرّب صورة أصغر';
  return b;
};
const imgB64 = b => new Promise((ok, no) => { const r = new FileReader(); r.onload = () => ok(String(r.result).split(',')[1]); r.onerror = () => no('تعذّرت قراءة الصورة'); r.readAsDataURL(b); });

/* ---------- أدوات عرض ---------- */
const toast = (m, kind) => {
  const t = el('toast');
  t.textContent = m; t.className = 'toast on' + (kind ? ' ' + kind : '');
  clearTimeout(toast._t); toast._t = setTimeout(() => t.classList.remove('on'), 3200);
};
const AV_COLORS = ['#1b3f86', '#f28c1b', '#c2437f', '#0a7a3b', '#6a4fb3', '#b3541e'];
const avColor = n => AV_COLORS[[...String(n || '')].reduce((a, c) => a + c.charCodeAt(0), 0) % AV_COLORS.length];
const initial = n => esc((String(n || '؟').trim()[0]) || '؟');
// السيرفر بيخزّن UTC بصيغة "YYYY-MM-DD HH:MM:SS" من غير منطقة: لازم نقراها UTC مش توقيت الجهاز
const tsMs = ts => typeof ts === 'number' ? (ts < 1e12 ? ts * 1000 : ts)
  : (/^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(:\d{2})?$/.test(String(ts)) ? Date.parse(String(ts).replace(' ', 'T') + 'Z') : +new Date(ts));
const fdt = ts => { const d = new Date(tsMs(ts)); if (isNaN(d)) return ''; return d.toLocaleString('ar-EG', { timeZone: 'Africa/Cairo', day: 'numeric', month: 'long', hour: 'numeric', minute: '2-digit' }); };
const ago = ts => {
  if (!ts) return '';
  const d = tsMs(ts);
  const m = Math.max(0, Math.round((Date.now() - d) / 60000));
  if (m < 1) return 'دلوقتي';
  if (m < 60) return 'من ' + m + ' دقيقة';
  const h = Math.round(m / 60);
  if (h < 24) return 'من ' + h + (h === 1 ? ' ساعة' : h === 2 ? ' ساعتين' : h <= 10 ? ' ساعات' : ' ساعة');
  const dd = Math.round(h / 24);
  return 'من ' + dd + (dd === 1 ? ' يوم' : dd === 2 ? ' يومين' : dd <= 10 ? ' أيام' : ' يوم');
};
const STATUS_TXT = { open: 'مفتوح', accepted: 'اتقبل', delivered: 'اتسلّم', confirmed: 'تم بنجاح', cancelled: 'ملغي', review: 'قيد المراجعة', rejected: 'مرفوض', frozen: 'مجمّد' };
const STATUS_CLS = { open: 'ok', accepted: 'warn', delivered: 'warn', confirmed: 'gray', cancelled: 'gray', review: 'bad', rejected: 'bad', frozen: 'bad' };
const statusTag = st => `<span class="tag ${STATUS_CLS[st] || 'gray'}">${esc(STATUS_TXT[st] || st)}</span>`;
const skelCards = n => Array(n).fill('<div class="skl"><div class="top"><div class="circ"></div><div style="flex:1"><div class="ln w70"></div><div class="ln w40"></div></div></div><div class="ln"></div><div class="ln w55"></div></div>').join('');
const emptyBox = (ic, txt) => `<div class="empty"><span class="ic">${ic}</span>${esc(txt)}</div>`;

/* ---------- Bottom sheet ---------- */
const openSheet = html => {
  el('sheet').innerHTML = '<div class="grab"></div>' + html;
  el('sheet-ov').classList.add('on'); el('sheet').classList.add('on');
};
const closeSheet = () => { el('sheet-ov').classList.remove('on'); el('sheet').classList.remove('on'); };

/* ---------- الهيدر ---------- */
const setHeader = (title, back) => {
  el('hd').innerHTML = back
    ? `<div class="row-top"><button class="back" data-act="back" aria-label="رجوع"><svg viewBox="0 0 24 24"><path d="M9 6l6 6-6 6"/></svg></button><h1 class="ttl">${esc(title)}</h1><span class="brand">دايرة لاقينو</span></div>`
    : `<div class="row-top"><h1 class="ttl" style="font-size:1rem;opacity:.9">دايرة لاقينو</h1></div>`;
};
const setHomeHeader = () => {
  const n = ME ? ME.nickname : '';
  el('hd').innerHTML = `
    <div style="position:relative;z-index:1">
      <div class="cmn-greet">أهلاً يا ${esc(n)}</div>
      <p class="cmn-sub" id="hd-sub">طلبات قريبتك منهاردة</p>
      <div class="cmn-pill"><span class="dot"></span>${esc(ME.title || '')} • رصيد الثقة ${esc(ME.trust)}${ME.id_status === 'approved' ? ' • بطاقة موثقة ✔' : ''}</div>
      <div class="cmn-quick">
        <button data-act="go" data-h="#/mine">طلباتي</button>
        <button data-act="go" data-h="#/verify">التوثيق${ME.id_status === 'approved' ? ' ✔' : ME.id_status === 'pending' ? ' (قيد المراجعة)' : ''}</button>
        <button data-act="go" data-h="#/notifs">الإشعارات</button>
        <button data-act="go" data-h="#/me">حسابي</button>
      </div>
    </div>`;
};

/* ---------- FAB والشريط ---------- */
const showFab = on => { el('fab').hidden = !on; };

/* ================= شاشة الانضمام بالدعوة (خ7) ================= */
const suggestNick = () => 'جار ' + (100 + Math.floor(Math.random() * 900));
const renderJoin = () => {
  setHeader('انضمام بالدعوة', true); showFab(false);
  el('m').innerHTML = `
  <div class="crd">
    <p class="mut" style="text-align:center;font-weight:700;margin:0 0 10px">رصيدك هنا مش فلوس، رصيدك ثقتك</p>
    <h2>عندك دعوة؟</h2>
    <div class="fld"><label for="j-code">كود الدعوة</label><input class="inp" id="j-code" placeholder="اكتب كود الدعوة (٨ حروف وأرقام)" autocomplete="off" dir="ltr" style="text-align:left"></div>
    <div class="fld"><label for="j-nick">الكنية اللي هتظهر للناس</label><input class="inp" id="j-nick" value="${esc(suggestNick())}"><div class="hint">اقتراح، تقدر تغيّره — الكنية بس اللي تظهر، ممنوع أسماء أو أرقام تليفون.</div></div>
    <div class="fld"><label for="j-gender">النوع (اختياري — مطلوب لطلبات «حريمي بس»)</label>
      <select class="sel" id="j-gender"><option value="">مش هقول</option><option value="m">راجل</option><option value="f">ست</option></select></div>
    <button class="btn btn-pri btn-block" data-act="join">ادخل الدايرة</button>
  </div>
  <div class="crd">
    <h3>الدعوة جاية منين؟</h3>
    <p>جدع 120 — تزكيته ليك بتتسجل، ولو خالفت بيتحاسب هو كمان (−8).<br>دعواتك الشهرية لما تدخل: 2 (جار).</p>
  </div>
  <div class="note-dashed">ليه؟ دخولك بنفس حساب لاقينو بتاعك (رقم الموبايل)، مفيش باسورد جديد. من غير كود دعوة مفيش دخول في التجربة.</div>`;
  el('m').querySelector('[data-act=join]').addEventListener('click', async () => {
    const code = el('j-code').value.trim(), nickname = el('j-nick').value.trim(), gender = el('j-gender').value;
    if (!code) return toast('اكتب كود الدعوة', 'err');
    if (!nickname) return toast('اكتب كنيتك', 'err');
    try {
      const b = { code, nickname };
      if (gender) b.gender = gender;
      const r = await api('/join', b);
      ME = r.member || r;
      try { ME = await api('/me'); } catch (e) { }
      toast('أهلاً بيك في الدايرة يا ' + (ME.nickname || ''), 'ok');
      location.hash = '#/home';
    } catch (e) { toast(String(e), 'err'); }
  });
};

/* ================= شاشة التوثيق بمرحلتين (خ8) ================= */
const ID_STEPS = [
  ['none', 1], ['rejected', 1], ['pending', 2], ['approved', 3], ['basic', 2]
];
const renderVerify = async () => {
  setHeader('التوثيق بمرحلتين', true); showFab(false);
  const st = ME ? (ME.id_status || 'none') : 'none';
  const stage = st === 'approved' ? 3 : st === 'pending' ? 2 : 1;
  el('m').innerHTML = `
  <div class="crd">
    <h2>مرحلتين وأنت جاهز</h2>
    <div class="steps">
      <div class="st ${stage >= 1 ? (stage > 1 ? 'done' : 'cur') : ''}">أساسي<br><small>تصفح + طلب في اليوم</small></div>
      <div class="st ${stage === 2 ? 'cur' : stage > 2 ? 'done' : ''}">قيد المراجعة<br><small>حتى 24 ساعة</small></div>
      <div class="st ${stage === 3 ? 'done' : ''}">بطاقة ✔<br><small>تقبل الطلبات</small></div>
    </div>
    <div id="vf-body"></div>
  </div>
  <div class="note-dashed">صور البطاقة بتترفع مشفرة النقل وتتشاف بس من مراجع الهوية والمدير، بعلامة مائية وتسجيل في سجل التدقيق. مفيش حذف تلقائي — المسح للمالك بس.</div>`;
  const body = el('vf-body');
  if (st === 'pending') {
    body.innerHTML = `<p class="mut">صورك قيد المراجعة اليدوية، هيوصلك إشعار بالنتيجة.</p><p><span class="tag warn">قيد المراجعة</span></p>`;
  } else if (st === 'approved') {
    body.innerHTML = `<p><span class="tag ok">بطاقة موثقة ✔</span></p><p class="mut">تقدر تقبل الطلبات وتنفّذها. إجمالي ثقتك: ${esc(ME.trust)}.</p>`;
  } else {
    body.innerHTML = `
      ${st === 'rejected' ? '<p><span class="tag bad">مرفوضة</span> <small>ارفع صور أوضح وحاول تاني.</small></p>' : ''}
      <p class="mut">صوّر البطاقة وجه وظهر وسيلفي واضح (نور كويس، من غير فلتر):</p>
      <div class="fld"><div class="upl" id="up-front">وجه البطاقة<input type="file" accept="image/jpeg,image/png,image/webp" data-kind="front"></div></div>
      <div class="fld"><div class="upl" id="up-back">ظهر البطاقة<input type="file" accept="image/jpeg,image/png,image/webp" data-kind="back"></div></div>
      <div class="fld"><div class="upl" id="up-selfie">سيلفي واضح<input type="file" accept="image/jpeg,image/png,image/webp" data-kind="selfie"></div></div>
      <button class="btn btn-pri btn-block" data-act="id-submit" disabled>ابعت للمراجعة</button>`;
    const toks = {};
    $$('.upl input', body).forEach(inp => inp.addEventListener('change', async () => {
      const f = inp.files && inp.files[0]; if (!f) return;
      const box = inp.closest('.upl');
      try {
        box.textContent = 'جارٍ الرفع…'; box.appendChild(inp);
        const b = await imgShrink(f);
        const r = await uploadImage(await imgB64(b), 'id');
        toks[inp.dataset.kind] = r.token;
        box.classList.add('done'); box.textContent = 'تم الرفع ✔'; box.appendChild(inp);
        const im = document.createElement('img'); im.src = URL.createObjectURL(b); im.alt = 'معاينة'; box.appendChild(im);
        if (toks.front && toks.back && toks.selfie) body.querySelector('[data-act=id-submit]').disabled = false;
      } catch (e) { box.textContent = 'حاول تاني'; box.appendChild(inp); toast(String(e), 'err'); }
    }));
    body.querySelector('[data-act=id-submit]').addEventListener('click', async () => {
      try {
        if (st === 'rejected' && location.hash.includes('/r/')) { /* إعادة الرفع لطلب محدد */ }
        if (st === 'rejected') {
          /* v1.1: إعادة بعد retry عبر POST /requests/{id}/id-docs عند ارتباطها بطلب، هنا الرفع العام */
        }
        await api('/id-docs', { id_front_token: toks.front, id_back_token: toks.back, selfie_token: toks.selfie });
        ME.id_status = 'pending';
        toast('وصلت الصور للمراجعة', 'ok'); renderVerify();
      } catch (e) { toast(String(e), 'err'); }
    });
  }
};

/* ================= الرئيسية (خ2/خ10) ================= */
const catChips = () => {
  const cats = [];
  (TEMPLATES || []).forEach(t => { if (t.category && !cats.some(c => c.name === t.category)) cats.push({ name: t.category, wo: !!t.women_only }); });
  return `<div class="cmn-chips"><button class="chip${CUR_CAT === '' ? ' on' : ''}" data-act="cat" data-v="">الكل</button>` +
    cats.map(c => `<button class="chip${c.wo ? ' wo' : ''}${CUR_CAT === c.name ? ' on' : ''}" data-act="cat" data-v="${esc(c.name)}">${esc(catAr(c.name))}</button>`).join('') + '</div>';
};
const reqCard = r => `
  <article class="crd" data-act="open-req" data-id="${esc(r.id)}" style="cursor:pointer">
    <div class="req-head">
      <div class="av" style="background:${avColor(r.nickname)}">${initial(r.nickname)}</div>
      <div class="tt"><b>${esc(r.title)}</b><span class="meta">${esc(r.nickname)} • ${ago(r.created_at)}</span></div>
    </div>
    ${r.summary ? `<p class="req-desc">${esc(r.summary)}</p>` : ''}
    <div class="tagrow">
      <span class="tag">${esc(catAr(r.category))}</span>
      ${r.budget ? `<span class="tag warn">${esc(r.budget)} جنيه</span>` : ''}
      ${r.title_rank ? `<span class="tag ok">✔ ${esc(r.title_rank)}</span>` : ''}
      ${r.status && r.status !== 'open' ? statusTag(r.status) : ''}
    </div>
    <div class="btn-row">
      ${r.is_mine
        ? `<span class="tag ok">طلبك</span><button class="btn btn-ghost" data-act="open-req" data-id="${esc(r.id)}">افتح / رد على الأسئلة</button>`
        : `<button class="btn btn-ghost" data-act="ask-req" data-id="${esc(r.id)}">اسأل</button>
      <button class="btn btn-ok" data-act="open-req" data-id="${esc(r.id)}">${ME && ME.id_status === 'approved' && ME.area_status !== 'collecting' ? 'اقبل الطلب' : 'التفاصيل'}</button>`}
    </div>
  </article>`;
const loadRequests = async reset => {
  const list = el('req-list');
  if (reset) { REQ_CURSOR = null; list.innerHTML = skelCards(3); }
  try {
    let p = '/requests?limit=20';
    if (CUR_CAT) p += '&category=' + encodeURIComponent(CUR_CAT);
    if (REQ_CURSOR) p += '&before_id=' + encodeURIComponent(REQ_CURSOR);
    const rs = await api(p);
    const arr = Array.isArray(rs) ? rs : (rs.items || []);
    if (reset) list.innerHTML = '';
    if (!arr.length && reset) { list.innerHTML = emptyBox('🌾', 'مفيش طلبات هنا لسه — اسحب للتحديث أو انشر أول طلب.'); return; }
    list.insertAdjacentHTML('beforeend', arr.map(reqCard).join(''));
    if (arr.length) REQ_CURSOR = arr[arr.length - 1].id;
    el('more-wrap').innerHTML = arr.length >= 20 ? '<button class="btn btn-ghost btn-block" data-act="more">طلبات أقدم</button>' : '';
  } catch (e) {
    if (reset) list.innerHTML = emptyBox('📡', 'تعذّر التحميل: ' + String(e));
  }
};
const homeBanners = () => {
  if (!ME) return '';
  let h = '';
  const st = ME.id_status || 'none';
  if (st === 'none') h += '<div class="crd" style="border:2px solid #f0b429"><b>وثّق بطاقتك عشان تقبل الطلبات</b><p class="mut">لحد ما توثّق تقدر تنشر طلب في اليوم بس، ومش هتقدر تقبل طلب حد. خد دقيقتين.</p><button class="btn btn-pri" data-act="go" data-h="#/verify">ابدأ التوثيق</button></div>';
  else if (st === 'pending') h += '<div class="crd"><b>بطاقتك قيد المراجعة</b><p class="mut">هيوصلك إشعار بالنتيجة. لحد وقتها مش هتقدر تقبل طلبات.</p></div>';
  else if (st === 'rejected') h += '<div class="crd" style="border:2px solid #e5484d"><b>التوثيق اترفض</b><p class="mut">ارفع صور أوضح وحاول تاني.</p><button class="btn btn-pri" data-act="go" data-h="#/verify">حاول تاني</button></div>';
  if (st === 'approved' && ME.area_status === 'collecting') h += '<div class="crd"><b>منطقتك لسه بتجمّع أعضاء</b><p class="mut">قبول الطلبات بيتفتح أول ما المنطقة تتفعّل. تقدر تنشر طلباتك من دلوقتي.</p></div>';
  return h;
};
const renderHome = async () => {
  setHomeHeader(); showFab(true);
  el('m').innerHTML = skelCards(3);
  if (!TEMPLATES) { try { TEMPLATES = await api('/templates'); } catch (e) { TEMPLATES = []; } }
  el('m').innerHTML = `<div class="ptr" id="ptr"><span class="spin"></span>بنحدّث…</div>${homeBanners()}${catChips()}<div id="req-list">${skelCards(3)}</div><div id="more-wrap"></div>`;
  loadRequests(true);
  setupPtr();
};
const setupPtr = () => {
  const main = el('m'), ptr = el('ptr');
  let y0 = null, pulling = false;
  main.addEventListener('touchstart', e => { if (window.scrollY <= 0) { y0 = e.touches[0].clientY; pulling = true; } }, { passive: true });
  main.addEventListener('touchmove', e => {
    if (!pulling) return;
    const dy = e.touches[0].clientY - y0;
    if (dy > 30) ptr.classList.add('on');
  }, { passive: true });
  main.addEventListener('touchend', async () => {
    if (!pulling) return; pulling = false;
    if (ptr.classList.contains('on')) { await loadRequests(true); }
    ptr.classList.remove('on');
  });
};

/* ================= طلباتي ================= */
const renderMine = async () => {
  setHeader('طلباتي', true); showFab(true);
  el('m').innerHTML = skelCards(2);
  let rs = [];
  try { rs = await api('/requests?mine=1&limit=50'); } catch (e) { rs = []; }
  el('m').innerHTML = rs.length ? rs.map(r => `
    <article class="crd" data-act="open-req" data-id="${esc(r.id)}" style="cursor:pointer">
      <div class="tt"><b>${esc(r.title)}</b><span class="meta">${r.is_mine ? 'طلبك' : 'انت المنفّذ'} • ${esc(fdt(r.created_at))}</span></div>
      <div class="tagrow">${statusTag(r.status)}<span class="tag">${esc(catAr(r.category))}</span>${r.budget ? `<span class="tag warn">${esc(r.budget)} جنيه</span>` : ''}</div>
    </article>`).join('') : emptyBox('📋', 'لسه ما نشرتش ولا نفّذت أي طلب.');
};

/* ================= نشر طلب من قالب (خ9/خ10) ================= */
const fieldInput = f => {
  const id = 'pf-' + f.key, req = f.required ? ' required' : '';
  if (f.type === 'select') return `<select class="sel" id="${esc(id)}" data-key="${esc(f.key)}"${req}><option value="">اختار…</option>${(f.options || []).map(o => `<option>${esc(o)}</option>`).join('')}</select>`;
  if (f.type === 'textarea' || f.type === 'longtext') return `<textarea class="inp" id="${esc(id)}" data-key="${esc(f.key)}"${req}></textarea>`;
  if (f.type === 'number') return `<input class="inp" id="${esc(id)}" data-key="${esc(f.key)}" type="number" inputmode="numeric"${req}>`;
  return `<input class="inp" id="${esc(id)}" data-key="${esc(f.key)}"${req}>`;
  /* قرار المعمارية (مراجعة B بند 2): حقول الصور اتشالت من قوالب التجربة — لا نعرض رفع صور في فورم الطلب */
};
const renderPost = async () => {
  setHeader('انشر طلب', true); showFab(false);
  el('m').innerHTML = `<div id="post-body">${skelCards(1)}</div>`;
  try { if (!TEMPLATES) TEMPLATES = await api('/templates'); } catch (e) { el('post-body').innerHTML = emptyBox('📡', String(e)); return; }
  const body = el('post-body');
  if (!TEMPLATES.length) { body.innerHTML = emptyBox('📭', 'مفيش قوالب متاحة في منطقتك دلوقتي.'); return; }
  body.innerHTML = `
    <div class="crd">
      <h2>اختار نوع الطلب</h2>
      <div class="cmn-chips" id="tpl-chips">${TEMPLATES.map((t, i) => `<button class="chip${t.women_only ? ' wo' : ''}${i === 0 ? ' on' : ''}" data-tpl="${esc(t.id)}">${esc(t.name)}</button>`).join('')}</div>
      <div id="tpl-form"></div>
    </div>
    <div class="note-dashed">طلب واحد في اليوم في المرحلة الأولى (من الخادم). الفئات الطبية ممنوعة في التجربة. الأسئلة والردود بالكنية بس — ممنوع أسماء وتليفونات.</div>`;
  const form = el('tpl-form');
  let cur = TEMPLATES[0];
  const draw = () => {
    form.innerHTML = `
      ${cur.women_only ? '<p><span class="tag pink">حريمي بس</span> <small>يتطلب بطاقة معتمدة.</small></p>' : ''}
      ${(cur.fields || []).map(f => `<div class="fld"><label for="pf-${esc(f.key)}">${esc(f.label)}${f.required ? ' *' : ''}</label>${fieldInput(f)}</div>`).join('')}
      <div class="fld"><label for="pf-budget">الميزانية (جنيه — اختياري)</label><input class="inp" id="pf-budget" type="number" inputmode="numeric" min="0" placeholder="مثال: 30"></div>
      <button class="btn btn-pri btn-block" data-act="pub">انشر الطلب</button>`;
    form.querySelector('[data-act=pub]').addEventListener('click', async () => {
      const data = {};
      for (const inp of $$('[data-key]', form)) {
        if (inp.required && !inp.value.trim()) { inp.focus(); return toast('كمّل الحقول المطلوبة', 'err'); }
        if (inp.value.trim()) data[inp.dataset.key] = inp.value.trim();
      }
      const b = { template_id: cur.id, data, request_key: 'rq-' + Date.now() + '-' + Math.random().toString(36).slice(2, 10) };
      const bud = el('pf-budget').value.trim(); if (bud) b.budget = +bud;
      try {
        const r = await api('/requests', b);
        toast(r.status === 'review' ? 'طلبك راح للمراجعة الأول' : 'اتنشر طلبك', 'ok');
        location.hash = '#/r/' + r.id;
      } catch (e) { toast(String(e), 'err'); }
    });
  };
  el('tpl-chips').addEventListener('click', e => {
    const b = e.target.closest('[data-tpl]'); if (!b) return;
    $$('#tpl-chips .chip').forEach(c => c.classList.toggle('on', c === b));
    cur = TEMPLATES.find(t => String(t.id) === b.dataset.tpl) || cur;
    draw();
  });
  draw();
};

/* ================= تفاصيل الطلب: أسئلة وردود + قبول + تسليم (خ10/خ11) ================= */
let CUR_REQ = null;
const qaHtml = msgs => (msgs || []).map(m =>
  m.kind === 'reply'
    ? `<div class="qa"><div class="a"><b>${esc(m.nickname)} (صاحب الطلب):</b> ${esc(m.body)} <small class="mut">${ago(m.created_at)}</small></div></div>`
    : `<div class="qa"><div class="q"><b>${esc(m.nickname)}:</b> ${esc(m.body)} <small class="mut">${ago(m.created_at)}</small></div></div>`
).join('');
const handoverHtml = r => {
  const mine = !!r.is_mine; // مراجعة B بند 3: الاعتماد على is_mine/accepted_by_me من الخادم
  if (r.status === 'accepted') {
    if (mine) return `<div class="crd"><h3>التسليم بالكود</h3><p class="mut">الكود 4 أرقام ليك أنت بس — ميديهوش للإدارة ولا لأي حد غير اللي هيسلّمك وش لوش. بيظهر مرة واحدة.</p>
         <div id="code-view"></div>
         <div class="btn-row"><button class="btn btn-navy" data-act="code-show">اعرض كود التسليم</button><button class="btn btn-ghost" data-act="code-regen">ولّد كود جديد</button></div></div>`;
    if (r.accepted_by_me) return `<div class="crd"><h3>سلّم بالكود</h3><p class="mut">خد كود الـ 4 أرقام من صاحب الطلب عند التسليم. 3 محاولات غلط بتجمّد الطلب للمراجعة.</p>
         <div class="fld"><input class="inp code-in" id="d-code" maxlength="4" inputmode="numeric" pattern="[0-9]*" placeholder="••••"></div>
         <button class="btn btn-ok btn-block" data-act="deliver">أكّد التسليم</button></div>`;
    return `<div class="crd"><h3>الطلب قيد التنفيذ</h3><p class="mut">جار موثق قبل الطلب وبينفّذه دلوقتي.</p></div>`;
  }
  if (r.status === 'delivered') {
    if (mine) return `<div class="crd"><h3>استلمت سليم؟</h3><p class="mut">أكّد الاستلام عشان نقفل العملية ونحسب الثقة للطرفين. التأكيد خلال 72 ساعة.</p>
         <button class="btn btn-ok btn-block" data-act="confirm">استلمت سليم ✔</button></div>`;
    if (r.accepted_by_me) return `<div class="crd"><h3>بانتظار تأكيد الاستلام</h3><p class="mut">التسليم اتسجل بالكود. لو صاحب الطلب مأكّدش خلال 72 ساعة هنسأل الطرفين قبل القفل التلقائي.</p></div>`;
    return `<div class="crd"><h3>التسليم اتسجل</h3><p class="mut">بانتظار تأكيد صاحب الطلب لقفل العملية.</p></div>`;
  }
  return '';
};
const renderDetail = async id => {
  setHeader('تفاصيل الطلب', true); showFab(false);
  el('m').innerHTML = skelCards(2);
  let r;
  try { r = CUR_REQ = await api('/requests/' + id); } catch (e) { el('m').innerHTML = emptyBox('📡', String(e)); return; }
  const mine = !!r.is_mine;
  const canAccept = ME && ME.id_status === 'approved' && ME.area_status !== 'collecting' && !mine && r.status === 'open';
  const dataRows = r.data && typeof r.data === 'object'
    ? Object.entries(r.data).map(([k, v]) => `<p class="req-desc"><small class="mut">${esc(FIELD_AR[k] || ((TEMPLATES || []).flatMap(t => t.fields || []).find(f => f.key === k) || {}).label || k)}:</small> ${esc(typeof v === 'object' ? '[صورة]' : v)}</p>`).join('') : '';
  el('m').innerHTML = `
    <div class="crd">
      <div class="req-head">
        <div class="av" style="background:${avColor(r.nickname)}">${initial(r.nickname)}</div>
        <div class="tt"><b>${esc(r.title)}</b><span class="meta">${esc(r.nickname)} — رصيد ثقة ${esc(r.trust != null ? r.trust : '—')}</span></div>
      </div>
      <div class="tagrow">${statusTag(r.status)}${r.category ? `<span class="tag">${esc(catAr(r.category))}</span>` : ''}${r.women_only ? '<span class="tag pink">حريمي بس</span>' : ''}</div>
      ${r.description ? `<p class="req-desc">${esc(r.description)}</p>` : ''}${dataRows}
      ${r.status === 'open' && !mine && ME && ME.area_status === 'collecting' ? '<p class="mut">منطقتك لسه بتجمّع أعضاء — قبول الطلبات بيتفتح أول ما المنطقة تتفعّل.</p>' : ''}
      <p class="mut">اتنشر ${esc(fdt(r.created_at))} (${ago(r.created_at)})${r.budget ? ' — الميزانية ' + esc(r.budget) + ' جنيه' : ''}</p>
      <div class="btn-row">
        ${r.status === 'open' && !mine ? `<button class="btn btn-ok" data-act="accept" ${canAccept ? '' : 'disabled'}>اقبل الطلب${canAccept ? '' : (ME && ME.area_status === 'collecting' ? ' (المنطقة لسه مفتحتش)' : ' (بطاقة مرحلة 2)')}</button>` : ''}
        ${mine && r.status === 'open' ? '<button class="btn btn-bad-o" data-act="cancel-req">إلغاء الطلب</button>' : ''}
        ${(mine ? ['accepted', 'delivered', 'confirmed', 'frozen'].includes(r.status) : (r.status === 'open' || r.accepted_by_me)) ? '<button class="btn btn-bad-o" data-act="report">بلاغ</button>' : ''}
      </div>
    </div>
    ${handoverHtml(r)}
    <div class="crd">
      <h3>الأسئلة والردود (كلها بالكنية)</h3>
      <div id="qa-list">${qaHtml(r.messages) || '<p class="mut">لسه مفيش أسئلة — اسأل براحتك.</p>'}</div>
      ${(r.status === 'open' || (mine && r.status === 'accepted')) ? `<div class="fld" style="margin-top:12px"><input class="inp" id="qa-in" placeholder="${mine ? 'اكتب ردك…' : 'اسأل سؤال… (بيظهر بكنيتك بس)'}"></div>
      <button class="btn btn-navy" data-act="ask-send">${mine ? 'ابعت الرد' : 'ابعت السؤال'}</button>` : ''}
      ${mine ? '<div class="hint mut" style="margin-top:6px">أنت صاحب الطلب — ردودك بتظهر بلون مميز.</div>' : ''}
    </div>
    <div class="note-dashed">ليه؟ مفيش أسماء ولا تليفونات. التواصل على الطلب نفسه لحد ما العملية تتأكد بالكود. رقمك مش بيظهر لأي حد.</div>`;
};
const detailAction = async (act, btn) => {
  const id = CUR_REQ && CUR_REQ.id;
  try {
    if (act === 'accept') {
      btn.disabled = true;
      await api('/requests/' + id + '/accept', {});
      toast('كسبت القبول — تواصل على الطلب وسلّم بالكود', 'ok');
      renderDetail(id);
    } else if (act === 'cancel-req') {
      await api('/requests/' + id + '/cancel', {});
      toast('اتلغى الطلب', 'ok'); renderDetail(id);
    } else if (act === 'ask-send') {
      const v = el('qa-in').value.trim(); if (!v) return;
      const mine = !!CUR_REQ.is_mine;
      await api('/requests/' + id + (mine ? '/reply' : '/ask'), { body: v });
      renderDetail(id);
    } else if (act === 'code-show') {
      const r = await api('/requests/' + id + '/code', {}); // v1.1: إصدار الكود POST (كان GET)
      el('code-view').innerHTML = `<div class="code-box">${String(r.code).padStart(4, '0').split('').map(d => `<span class="dg">${esc(d)}</span>`).join('')}</div><p class="mut" style="text-align:center">احفظه كويس — مش هيظهر تاني.</p>`;
      btn.disabled = true;
    } else if (act === 'code-regen') {
      await api('/requests/' + id + '/code/regenerate', {});
      el('code-view').innerHTML = ''; toast('اتولّد كود جديد واتصفّرت المحاولات', 'ok');
    } else if (act === 'deliver') {
      const code = el('d-code').value.trim();
      if (!/^\d{4}$/.test(code)) return toast('الكود 4 أرقام', 'err');
      await api('/requests/' + id + '/deliver', { code });
      toast('اتسلّم — بانتظار تأكيد صاحب الطلب', 'ok'); renderDetail(id);
    } else if (act === 'confirm') {
      await api('/requests/' + id + '/confirm', {});
      toast('اتقفلت العملية بنجاح — شكراً يا جدع', 'ok'); renderDetail(id);
    } else if (act === 'report') {
      openSheet(`
        <h3>بلاغ على الطلب</h3>
        <div class="fld"><label for="rp-reason">السبب</label>
          <select class="sel" id="rp-reason">
            <option value="off_app_deal">تلفون أو اسم أو اتفاق بره التطبيق</option>
            <option value="unsafe">خطر على السلامة</option>
            <option value="fake_request">طلب وهمي</option>
            <option value="harassment">كلام جارح أو تحرش</option>
            <option value="medical">محتوى طبي ممنوع</option>
            <option value="fraud">نصب أو احتيال</option>
            <option value="other">أخرى</option>
          </select></div>
        <div class="fld"><label for="rp-body">الوصف (إجباري)</label><textarea class="inp" id="rp-body" placeholder="اشرح اللي حصل…"></textarea></div>
        <div class="fld"><div class="upl" id="rp-upl">صورة توضيح (اختياري)<input type="file" accept="image/jpeg,image/png,image/webp"></div></div>
        <div class="btn-row"><button class="btn btn-ghost" data-act="sheet-close">إلغاء</button><button class="btn btn-bad" data-act="report-send">ابعت البلاغ</button></div>`);
      const upl = el('rp-upl');
      upl.querySelector('input').addEventListener('change', async e => {
        const f = e.target.files && e.target.files[0]; if (!f) return;
        try { upl.textContent = 'جارٍ الرفع…'; upl.appendChild(e.target); const b = await imgShrink(f); const r = await uploadImage(await imgB64(b), 'report'); upl.dataset.token = r.token; upl.classList.add('done'); upl.textContent = 'تم الرفع ✔'; upl.appendChild(e.target); }
        catch (er) { toast(String(er), 'err'); }
      });
    } else if (act === 'report-send') {
      const body = el('rp-body').value.trim();
      if (body.length < 5) return toast('اكتب وصف واضح للبلاغ', 'err');
      const b = { reason: el('rp-reason').value, body };
      const tok = el('rp-upl').dataset.token; if (tok) b.image_token = tok;
      await api('/requests/' + id + '/report', b);
      closeSheet(); toast('بلاغك وصل — كبير الحتة هيراجعه الأول', 'ok');
    }
  } catch (e) {
    if (btn && act === 'accept') btn.disabled = false;
    if (act === 'code-show' && API_ERR_STATUS === 409) {
      /* مراجعة B بند 4: الكود اتعرض قبل كده */
      toast('الكود اتعرض قبل كده ومش بيظهر تاني — لو نسيته، دوس «ولّد كود جديد»', 'err');
    } else if (act === 'deliver' && API_ERR_STATUS === 423) {
      /* مراجعة B بند 8: المحاولات خلصت والطلب اتجمّد */
      toast('المحاولات خلصت — الطلب اتجمّد للمراجعة', 'err');
      renderDetail(id);
    } else {
      toast(String(e), 'err');
    }
    if (act === 'accept' && /سبقك|409/.test(String(e))) renderDetail(id);
  }
};

/* ================= الملف الشخصي: الثقة والدعوات (خ12) ================= */
const RING_R = 40, RING_C = 2 * Math.PI * RING_R;
const trustRing = total => {
  const cap = Math.max(50, Math.ceil((total + 1) / 50) * 50);
  const off = RING_C * (1 - Math.min(1, total / cap));
  return `<div class="trust-ring">
    <svg width="92" height="92" viewBox="0 0 92 92">
      <circle class="bgc" cx="46" cy="46" r="${RING_R}" fill="none" stroke-width="9"/>
      <circle class="fgc" cx="46" cy="46" r="${RING_R}" fill="none" stroke-width="9" stroke-dasharray="${RING_C}" stroke-dashoffset="${off}"/>
    </svg>
    <div class="num"><b>${esc(total)}</b><span>نقطة ثقة</span></div></div>`;
};
const renderProfile = async () => {
  setHeader('حسابي في الدايرة', true); showFab(false);
  el('m').innerHTML = skelCards(2);
  let trust = { total: 0, events: [] }, invites = [];
  try { trust = await api('/trust'); } catch (e) { /* نكمل بالباقي */ }
  try { invites = await api('/invites'); } catch (e) { /* نكمل */ }
  const st = ME.stats || {};
  el('m').innerHTML = `
    <div class="crd">
      <p class="mut" style="text-align:center;font-weight:700;margin:0 0 10px">رصيدك هنا مش فلوس، رصيدك ثقتك</p>
      <div class="trust-hero">
        ${trustRing(trust.total != null ? trust.total : ME.trust)}
        <div>
          <h2 style="margin:0">${esc(ME.nickname)}</h2>
          <div class="tagrow" style="margin:8px 0 0">
            <span class="tag">${esc(ME.title || 'جار')}</span>
            ${ME.id_status === 'approved' ? '<span class="tag ok">بطاقة ✔</span>' : `<span class="tag warn">${esc({ none: 'غير موثق', pending: 'قيد مراجعة', rejected: 'مرفوضة' }[ME.id_status] || 'أساسي')}</span>`}
            ${ME.suspended_until ? '<span class="tag bad">موقوف مؤقتًا</span>' : ''}
          </div>
        </div>
      </div>
      ${(ME.badges || []).length ? `<div class="divider"></div><div class="badge-list">${ME.badges.map(b => `<span class="bdg">${esc(b)}</span>`).join('')}</div>` : ''}
    </div>
    <div class="crd">
      <div class="stat-row">
        <div class="stc"><b>${esc(st.ops || 0)}</b><span>عملية</span></div>
        <div class="stc"><b>${esc(st.vouches || 0)}</b><span>تزكية</span></div>
        <div class="stc"><b>${esc(st.reports || 0)}</b><span>بلاغ</span></div>
      </div>
    </div>
    <div class="crd">
      <h3>حركات الثقة</h3>
      <div>${(trust.events || []).map(ev => `<div class="ev"><span class="d ${ev.delta >= 0 ? 'plus' : 'minus'}">${ev.delta >= 0 ? '+' : ''}${esc(ev.delta)}</span><span class="rs">${esc(ev.reason)}</span><span class="dt">${ago(ev.created_at)}</span></div>`).join('') || '<p class="mut">لسه مفيش حركات — أول عملية مؤكدة هتظهر هنا.</p>'}</div>
    </div>
    <div class="crd">
      <h3>دعواتك <small class="mut">(الباقي الشهر ده: ${esc(ME.invites_left != null ? ME.invites_left : '—')})</small></h3>
      <div id="inv-list">${invites.map(v => `<div class="ev"><span class="rs" dir="ltr" style="text-align:right;font-weight:700">${esc(v.code || '••••')}</span><span class="dt">${esc(v.status)}${v.used_by_nickname ? ' — ' + esc(v.used_by_nickname) : ''}</span></div>`).join('') || '<p class="mut">لسه مولّدتش دعوات.</p>'}</div>
      <button class="btn btn-navy btn-block" data-act="invite-gen">ولّد دعوة جديدة</button>
      <div class="hint mut">الدعوة الناجحة (أول عملية للمدعو) بترجع رصيد الدعوة. لو المدعو خالف بتتخصم تزكيتك (−8).</div>
    </div>
    <div class="crd">
      <div class="btn-row">
        <button class="btn btn-ghost" data-act="go" data-h="#/verify">التوثيق</button>
        <button class="btn btn-ghost" data-act="go" data-h="#/notifs">الإشعارات</button>
        <button class="btn btn-ghost" data-act="go" data-h="#/appeal">بلاغاتي وتظلماتي</button>
      </div>
    </div>`;
};

/* ================= الإشعارات والتحكم (خ11) ================= */
const PREFS = [
  ['replies', 'رد على سؤالك', 'لما صاحب الطلب يرد على سؤالك'],
  ['accepts', 'قبول طلبك', 'لما حد موثق يقبل طلبك'],
  ['code', 'كود التسليم', 'تنبيهات الكود والتسليم'],
  ['id_result', 'نتيجة مراجعة البطاقة', 'قبول أو رفض التوثيق'],
  ['area_new', 'طلب جديد في قريتك', 'طلبات جديدة في منطقتك'],
  ['appeals', 'قرار التظلم', 'نتيجة تظلمك من عقوبة'],
  ['joins', 'انضمام أعضاء جدد', 'لما حد ينضم بكود دعوتك أو في منطقتك'],
  ['req_status', 'تسليم وتأكيد وإلغاء الطلبات', 'تحديثات الطلب من الطرف التاني'],
  ['moderation', 'البلاغات والإشراف', 'قرار البلاغ أو مراجعة الطلب أو أي إجراء على حسابك'],
  ['admin_news', 'أخبار الإدارة', 'إعلانات عامة عن الدايرة']
];
const renderNotifs = async () => {
  setHeader('الإشعارات والتحكم', true); showFab(false);
  el('m').innerHTML = skelCards(2);
  let prefs = null, notes = [];
  try { prefs = await api('/notif-prefs'); } catch (e) { /* نكمل */ }
  try {
    const r = await fetch('/api/notifications?limit=50', { headers: { Authorization: 'Bearer ' + T() } });
    if (r.ok) { const j = await r.json(); notes = Array.isArray(j) ? j : ((j && j.items) || []); }
  } catch (e) { /* نظام الإشعارات الحالي اختياري هنا */ }
  const p = prefs || {};
  el('m').innerHTML = `
    <div class="crd">
      <h3>إشعاراتك</h3>
      <div>${notes.length ? notes.map(n => `<div class="ev"><span class="rs">${esc(n.body || n.title || n.text || '')}</span><span class="dt">${ago(n.created_at || n.ts)}</span></div>`).join('') : '<p class="mut">مفيش إشعارات لسه.</p>'}</div>
    </div>
    <div class="crd">
      <h3>التحكم في الإشعارات</h3>
      ${PREFS.map(([k, t, d]) => `<div class="sw-row"><span class="lb">${esc(t)}<small>${esc(d)}</small></span><label class="tgl"><input type="checkbox" data-pref="${k}" ${p[k] ? 'checked' : ''}><span class="tr"></span></label></div>`).join('')}
      <div class="hint mut" style="margin-top:8px">التغيير بيتحفظ فورًا. الإشعارات بتوصل على نظام لاقينو الحالي (ويب بوش + الغلاف).</div>
    </div>`;
  $$('input[data-pref]').forEach(inp => inp.addEventListener('change', async () => {
    const cur = {}; $$('input[data-pref]').forEach(i => cur[i.dataset.pref] = i.checked ? 1 : 0);
    try { await api('/notif-prefs', cur); toast('اتحفظت الإعدادات', 'ok'); }
    catch (e) { inp.checked = !inp.checked; toast(String(e), 'err'); }
  }));
};

/* ================= بلاغاتي والتظلمات (خ13) ================= */
const renderAppeals = async () => {
  setHeader('بلاغاتي وتظلماتي', true); showFab(false);
  el('m').innerHTML = skelCards(2);
  let reports = [], appeals = [], pens = [], failed = [];
  try { reports = await api('/reports/mine'); } catch (e) { failed.push('بلاغاتك'); }
  try { appeals = await api('/appeals/mine'); } catch (e) { failed.push('تظلماتك'); }
  try { pens = await api('/penalties/mine'); } catch (e) { /* v1.1 */ }
  const AP_ST = { open: 'قيد النظر', pending: 'قيد النظر', accepted: 'اتقبل', rejected: 'اترفض' };
  el('m').innerHTML = (failed.length ? `<div class="crd"><p class="mut">تعذّر تحميل ${esc(failed.join(' و'))} من السيرفر — حدّث الصفحة وحاول تاني.</p></div>` : '') + `
    <div class="crd">
      <h3>عقوبات وتظلم</h3>
      ${pens.length ? pens.map(x => `
        <div class="ev"><span class="rs">${esc(x.reason || x.kind || 'عقوبة')}${x.appeal_open_until && x.appealable ? ' — التظلم متاح لحد ' + esc(String(x.appeal_open_until).slice(0, 16).replace('T', ' ')) : ''}${x.appealed ? ' <span class="tag gray">متظلَّم منها</span>' : ''}</span>
        ${x.appealable && !x.appealed ? `<button class="btn btn-bad-o" data-act="appeal-open" data-id="${esc(x.id)}">تظلّم</button>` : ''}</div>`).join('')
      : '<p class="mut">مفيش عقوبات عليك — كله تمام.</p>'}
      <div class="hint mut">التظلم خلال 48 ساعة من العقوبة، والقرار معلن بسبب.</div>
      <div>${appeals.map(a => `<div class="ev"><span class="rs">${esc(a.body)}</span><span class="dt">${esc(AP_ST[a.status] || a.status)} — ${ago(a.created_at)}</span></div>`).join('')}</div>
    </div>
    <div class="crd">
      <h3>بلاغاتي</h3>
      ${reports.length ? reports.map(rp => `<div class="ev"><span class="rs">${esc(rp.reason)}${rp.body ? ' — ' + esc(rp.body) : ''}</span><span class="dt">${esc(rp.status || '')} — ${ago(rp.created_at)}</span></div>`).join('') : '<p class="mut">ما بلّغتش عن حاجة لسه.</p>'}
    </div>`;
};
const openAppealSheet = pid => {
  openSheet(`
    <h3>تظلم من عقوبة</h3>
    <p class="mut">اشرح ليه العقوبة مش مستحقة — القرار بيتاخد بسبب معلن وهيوصلك إشعار.</p>
    <div class="fld"><textarea class="inp" id="ap-body" placeholder="اكتب تظلمك…"></textarea></div>
    <div class="btn-row"><button class="btn btn-ghost" data-act="sheet-close">إلغاء</button><button class="btn btn-pri" data-act="appeal-send" data-id="${esc(pid)}">ابعت التظلم</button></div>`);
};

/* ================= التوجيه والأحداث المفوَّضة ================= */
const route = async () => {
  closeSheet();
  const h = location.hash || '#/home';
  if (!T()) {
    setHeader('دايرة لاقينو', false); showFab(false);
    el('m').innerHTML = `<div class="crd" style="text-align:center"><h2>سجّل دخولك الأول</h2><p class="mut">الدايرة جزء من حساب لاقينو بتاعك — نفس رقم الموبايل، مفيش باسورد جديد.</p><a class="btn btn-pri" href="/index.html">تسجيل الدخول</a></div>`;
    return;
  }
  try { ME = await api('/me'); }
  catch (e) {
    ME = undefined;
    let on = true;
    try { on = (await (await fetch('/api/community/status')).json()).enabled !== false; } catch (e2) { }
    if (!on) { setHeader('دايرة لاقينو', false); showFab(false); el('m').innerHTML = '<div class="crd" style="text-align:center"><h2>الدايرة مقفولة حاليًا</h2><p class="mut">هنبلغك أول ما تتفتح.</p></div>'; return; }
    renderJoin(); return;
  }
  if (ME && ME.id_status === 'none' && h === '#/verify') { renderVerify(); return; }
  if (h.startsWith('#/r/')) return renderDetail(h.slice(4));
  if (h === '#/post') return renderPost();
  if (h === '#/verify') return renderVerify();
  if (h === '#/me') return renderProfile();
  if (h === '#/mine') return renderMine();
  if (h === '#/notifs') return renderNotifs();
  if (h === '#/appeal') return renderAppeals();
  return renderHome();
};
document.addEventListener('click', e => {
  const b = e.target.closest('[data-act]'); if (!b) return;
  const act = b.dataset.act;
  if (act === 'back') { history.length > 1 ? history.back() : (location.hash = '#/home'); }
  else if (act === 'go') location.hash = b.dataset.h;
  else if (act === 'cat') { CUR_CAT = b.dataset.v; $$('.cmn-chips .chip').forEach(c => c.classList.toggle('on', c === b)); loadRequests(true); }
  else if (act === 'more') loadRequests(false);
  else if (act === 'open-req') { e.stopPropagation(); location.hash = '#/r/' + b.dataset.id; }
  else if (act === 'ask-req') { e.stopPropagation(); location.hash = '#/r/' + b.dataset.id; }
  else if (act === 'sheet-close') closeSheet();
  else if (act === 'sheet-ov') closeSheet();
  else if (act === 'invite-gen') {
    (async () => { try { const r = await api('/invites', {}); toast('اتولّدت الدعوة: ' + r.code + ' — انسخه دلوقتي، بيختفي من القايمة بعد ما يتستخدم', 'ok'); renderProfile(); } catch (er) { toast(String(er), 'err'); } })();
  }
  else if (act === 'appeal-open') openAppealSheet(b.dataset.id);
  else if (act === 'appeal-send') {
    (async () => {
      const bodyv = el('ap-body').value.trim();
      if (bodyv.length < 5) return toast('اكتب تظلم واضح', 'err');
      try { await api('/penalties/' + b.dataset.id + '/appeal', { body: bodyv }); closeSheet(); toast('تظلمك اتسجل — هيوصلك القرار', 'ok'); renderAppeals(); }
      catch (er) { toast(String(er), 'err'); }
    })();
  }
  else if (['accept', 'cancel-req', 'ask-send', 'code-show', 'code-regen', 'deliver', 'confirm', 'report', 'report-send'].includes(act)) detailAction(act, b);
});
el('sheet-ov').setAttribute('data-act', 'sheet-ov');
el('fab').addEventListener('click', () => { location.hash = '#/post'; });
window.addEventListener('hashchange', route);


/* ================= إقلاع ================= */
if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', route); else route();
})();

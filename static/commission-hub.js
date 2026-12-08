// لاقينو — شاشة موحّدة لإعدادات عمولة المندوب: الإعدادات الأربعة في مكان واحد، بشرح كامل لكل حالة.
// إضافة فقط، بلا أي تغيير في الحساب أو في المسارات:
//  - مفيش إعداد بيتشال ولا بيتغيّر اسمه؛ الكروت القديمة كلها شغالة زي ما هي.
//  - كل صف بيحفظ على نفس الـendpoint اللي بيحفظ عليه الكارت القديم، وبيبعت باقي الحقول بقيمتها الحالية
//    زي ما هي (المفتاح/حد التأخير/إعداد المطاعم) عشان مفيش إعداد تاني يتغيّر بالغلط.
//  - مفيش أي قراءة أو كتابة مباشرة على قاعدة البيانات من هنا: كل حاجة عبر الـAPI الموجود.
// بيتحقن في تبويب «العمولة والرسوم» بعد كارت «عمولة السلة والمسارات العامة».
(()=>{
let G=null,SD=null,PD=null,BZ=0;
const HUB='feat-commission-hub';
const n2=v=>v===null||v===undefined?'':esc(v);
const EXPLAIN=`<div id="ch-explain">
<h4 style="margin:14px 0 4px">شرح كل إعداد — إيه اللي بيتأثر بيه بالظبط</h4>
<p style="margin:6px 0;background:#f1f4fb;border-radius:8px;padding:8px"><b>القاعدة الأساسية:</b> <b>السلة ليها إعداد واحد</b> — عمولة واحدة على الطلب كله من <b>عمولة السلة (الصف الأول)</b>، أي كان اللي فيها (حتى لو كلها مطاعم، أو ١٠ محلات مختلفة)، نسبة أو رقم ثابت، وصفر = صفر. و<b>كل مسار منفصل بحسبته لوحده</b>: صفحة المحل على الويب، ومنتجات الصيدلية، وتوصيل الروشتة، و«اطلب دليفري»، والمحل/الصيدلية لما يطلبوا مندوب.</p>
<p style="margin:6px 0"><b>١) عمولة السلة والمسارات العامة</b> — بتنطبق على: «اطلب دليفري» من العميل · طلب العميل لمنتجات صيدلية (لما الصيدلية تقبل) · طلب توصيل رد روشتة أو استفسار · <b>السلة</b> (محل واحد أو أكتر، أي محطة: محل/مطعم/صيدلية) · طلب من محل نوعه مش «مطاعم».
<br><b>ثابتة:</b> بتتخصم كاملة لحظة إنشاء الطلب، ورصيد المندوب لازم يغطيها قبل ما يقبل.
<br><b>نسبة %:</b> بتتحسب على <b>أجرة التوصيل</b> لحظة ما المندوب يقترح الأجرة أو يعدّلها — مش على قيمة الأكل.
<br><b>0 أو فاضي:</b> معناها مفيش عمولة — الطلب بيوصل للمندوب من غير أي خصم، وأي رصيد يقدر يقبله.</p>
<p style="margin:6px 0"><b>٢) عمولة صفحة المحل (المطاعم)</b> — بتنطبق على طلب عميل من محل نوعه «مطاعم» عن طريق المسار المباشر من صفحة المحل (<code>/shops/&lt;id&gt;/order</code>).
<br><b>فاضي = 0، وصفر = 0</b>: المطاعم بلا عمولة في الحالتين، ومش بترجع للعمولة العامة.
<br><b>ثابتة:</b> وقت إنشاء الطلب وبتحكم القبول. <b>نسبة %:</b> على الأجرة وقت اقتراحها.
<br><b>مهم:</b> السلة مش بتقرا الإعداد ده — طلبات السلة (ومنها طلبات المطاعم من التطبيق) بتاخد عمولة السلة (الصف الأول).</p>
<p style="margin:6px 0"><b>٣) عمولة المحل لما يطلب مندوب</b> — بتنطبق لما المحل المعتمد يضغط «اطلب دليفري» لمؤسسته. الأجرة صفر بالتصميم (المندوب والجهة بيتفاهموا)، والعمولة <b>ثابتة بالجنيه على المندوب</b>؛ مفيش نسبة هنا. <b>0 = مجانية.</b></p>
<p style="margin:6px 0"><b>٤) عمولة الصيدلية لما تطلب مندوب</b> — نفس فكرة المحل بالظبط لكن للصيدلية: أجرة صفر بالتصميم، وعمولة <b>ثابتة بالجنيه</b> على المندوب. <b>0 = مجانية.</b></p>
<p style="margin:10px 0 0"><small><b>قواعد ثابتة في كل الحالات:</b> العمولة بتتخصم من محفظة المندوب <b>مرة واحدة</b> لكل طلب عند التسليم · المندوب اللي رصيده ما يغطيش العمولة ما بيوصلهوش الطلب أصلاً · تغيير أي إعداد هنا بيأثر على <b>الطلبات الجديدة فقط</b> (كل طلب بياخد لقطة الإعداد وقت إنشائه) · الإدارة تقدر تعكس العمولة لطلب واحد بمرجّع من شاشة الطلبات.
<br><b>نفس الإعدادات دي لسه موجودة في كروتها القديمة</b> (تبويب «العمولة والرسوم» · كارت «الدليفري للمحلات» · كارت «طلب مندوب من الصيدليات»). الشاشة دي بتجمعها في مكان واحد، ومفيش حاجة اتشالت.</small></p>
</div>`;
const card=()=>{
  const g=G.settings||{};
  const gType=g.commission_type==='percent'?'percent':'fixed';
  const gVal=n2(g.commission_value);
  const rType=SD.restaurant_commission_type==='percent'?'percent':'fixed';
  const rVal=SD.restaurant_commission_value==null?'':esc(SD.restaurant_commission_value);
  return `<style>#feat-commission-hub td,#feat-commission-hub th{padding:6px;border-bottom:1px solid #eef2f8;vertical-align:top}#feat-commission-hub th{text-align:start;font-size:.85rem;color:#445}#feat-commission-hub code{background:#f1f4fb;border-radius:5px;padding:0 4px}#feat-commission-hub input,#feat-commission-hub select{max-width:100%;box-sizing:border-box}#feat-commission-hub .card,#feat-commission-hub{max-width:100%;box-sizing:border-box;overflow-wrap:anywhere}@media(max-width:480px){#feat-commission-hub table,#feat-commission-hub tbody,#feat-commission-hub tr,#feat-commission-hub td{display:block;width:100%;box-sizing:border-box}#feat-commission-hub thead{display:none}#feat-commission-hub tr{border-bottom:2px solid #e3e9f4;padding:6px 0}#feat-commission-hub td{border-bottom:0}#feat-commission-hub input[type=number],#feat-commission-hub select{width:100%!important}}</style><div class="card" id="${HUB}"><h3>عمولة المندوب — كل الإعدادات في مكان واحد</h3>
<p><small>الجدول ده بيجمع الإعدادات الأربعة اللي بتحدد عمولة المندوب، وكل صف بيحفظ لوحده على نفس المسار القديم. مفيش أي حساب أو مسار اتغيّر.</small></p>
<table style="width:100%;border-collapse:collapse">
<thead><tr><th>نوع الطلب</th><th>الإعداد</th><th>القيمة</th><th></th></tr></thead>
<tbody>
<tr><td><b>عمولة السلة والمسارات العامة</b><br><small>السلة (أي كان اللي فيها) · اطلب دليفري · منتجات الصيدلية · توصيل الروشتة · محلات مش مطاعم</small></td>
<td><select id="ch-gt"><option value="fixed"${gType==='fixed'?' selected':''}>مبلغ ثابت (ج)</option><option value="percent"${gType==='percent'?' selected':''}>نسبة % من الأجرة</option></select></td>
<td><input id="ch-gv" type="number" min="0" step="0.5" value="${gVal}" placeholder="0 = بلا عمولة" style="width:120px"></td>
<td><button onclick="chSaveGeneral()">حفظ</button></td></tr>
<tr><td><b>عمولة صفحة المحل (المطاعم)</b><br><small>طلب من مطعم من صفحة المحل على الويب — مش السلة</small></td>
<td><select id="ch-rt"><option value="fixed"${rType==='fixed'?' selected':''}>مبلغ ثابت (ج)</option><option value="percent"${rType==='percent'?' selected':''}>نسبة % من الأجرة</option></select></td>
<td><input id="ch-rv" type="number" min="0" step="0.5" value="${rVal}" placeholder="فارغ = 0" style="width:120px"></td>
<td><button onclick="chSaveRestaurant()">حفظ</button></td></tr>
<tr><td><b>عمولة المحل لما يطلب مندوب</b><br><small>زر «اطلب دليفري» من المحل — ثابتة بالجنيه بس</small></td>
<td><small>ثابتة بالجنيه — مفيش نسبة</small></td>
<td><input id="ch-sc" type="number" min="0" step="0.5" value="${n2(SD.commission)}" style="width:120px"> <small>ج</small><br><small>0 = مجانية</small></td>
<td><button onclick="chSaveShopPickup()">حفظ</button></td></tr>
<tr><td><b>عمولة الصيدلية لما تطلب مندوب</b><br><small>زر «اطلب دليفري» من الصيدلية — ثابتة بالجنيه بس</small></td>
<td><small>ثابتة بالجنيه — مفيش نسبة</small></td>
<td><input id="ch-pc" type="number" min="0" step="0.5" value="${n2(PD.commission)}" style="width:120px"> <small>ج</small><br><small>0 = مجانية</small></td>
<td><button onclick="chSaveProviderPickup()">حفظ</button></td></tr>
</tbody></table>
${EXPLAIN}
<div id="ch-msg" role="status"></div></div>`;
};
function put(){const a=document.getElementById('ct');const c=a&&a.closest('.card');
 if(!c||document.getElementById(HUB))return;
 if(G&&SD&&PD){c.insertAdjacentHTML('afterend',card());return}
 if(BZ)return;BZ=1;
 Promise.all([api('/admin/settings'),api('/admin/shop-delivery'),api('/admin/provider-delivery')])
  .then(([g,s,p])=>{G=g;SD=s;PD=p}).catch(()=>{}).finally(()=>{BZ=0;if(G&&SD&&PD)put()});
}
function refresh(t){try{if(typeof window.shell==='function'){window.shell();okm(t);return}}catch(e){}redraw();okm(t)}
function redraw(){const o=document.getElementById(HUB);if(o&&G&&SD&&PD)o.outerHTML=card()}
function msg(t){const m=document.getElementById('ch-msg');if(m)m.textContent=t}
window.chSaveGeneral=async()=>{try{await api('/admin/settings',{commission_type:document.getElementById('ch-gt').value,commission_value:document.getElementById('ch-gv').value});G=await api('/admin/settings');refresh('تم حفظ عمولة السلة')}catch(e){msg(String(e));fail(e)}};
window.chSaveRestaurant=async()=>{try{SD=await api('/admin/shop-delivery',{enabled:SD.enabled,commission:SD.commission,late_minutes:SD.late_minutes,restaurant_commission_type:document.getElementById('ch-rt').value,restaurant_commission_value:document.getElementById('ch-rv').value});refresh('تم حفظ عمولة طلبات المطاعم')}catch(e){msg(String(e));fail(e)}};
window.chSaveShopPickup=async()=>{try{SD=await api('/admin/shop-delivery',{enabled:SD.enabled,commission:Number(document.getElementById('ch-sc').value||0),late_minutes:SD.late_minutes});refresh('تم حفظ عمولة «المحل يطلب مندوب»')}catch(e){msg(String(e));fail(e)}};
window.chSaveProviderPickup=async()=>{try{PD=await api('/admin/provider-delivery',{enabled:PD.enabled,commission:Number(document.getElementById('ch-pc').value||0),late_minutes:PD.late_minutes});refresh('تم حفظ عمولة «الصيدلية تطلب مندوب»')}catch(e){msg(String(e));fail(e)}};
const app=document.getElementById('app');if(app){new MutationObserver(put).observe(app,{childList:true,subtree:true});put()}
})();

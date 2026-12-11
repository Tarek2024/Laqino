var __API_MS=30000,__apiSig=function(ms){try{if(typeof AbortSignal!=='undefined'&&AbortSignal.timeout)return AbortSignal.timeout(ms);if(typeof AbortController!=='undefined'){var c=new AbortController();setTimeout(function(){c.abort()},ms);return c.signal}}catch(e){}return undefined};
/* لاقينو — إدارة الدايرة (الحزمة C، خطة خ15، عقد الواجهات v1.1). ملف جديد بالكامل؛ لا يعدّل أي ملف قائم.
   يعتمد على globals من admin.js: api, esc, fail, okm, dt (مع بدائل محلية عند غيابها).
   الدمج (على المدمج فقط):
     1) <link rel="stylesheet" href="/community-admin.css"> داخل <head> في admin.html
     2) <script src="/js/community-admin.js"></script> بعد admin.js
     3) خطاف التنقل بإحدى طريقتين:
        أ) زر ينادي LaqinoCommunityAdmin.open('metrics') وتُعرض الشاشة في #v
        ب) LaqinoCommunityAdmin.install() تسجّل التبويبات في TABS/NAV_GROUPS/V إن وُجدت.
   لا يوجد inline onclick (تعليمات v1.1): كل الأحداث بتفويض مستمع واحد.
   كود التسليم لا يُعرض هنا أبدًا (لا يصل من الخادم أصلًا). الهوية تُكشف فقط للمدير وبسبب إلزامي. */
(()=>{
'use strict';
const P='/admin/community';
const _esc=(typeof esc=='function')?esc:x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const _api=(typeof api=='function')?api:async(p,b)=>{const r=await fetch('/api'+p,{method:b===undefined?'GET':'POST',headers:{'Content-Type':'application/json'},body:b===undefined?undefined:JSON.stringify(b),signal:__apiSig(__API_MS)});const j=await r.json();if(!r.ok){const e=new Error(typeof j.error==='string'?j.error:('خطأ '+r.status));e.code=j.code;e.status=r.status;throw e}return j};
const _dt=t=>{if(t==null||t==='')return '—';if(typeof t=='string'&&/^\d{4}-\d{2}-\d{2}/.test(t)){const d=new Date(t.replace(' ','T').slice(0,19)+'Z');return isNaN(d)?t.slice(0,16):d.toLocaleString('ar-EG',{timeZone:'Africa/Cairo',dateStyle:'short',timeStyle:'short'})}return (typeof dt=='function')?dt(t):new Date((+t>1e12?+t:+t*1000)).toLocaleString('ar-EG')};
const _fail=m=>{const x=document.getElementById('err');if(x){x.className='';x.textContent=String((m&&m.message)||m)}};
const _okm=m=>{const x=document.getElementById('err');if(x){x.className='good';x.textContent=String(m)}};
const _can=m=>{const x=document.getElementById('err');if(x){x.className='warn';x.textContent=String(m)}};
const _loadOr=async(p,msg)=>{try{return await p}catch(e){_fail(msg+' — '+String((e&&e.message)||e||''));return null}};
const host=()=>document.getElementById('v');
const render=h=>{const x=host();if(x)x.innerHTML=h};
const loading=()=>render('<div class="card"><small>جارٍ التحميل…</small></div>');
const empty=t=>'<div class="card"><small>'+_esc(t)+'</small></div>';
const noAccess=()=>empty('هذه الشاشة غير متاحة لدورك.');
/* أخطاء التحميل: «غير موجود» من الخادم = الدايرة مطفية (مش مشكلة صلاحيات)؛ 403 فقط = غير متاح لدورك؛ غير كده نعرض الخطأ الحقيقي مع إعادة المحاولة */
const disabledView=()=>'<div class="card"><b>الدايرة غير مفعّلة حاليًا</b><p><small>مفتاح <code>community_enabled</code> مطفي، فشاشات الدايرة مقفولة من الخادم ولا تُعرض بيانات. فعّل الدايرة من هنا أو من «الإعدادات» لما تكون جاهز.</small></p>'+(S.role=='admin'||S.role=='manager'?'<button type="button" data-ca="cm:enable">تفعيل الدايرة الآن</button>':'<small>التفعيل للمدير فقط.</small>')+'</div>';
const errView=e=>{const m=String(e&&e.message||e||'');if((e&&e.code==='not_found')||m==='غير موجود'||/^Not found$/i.test(m))return disabledView();if(/مالكش صلاحية|403/.test(m))return noAccess();return '<div class="card"><b>تعذّر تحميل الشاشة</b><p class="bad-t">'+_esc(m||'خطأ غير معروف')+'</p><button type="button" class="s" data-ca="cm:retry">إعادة المحاولة</button></div>'};
const card=(t,b)=>'<div class="card"><b>'+t+'</b>'+(b?'<div style="margin-top:6px">'+b+'</div>':'')+'</div>';
const qs=(s,el)=>(el||document).querySelector(s);
const qsa=(s,el)=>[...(el||document).querySelectorAll(s)];
const val=(n,root)=>{const x=qs('[name="'+n+'"]',root);return x?x.value.trim():''};
const chk=(n,root)=>{const x=qs('[name="'+n+'"]',root);return x?!!x.checked:false};
const num=n=>{const v=Number(n);return Number.isFinite(v)?v:0};
/* أدوار فريق الدايرة (community_team_roles) + admin العام = كل الصلاحيات */
const RN={admin:'مدير عام',manager:'مدير الدايرة',id_reviewer:'مراجع هوية',moderator:'مشرف مجتمع',area_lead:'مسؤول مناطق',finance:'مالي',observer:'مراقب'};
/* مصفوفة الوصول للشاشات (الواجهة ترشّح فقط؛ الفرز النهائي على الخادم): r=قراءة، w=كتابة */
const ACCESS={
 metrics:{r:['admin','manager','id_reviewer','moderator','area_lead','finance','observer']},
 invites:{r:['admin','manager','area_lead','moderator','observer'],w:['admin','manager','area_lead']},
 idqueue:{r:['admin','manager','id_reviewer'],w:['admin','manager','id_reviewer']},
 members:{r:['admin','manager','moderator'],w:['admin','manager','moderator']},
 areas:{r:['admin','manager','area_lead'],w:['admin','manager','area_lead']},
 pickup:{r:['admin','manager','area_lead'],w:['admin','manager','area_lead']},
 requests:{r:['admin','manager','moderator'],w:['admin','manager','moderator']},
 reports:{r:['admin','manager','moderator'],w:['admin','manager','moderator']},
 titles:{r:['admin','manager'],w:['admin','manager']},
 trust:{r:['admin','manager'],w:['admin','manager']},
 fees:{r:['admin','manager','finance'],w:['admin','manager','finance']},
 fund:{r:['admin','manager','finance'],w:['admin','manager','finance']},
 templates:{r:['admin','manager','moderator','area_lead','id_reviewer','finance','observer'],w:['admin','manager']},
 settings:{r:['admin','manager'],w:['admin','manager']},
 audit:{r:['admin','manager','moderator','finance']},
 team:{r:['admin','manager'],w:['admin','manager']}
};
const CTABS={metrics:'لوحة المقاييس',invites:'الدعوات والبذور',idqueue:'طابور البطاقات',members:'دليل الأعضاء',areas:'إدارة المناطق',pickup:'محلات التسليم',requests:'مراقب الطلبات',reports:'البلاغات والعقوبات',titles:'الألقاب والكبراء',trust:'رصيد الثقة وأوزانه',fees:'الرسوم والدفتر التقديري',fund:'دفتر الصندوق',templates:'قوالب الطلبات',settings:'الإعدادات',audit:'سجل التدقيق',team:'فريق الإدارة'};
const LBL_SET={community_enabled:'تفعيل الدايرة (0 = كل المسارات 404)',community_pilot_regions:'مناطق التجربة',community_daily_post_limit:'حد النشر اليومي',community_id_grace_days:'مهلة البطاقة قبل المراجعة (أيام)',community_fee_type:'نوع الرسوم',community_fee_value:'قيمة الرسوم',community_limit_stage1:'حد قيمة جار جديد (ج)',community_limit_stage2:'حد قيمة جدع (ج)',community_appeal_hours:'مهلة التظلم (ساعة)',community_code_attempts:'محاولات كود التسليم',community_confirm_hours:'قفل التأكيد التلقائي (ساعة)',community_accept_hours:'مدة القبول (ساعة، من 2 إلى 720)',community_code_regen_max:'حد إعادة توليد الكود (من 0 إلى 10)'};
const RNG_SET={community_accept_hours:[2,720],community_code_regen_max:[0,10]};
const RSN={fraud:'نصب أو احتيال',harassment:'كلام جارح أو تحرش',fake_request:'طلب وهمي',off_app_deal:'تلفون أو اتفاق بره التطبيق',unsafe:'خطر على السلامة',medical:'محتوى طبي ممنوع',other:'أخرى'};
const CGROUPS=[['نظرة عامة',['metrics']],['الدخول والتوثيق',['invites','idqueue']],['الأعضاء',['members']],['المناطق',['areas','pickup']],['النشاط',['requests','reports','templates']],['الثقة والألقاب',['titles','trust']],['المال',['fees','fund']],['النظام',['settings','audit','team']]];
/* حالة الوحدة */
const S={tab:null,role:null,pg:{},flt:{}};
const canR=t=>!!S.role&&(S.role=='admin'||(ACCESS[t]&&ACCESS[t].r.includes(S.role)));
const canW=t=>S.role&&ACCESS[t]&&ACCESS[t].w&&ACCESS[t].w.includes(S.role);
const guard=t=>{if(S.role=='admin')return true;if(!canR(t)){render(empty(S.role?'هذه الشاشة غير متاحة لدورك.':'تعذّر التحقق من دورك.'));return false}return true};
async function detectRole(){
 if(S.role)return S.role;
 try{const m=await _api(P+'/me');S.role=m.is_admin?'admin':(m.role||null);S.owner=!!m.is_owner}
 catch(e){try{const m=await _api(P+'/metrics');S.role=m.role||(m.is_admin?'admin':null)}catch(_){S.role=null}}
 return S.role;
}
/* عناصر مشتركة */
const chip=(txt,cls)=>'<span class="chip '+(cls||'info')+'">'+_esc(txt)+'</span>';
const stChip=s=>({open:'on',active:'on',approved:'on',confirmed:'on',resolved:'on',review:'warn',pending:'warn',collecting:'warn',suspended:'warn',frozen:'warn',rejected:'off',banned:'off',locked:'off',cancelled:'off',hidden:'off'})[s]||'info';
const REQ_ST={open:'مفتوح',accepted:'مقبول',delivered:'تم التسليم',confirmed:'مؤكد',cancelled:'ملغي',review:'قيد المراجعة',rejected:'مرفوض',frozen:'مجمّد'};
const MEM_ST={active:'نشط',suspended:'موقوف',banned:'محظور'};
const ID_ST={none:'غير موثق',pending:'قيد المراجعة',approved:'موثق ✔',rejected:'مرفوض'};
const TITLES={'جار':'جار','جدع':'جدع','ابن بلد':'ابن بلد','سَنَد':'سَنَد','كبير الحتة':'كبير الحتة'};
const AREA_ST={collecting:'تجميع',active:'مفعّلة',frozen:'مجمّدة',locked:'مقفولة'};
const tbl=(heads,rows)=>'<div class="ca-wrap"><table class="ca-tbl"><thead><tr>'+heads.map(h=>'<th>'+h+'</th>').join('')+'</tr></thead><tbody>'+(rows.length?rows.join(''):'<tr><td colspan="'+heads.length+'"><small>لا توجد بيانات.</small></td></tr>')+'</tbody></table></div>';
const btn=(act,label,cls,attrs)=>'<button type="button" data-ca="'+act+'" class="'+(cls||'')+'" '+(attrs||'')+'>'+label+'</button>';
const CUR={};
const pager=t=>{if(t=='audit'){const p=S.pg[t]||{page:1};return '<div class="ca-pg">'+btn('pg:'+t+':prev','‹ السابق','s',p.page<=1?'disabled':'')+'<small>صفحة '+p.page+'</small>'+btn('pg:'+t+':next','التالي ›','s',p.last?'disabled':'')+'</div>'}
 const c=CUR[t]||{hist:[]};return '<div class="ca-pg">'+btn('pg:'+t+':prev','‹ السابق','s',c.hist.length?'':'disabled')+'<small>صفحة '+(c.hist.length+1)+'</small>'+btn('pg:'+t+':next','التالي ›','s',c.last?'disabled':'')+'</div>'};
const setPg=(t,page,last)=>{S.pg[t]={page,last}};
/* ===== الشاشات ===== */
/* 1) لوحة المقاييس + قواعد الإيقاف (خ15، خ17) */
async function rMetrics(){loading();if(!guard('metrics'))return;
 let m;try{m=await _api(P+'/metrics')}catch(e){return render(errView(e))}
 const c=m.counters||m;
 const tile=(k,l)=>'<div class="k"><b>'+_esc(k??0)+'</b>'+_esc(l)+'</div>';
 let h=card('مقاييس الدايرة','<div class="g">'
  +tile(typeof c.members=='object'?Object.values(c.members||{}).reduce((x,y)=>x+y,0):c.members,'أعضاء')+tile(c.areas_active??(c.areas&&c.areas.active)??0,'مناطق مفعّلة')+tile((c.requests&&c.requests.open)??c.requests_open??0,'طلبات مفتوحة')
  +tile(c.ops_week??c.confirmed_last_7d,'عمليات مؤكدة هذا الأسبوع')+tile(c.id_pending,'بطاقات بالطابور')+tile(c.reports_open,'بلاغات مفتوحة')
  +tile(c.appeals_open,'تظلمات مفتوحة')+tile(c.confirm_72h_pct!=null?c.confirm_72h_pct+'%':'—','تأكيد خلال 72س')+tile(c.disputes_per_100??'—','خلافات/100 عملية')+'</div>');
 const SRL={weekly_confirmed_below_5:'أقل من 5 عمليات مؤكدة في الأسبوع',unresolved_trust_issue:'بلاغ جسيم مفتوح',freeze_recommended:'يُنصح بتجميد التوسع'};
 const sr=m.stop_rules||{};const srl=Array.isArray(sr)?sr:Object.keys(sr).map(k=>({label:SRL[k]||k,breached:!!sr[k]}));
 const rules=srl.map(r=>'<span class="ca-stop '+(r.breached?'bad':'ok')+'">'+(r.breached?'✗':'✓')+' '+_esc(r.label)+' <b>'+_esc(r.value??'')+'</b></span>').join('');
 h+=card('قواعد الإيقاف (خ17)',rules||'<small>لا توجد قواعد معرّفة.</small>');
 render(h)}
/* 2) الدعوات والبذور (خ7) */
async function rInvites(){loading();if(!guard('invites'))return;
 let _a=await _loadOr(_api(P+'/areas'),'تعذّر تحميل مناطق الدايرة'),areas=(_a&&(_a.items||_a))||[]
 let h=card('توليد كودات دعوة (بذور)','<small>الكودات تظهر <b>مرة واحدة فقط</b> عند التوليد — انسخها فورًا. الحد الشهري: جار 2 / جدع 5 / ابن بلد 10.</small>');
 if(canW('invites')){
  h+='<div class="card"><form data-cf="invites.gen"><div class="ca-filters"><label>المنطقة<select name="area_id" required>'+areas.map(a=>'<option value="'+_esc(a.id)+'">'+_esc(a.name)+'</option>').join('')+'</select></label><label>العدد<input name="count" type="number" min="1" max="50" value="10" required></label><button class="s">توليد</button></div></form><div id="ca-codes"></div></div>';
 }else h+='<div class="ca-note">دورك قراءة فقط هنا؛ التوليد لمسؤول المناطق والمدير.</div>';
 render(h)}
/* 3) طابور البطاقات (خ8): صور بعلامة مائية، بلا تحميل، كشف/قرار مسجل */
async function rIdq(){loading();if(!guard('idqueue'))return;
 let l,ar;try{l=await _api(P+'/id-queue')}catch(e){return render(errView(e))}
 try{ar=await _api(P+'/areas')}catch(e){ar=[]}
 const amap={};(Array.isArray(ar)?ar:((ar&&ar.items)||[])).forEach(a=>amap[a.id]=a.name);
 const items=l.items||l||[];
 let h=card('طابور مراجعة البطاقات','<small>الصور تُعرض فوقها علامة مائية رادعة (دورك ووقت العرض) وبدون تحميل، وكل عرض مسجل في التدقيق (community.id_view). الهدف: قرار خلال 24 ساعة.</small>');
 if(!items.length){render(h+empty('لا توجد بطاقات بانتظار المراجعة.'));return}
 h+=items.map(m=>'<div class="card"><div class="row"><b>'+_esc(m.nickname)+'</b> '+chip(m.area_name||amap[m.area_id]||'—','info')+chip(ID_ST[m.id_status]||m.id_status,stChip(m.id_status))+'<small>'+_dt(m.submitted_at)+'</small></div>'
  +'<div class="row" style="margin-top:6px">'+['front','back','selfie'].map(k=>'<button type="button" class="s" data-ca="idq:view" data-mid="'+_esc(m.member_id??m.id)+'" data-kind="'+k+'" data-docid="'+_esc((m.doc_ids&&m.doc_ids[k])||'')+'">'+(k=='front'?'وجه':k=='back'?'ظهر':'سيلفي')+'</button>').join('')+'</div>'
  +'<div class="ca-docs" id="ca-docs-'+_esc(m.member_id??m.id)+'"></div>'
  +(canW('idqueue')?'<form data-cf="idq:decide" data-mid="'+_esc(m.member_id??m.id)+'"><div class="ca-filters"><label>سبب (للرفض/إعادة الطلب)<input name="reason"></label><button class="s" name="decision" value="approve">قبول</button><button class="r" name="decision" value="reject">رفض</button><button name="decision" value="retry">طلب إعادة</button></div></form>':'')+'</div>').join('');
 render(h)}
const URLS=[];
function revokeUrls(){while(URLS.length)URL.revokeObjectURL(URLS.pop())}
async function viewIdDoc(mid,kind,btnEl){const box=qs('#ca-docs-'+mid);if(!box)return;btnEl.disabled=true;
 try{const dq=btnEl.dataset.docid?'?doc_id='+encodeURIComponent(btnEl.dataset.docid):'';
  await _api(P+'/id-docs/'+encodeURIComponent(mid)+'/'+kind+dq);
  const r=await fetch('/api'+P+'/id-docs/'+encodeURIComponent(mid)+'/'+kind+'/image'+dq,{headers:{Authorization:'Bearer '+(sessionStorage.getItem('at')||'')}});
  if(!r.ok)throw 'تعذّر عرض الصورة';
  const u=URL.createObjectURL(await r.blob());URLS.push(u);
  const wm='<span class="ca-wmk">'+_esc((S.role||'')+' — '+new Date().toLocaleString('ar-EG'))+'</span>';
  box.insertAdjacentHTML('beforeend','<span class="ca-wm">'+wm+wm+wm+'<img alt="مستند هوية — عرض مراجعة فقط" src="'+u+'"></span>');
 }catch(e){_fail(e)}finally{btnEl.disabled=false}}
async function viewReportImg(el){el.disabled=true;
 try{const r=await fetch('/api'+P+'/report-images/'+encodeURIComponent(el.dataset.id),{headers:{Authorization:'Bearer '+(sessionStorage.getItem('at')||'')}});
  if(!r.ok)throw 'تعذّر عرض الصورة';
  const u=URL.createObjectURL(await r.blob());URLS.push(u);
  const wm='<span class="ca-wmk">'+_esc((S.role||'')+' — '+new Date().toLocaleString('ar-EG'))+'</span>';
  el.insertAdjacentHTML('afterend','<span class="ca-wm">'+wm+wm+wm+'<img alt="صورة بلاغ — عرض مراجعة فقط" src="'+u+'"></span>');
 }catch(e){_fail(e)}finally{el.disabled=false}}
/* 4) دليل الأعضاء (خ15): جهة الكنية، والهوية مقفولة بكشف مسجل بسبب */
async function rMembers(){loading();if(!guard('members'))return;
 const f=S.flt.members||{};
 const q=['limit=50'];if(f.area)q.push('area='+encodeURIComponent(f.area));if(f.stage)q.push('stage='+encodeURIComponent(f.stage));
 const c=CUR.members||(CUR.members={hist:[]});if(c.hist.length)q.push('before_id='+c.hist[c.hist.length-1]);
 let l;try{l=await _api(P+'/members?'+q.join('&'))}catch(e){return render(errView(e))}
 const items=l.items||l||[];c.next=items.length?items[items.length-1].id:null;c.last=items.length<50;
 let h=card('دليل الأعضاء','<div class="ca-filters"><label>المنطقة<input data-flt="members:area" value="'+_esc(f.area||'')+'" placeholder="اسم المنطقة"></label><label>المرحلة<select data-flt="members:stage"><option value="">الكل</option><option value="basic"'+(f.stage=='basic'?' selected':'')+'>أساسي</option><option value="id"'+(f.stage=='id'?' selected':'')+'>بطاقة</option></select></label>'+btn('flt:members','تصفية','s')+'</div>');
 h+=tbl(['رقم','الكنية','اللقب','الثقة','المرحلة','الحالة','المنطقة','إجراء'],items.map(m=>'<tr><td>'+_esc(m.id)+'</td><td><b>'+_esc(m.nickname)+'</b></td><td>'+_esc(m.title||'—')+'</td><td>'+_esc(m.trust??0)+'</td><td>'+chip(ID_ST[m.id_status]||m.id_status,stChip(m.id_status))+'</td><td>'+chip(MEM_ST[m.status]||m.status,stChip(m.status))+'</td><td>'+_esc(m.area_name||'—')+'</td><td>'
  +(canW('members')?((S.role=='admin'||S.role=='manager')?btn('mem:reveal','كشف هوية','s','data-id="'+_esc(m.id)+'"')+' ':'')+btn('mem:status','إيقاف/رفع','','data-id="'+_esc(m.id)+'"'):'<small class="ca-muted">قراءة</small>')+'</td></tr>'));
 h+=pager('members');
 h+='<div class="ca-note">الاسم والتليفون مقفولان: الكشف للمدير فقط وبسبب إلزامي، وكل كشف مسجل في التدقيق (community.identity.reveal).</div><div id="ca-reveal"></div>';
 render(h)}
async function revealMember(id){const f=qs('#ca-reveal');if(!f)return;
 f.innerHTML='<div class="ca-reveal"><b>كشف هوية العضو #'+_esc(id)+'</b><form data-cf="mem:reveal" data-id="'+_esc(id)+'"><label>سبب الكشف (إلزامي، يُسجل في التدقيق)</label><input name="reason" required minlength="4" style="width:100%"><button class="r" style="margin-top:6px">تأكيد الكشف</button></form></div>'}
function memberStatus(id){const f=qs('#ca-reveal');if(!f)return;
 f.innerHTML='<div class="ca-note blue"><b>إجراء على العضو #'+_esc(id)+'</b><form data-cf="mem:status" data-id="'+_esc(id)+'"><div class="ca-filters"><label>الإجراء<select name="action"><option value="suspend">إيقاف مؤقت</option><option value="lift">رفع الإيقاف</option><option value="ban">حظر (للمدير فقط)</option></select></label><label>المدة بالأيام (للإيقاف، حد 7 للمشرف)<input name="days" type="number" min="1" max="7" value="3"></label><label>السبب (إلزامي)<input name="reason" required></label><button class="s">تنفيذ</button></div></form></div>'}
/* 5) إدارة المناطق (خ7): حالات + كبير حتة */
async function rAreas(){loading();if(!guard('areas'))return;
 let l;try{l=await _api(P+'/areas')}catch(e){return render(errView(e))}
 const items=l.items||l||[];
 let h=card('إدارة المناطق','<small>الحالات: تجميع ← مفعّلة ← مجمّدة/مقفولة. تغيير الحالة للمدير (community.area.status).</small>');
 if(canW('areas'))h+='<div class="card"><form data-cf="area:add"><div class="ca-filters"><label>اسم المنطقة<input name="name" required></label><label>حزمة الإعداد<select name="pack"><option value="village">قرية</option><option value="town">بلدة</option><option value="city">مدينة</option></select></label><button class="s">إضافة</button></div></form></div>';
 h+='<div id="ca-areact"></div>';
 h+=tbl(['#','المنطقة','الحالة','الأعضاء','عمليات الأسبوع','إجراءات'],items.map(a=>'<tr><td><code>'+_esc(a.id)+'</code></td><td><b>'+_esc(a.name)+'</b></td><td>'+chip(AREA_ST[a.status]||a.status,stChip(a.status))+'</td><td>'+_esc(a.members_count??a.members??'—')+'</td><td>'+_esc(a.ops_week??'—')+'</td><td>'
  +(canW('areas')?btn('area:status','تغيير الحالة','s','data-id="'+_esc(a.id)+'"')+' '+btn('area:lead','تعيين كبير','','data-id="'+_esc(a.id)+'"'):'<small class="ca-muted">قراءة</small>')+'</td></tr>'));
 render(h)}
function areaStatus(id){const f=qs('#ca-areact');if(!f)return;
 f.innerHTML='<div class="card" style="border:2px solid var(--navy)"><b>تغيير حالة المنطقة #'+_esc(id)+'</b><form data-cf="area:status" data-id="'+_esc(id)+'"><div class="ca-filters"><label>الحالة<select name="status"><option value="collecting">تجميع</option><option value="active">تفعيل</option><option value="frozen">تجميد</option><option value="locked">قفل</option></select></label><button class="s">حفظ</button></div></form></div>'}
function areaLead(id){const f=qs('#ca-areact');if(!f)return;
 f.innerHTML='<div class="card" style="border:2px solid var(--navy)"><b>تعيين كبير حتة للمنطقة #'+_esc(id)+'</b><form data-cf="area:lead" data-id="'+_esc(id)+'"><div class="ca-filters"><label>رقم العضو (member_id)<input name="member_id" type="number" required></label><button class="s">تعيين</button></div><small>يُسجل في التدقيق (community.areas.lead) — الترشيح من الميدان والتعيين للمدير.</small></form></div>'}
/* 6) محلات التسليم (خ14) */
async function rPickup(){loading();if(!guard('pickup'))return;
 let l;try{l=await _api(P+'/pickup-points')}catch(e){return render(errView(e))}
 const items=l.items||l||[];
 let _a=await _loadOr(_api(P+'/areas'),'تعذّر تحميل مناطق الدايرة'),areas=(_a&&(_a.items||_a))||[]
 let h=card('محلات التسليم','<small>محلات معتمدة كنقاط استلام داخل كل منطقة (تُقرأ من جدول shops الحالي قراءة فقط).</small>');
 if(canW('pickup'))h+='<div class="card"><form data-cf="pickup:add"><div class="ca-filters"><label>المنطقة<select name="area_id">'+areas.map(a=>'<option value="'+_esc(a.id)+'">'+_esc(a.name)+'</option>').join('')+'</select></label><label>رقم المحل (shop_id)<input name="shop_id" type="number" required></label><button class="s">ربط</button></div></form></div>';
 h+=tbl(['المحل','المنطقة','الحالة','إجراء'],items.map(x=>'<tr><td><b>'+_esc(x.shop_name||('#'+x.shop_id))+'</b></td><td>'+_esc(x.area_name||'—')+'</td><td>'+chip(x.active?'مفعّل':'موقوف',x.active?'on':'off')+'</td><td>'+(canW('pickup')?btn('pickup:toggle',x.active?'إيقاف':'تفعيل',x.active?'r':'s','data-id="'+_esc(x.id)+'" data-active="'+(x.active?1:0)+'"'):'<small class="ca-muted">قراءة</small>')+'</td></tr>'));
 render(h)}
/* 7) مراقب الطلبات (خ10، خ11) — كود التسليم لا يظهر للإدارة أبدًا */
async function rRequests(){loading();if(!guard('requests'))return;
 const f=S.flt.requests||{status:'review'};
 const c=CUR.requests||(CUR.requests={hist:[]});
 let l;try{l=await _api(P+'/requests?status='+encodeURIComponent(f.status||'')+'&limit=50'+(c.hist.length?'&before_id='+c.hist[c.hist.length-1]:''))}catch(e){return render(errView(e))}
 const items=l.items||l||[];c.next=items.length?items[items.length-1].id:null;c.last=items.length<50;
 let h=card('مراقب الطلبات','<div class="ca-filters"><label>الحالة<select data-flt="requests:status">'+['review','open','accepted','delivered','confirmed','frozen','rejected','cancelled',''].map(s=>'<option value="'+s+'"'+(f.status==s?' selected':'')+'>'+(REQ_ST[s]||'الكل')+'</option>').join('')+'</select></label>'+btn('flt:requests','تصفية','s')+'</div>');
 h+='<div class="ca-note blue">كود التسليم (4 أرقام) لا يظهر للإدارة نهائيًا ولا يُسجل — المراقبة على الحالات والمحاولات فقط.</div>';
 h+=tbl(['الطلب','الفئة','صاحبه','الحالة','محاولات الكود','التاريخ','إجراء'],items.map(r=>'<tr><td><b>'+_esc(r.title)+'</b></td><td>'+_esc(r.category||'—')+'</td><td>'+_esc(r.nickname)+'</td><td>'+chip(REQ_ST[r.status]||r.status,stChip(r.status))+'</td><td>'+_esc(r.code_attempts??'—')+'</td><td><small>'+_dt(r.created_at)+'</small></td><td>'
  +(canW('requests')?btn('req:mod','مراجعة','s','data-id="'+_esc(r.id)+'"'):'<small class="ca-muted">قراءة</small>')+'</td></tr>'));
 h+='<div id="ca-reqact"></div>'+pager('requests');render(h)}
function reqModerate(id){const f=qs('#ca-reqact');if(!f)return;
 f.innerHTML='<div class="card" style="border:2px solid var(--navy)"><b>مراجعة الطلب #'+_esc(id)+'</b><form data-cf="req:mod" data-id="'+_esc(id)+'"><div class="ca-filters"><label>الإجراء<select name="action"><option value="approve">إظهار</option><option value="reject">رفض</option><option value="hide">إخفاء</option></select></label><label>السبب (إلزامي للرفض/الإخفاء)<input name="reason"></label><button class="s">تنفيذ</button></div></form></div>'}
/* 8) البلاغات والعقوبات والتظلمات (خ13) */
async function rReports(){loading();if(!guard('reports'))return;
 const f=S.flt.reports||{status:'open'};
 const c=CUR.reports||(CUR.reports={hist:[]});
 let l;try{l=await _api(P+'/reports?status='+encodeURIComponent(f.status)+'&limit=50'+(c.hist.length?'&before_id='+c.hist[c.hist.length-1]:''))}catch(e){return render(errView(e))}
 const items=l.items||l||[];c.next=items.length?items[items.length-1].id:null;c.last=items.length<50;
 let h=card('البلاغات','<div class="ca-filters"><label>الحالة<select data-flt="reports:status">'+['open','resolved','dismissed',''].map(s=>'<option value="'+s+'"'+(f.status==s?' selected':'')+'>'+({open:'مفتوح',resolved:'محلول',dismissed:'مرفوض','':'الكل'})[s]+'</option>').join('')+'</select></label>'+btn('flt:reports','تصفية','s')+'</div>');
 h+=items.length?items.map(r=>'<div class="card"><b>'+_esc(RSN[r.reason]||r.reason)+'</b> <small>على الطلب #'+_esc(r.request_id)+' — من '+_esc(r.reporter_nickname||'—')+' — '+_dt(r.created_at)+'</small><p>'+_esc(r.body)+'</p>'
  +(r.has_image?btn('rep:img','عرض صورة البلاغ','s','data-id="'+_esc(r.id)+'"'):'')
  +(canW('reports')?'<form data-cf="rep:resolve" data-id="'+_esc(r.id)+'"><div class="ca-filters"><label>القرار<select name="resolution" required><option value="dismiss">رفض البلاغ</option><option value="uphold">قبول البلاغ (على المبلَّغ عنه)</option><option value="false_report">بلاغ كاذب (على المُبلِّغ)</option></select></label><label>عقوبة (اختياري)<select name="penalty"><option value="">بدون</option><option value="warning">تحذير</option><option value="suspend">إيقاف مؤقت</option><option value="ban">حظر (للمدير فقط)</option></select></label><label>الأيام (للإيقاف)<input name="days" type="number" min="1" max="7" value="3"></label><label>سبب العقوبة<input name="penalty_reason"></label><button class="s">حسم</button></div></form>':'')+'</div>').join(''):empty('لا توجد بلاغات بهذه الحالة.');
 h+=pager('reports');
 if(S.role=='admin'||S.role=='manager'){
  const ca=CUR.appeals||(CUR.appeals={hist:[]});
  let ap=[];try{const a=await _api(P+'/appeals?limit=50'+(ca.hist.length?'&before_id='+ca.hist[ca.hist.length-1]:''));ap=a.items||a||[];ca.next=ap.length?ap[ap.length-1].id:null;ca.last=ap.length<50}catch(e){ap=[];ca.last=true}
  h+=card('التظلمات (قرار خلال 48 ساعة)',ap.length?ap.map(a=>'<div class="card" style="background:#f8fafd"><b>تظلم #'+_esc(a.id)+'</b> <small>على عقوبة #'+_esc(a.penalty_id)+' — '+_esc(a.nickname||'')+' — '+_dt(a.created_at)+'</small><p>'+_esc(a.body)+'</p><form data-cf="appeal:decide" data-id="'+_esc(a.id)+'"><div class="ca-filters"><label>سبب القرار<input name="reason" required></label><button class="s" name="accept" value="1">قبول التظلم</button><button class="r" name="accept" value="0">رفض</button></div></form></div>').join(''):'<small>لا توجد تظلمات بانتظار القرار.</small>')+pager('appeals')}
 render(h)}
/* 9) الألقاب والكبراء (خ12) */
async function rTitles(){loading();if(!guard('titles'))return;
 let h=card('الألقاب والكبراء','<small>الترقية الآلية لجار وجدع فقط؛ ابن بلد وسَنَد باعتماد المدير. المخالفة الجسيمة تسحب اللقب. كل ترقية/سحب مسجلة (community.titles.*).</small>');
 h+='<div class="card"><b>ترقية عضو</b><form data-cf="title:promote"><div class="ca-filters"><label>رقم العضو<input name="member_id" type="number" required></label><label>اللقب<select name="title">'+Object.keys(TITLES).map(t=>'<option>'+_esc(t)+'</option>').join('')+'</select></label><button class="s">ترقية</button></div></form></div>'
 +'<div class="card"><b>سحب لقب</b><form data-cf="title:demote"><div class="ca-filters"><label>رقم العضو<input name="member_id" type="number" required></label><label>السبب (إلزامي)<input name="reason" required></label><button class="r">سحب</button></div></form></div>'
 +'<div class="ca-note">ترشيح كبير الحتة يتم من شاشة إدارة المناطق (تعيين كبير).</div>';
 render(h)}
/* 10) رصيد الثقة وأوزانه (خ12) */
async function rTrust(){loading();if(!guard('trust'))return;
 let w;try{w=await _api(P+'/trust-weights')}catch(e){return render(errView(e))}
 w=w.weights||w;
const LBL={new_person_op:'عملية مع شخص جديد',repeat_op:'تكرار عملية',repeat_op_max_per_pair:'أقصى تكرار لنفس الزوج',vouch:'تزكية ناجحة',id_approved:'بطاقة موثقة',clean_week:'أسبوع نظيف',report_upheld:'بلاغ مؤكد (−)',vouch_violation:'مزكّى خالف (−)',false_report:'بلاغ كاذب (−)',idle_week:'خمول (−/أسبوع)',auto_promote_gad3_min:'حد الترقية التلقائية لجدع'};
 let h=card('أوزان الثقة','<small>نقاط سمعة وليست فلوسًا. كل حركة رصيد تُسجل في community_trust_events بسبب ومرجع.</small>');
 if(canW('trust'))h+='<div class="card"><form data-cf="trust:save">'+Object.keys(LBL).map(k=>'<label style="display:inline-block;margin:4px 8px">'+_esc(LBL[k])+' <input name="'+k+'" type="number" step="1" value="'+_esc(w[k]??0)+'" style="width:80px"></label>').join('')+'<br><button class="s" style="margin-top:6px">حفظ الأوزان</button></form></div>';
 else h+=tbl(['البند','الوزن'],Object.keys(LBL).map(k=>'<tr><td>'+_esc(LBL[k])+'</td><td><b>'+_esc(w[k]??0)+'</b></td></tr>'));
 render(h)}
/* 11) الرسوم والدفتر التقديري (خ14): الرسوم صفر افتراضيًا */
async function rFees(){loading();if(!guard('fees'))return;
 let f,sh;try{f=await _api(P+'/fees')}catch(e){return render(errView(e))}
 try{sh=await _api(P+'/fees/shadow')}catch(e){sh=null}
 let h=card('الرسوم','<small>الرسوم <b>صفر</b> افتراضيًا ومقفولة بمفتاح — لا يتم تحصيل أي مبلغ فعلي.</small>');
 if(canW('fees'))h+='<div class="card"><form data-cf="fees:save"><div class="ca-filters"><label>النوع<select name="fee_type"><option value="fixed"'+(f.fee_type=='fixed'?' selected':'')+'>ثابت</option><option value="percent"'+(f.fee_type=='percent'?' selected':'')+'>نسبة %</option></select></label><label>القيمة<input name="fee_value" type="number" min="0" step="0.5" value="'+_esc(f.fee_value??0)+'"></label><button class="s">حفظ</button></div></form></div>';
 else h+='<p>النوع: <b>'+_esc(f.fee_type=='percent'?'نسبة %':'ثابت')+'</b> — القيمة: <b>'+_esc(f.fee_value??0)+' ج</b></p>';
 if(sh){const rows=(sh.items||[]).map(x=>'<tr><td>'+_esc(x.category||'—')+'</td><td>'+_esc(x.ops??0)+'</td><td>'+_esc(x.estimated??0)+' ج</td></tr>');
  h+=card('الدفتر التقديري (ظل — للقياس فقط)','<small>قيمة الرسوم التقديرية لو كانت مفعّلة؛ يغذي قرار التسعير لاحقًا ولا يحرك أي فلوس.</small>'+tbl(['الفئة','العمليات','التقديري'],rows)+'<p>الإجمالي التقديري: <b>'+_esc(sh.total??0)+' ج</b></p>')}
 render(h)}
/* 12) دفتر الصندوق (خ14): حركة باثنين — المالي ينشئ والمدير يعتمد */
async function rFund(){loading();if(!guard('fund'))return;
 let l;try{l=await _api(P+'/fund')}catch(e){return render(errView(e))}
 const items=l.items||l.entries||[];
 let h=card('دفتر الصندوق','<small>منفصل تمامًا عن wallet_entries. أي حركة تحتاج اثنين: المالي ينشئ والمدير يعتمد (community.fund.*). سقف الصفقة 200–300 ج.</small>');
 h+='<div class="g"><div class="k"><b>'+_esc(l.balance??'—')+' ج</b>رصيد الصندوق</div></div>';
 if(S.role=='finance'||S.role=='admin')h+='<div class="card"><b>قيد جديد (يحتاج اعتماد المدير)</b><form data-cf="fund:add"><div class="ca-filters"><label>النوع<select name="kind"><option value="deposit">إيداع</option><option value="payout">صرف</option><option value="refund">استرداد</option><option value="adjust">تسوية (تضاف للرصيد)</option></select></label><label>المبلغ<input name="amount" type="number" min="1" required></label><label>البيان<input name="note" required></label><button class="s">إنشاء القيد</button></div></form></div>';
 h+=tbl(['التاريخ','النوع','المبلغ','البيان','أنشأه','الحالة','إجراء'],items.map(x=>'<tr><td><small>'+_dt(x.created_at)+'</small></td><td>'+_esc(({deposit:'إيداع',payout:'صرف',refund:'استرداد',adjust:'تسوية'})[x.kind]||x.kind)+'</td><td>'+_esc(x.amount)+' ج</td><td>'+_esc(x.note||'')+'</td><td>'+_esc(x.created_by||'—')+'</td><td>'+chip(x.status=='approved'?'معتمد':'بانتظار اعتماد',x.status=='approved'?'on':'warn')+'</td><td>'
  +(x.status!='approved'&&(S.role=='manager'||S.role=='admin')?btn('fund:approve','اعتماد','s','data-id="'+_esc(x.id)+'"'):'')+'</td></tr>'));
 render(h)}
/* 13) قوالب الطلبات (خ9): إدارة بدون كود، نسخ جديدة عند النشر */
async function rTemplates(){loading();if(!guard('templates'))return;
 let l;try{l=await _api(P+'/templates')}catch(e){return render(errView(e))}
 const items=l.items||l||[];
 let h=card('قوالب الطلبات (إضافة وتعديل بدون كود)','<small>كل تعديل ينشئ نسخة جديدة (رقم + تاريخ) وتبقى الطلبات المفتوحة على نسختها؛ ممنوع حذف قالب له طلبات. الفئات الطبية ممنوعة (قرار).</small>');
 const FT={text:'نص',textarea:'نص طويل',number:'رقم',select:'اختيار'};
 h+=tbl(['القالب','الفئة','الجمهور','مين يشوفه','الحالة','إجراء'],items.map(t=>'<tr><td><b>'+_esc(t.name)+'</b> <small>نسخة '+_esc(t.version??1)+'</small></td><td>'+_esc(t.category||'—')+'</td><td>'+(t.women_only?chip('حريمي بس','warn'):chip('الكل','info'))+'</td><td>'+_esc(t.audience||'الكل')+'</td><td>'+chip(t.active?'مفعّل':'معطّل',t.active?'on':'off')+'</td><td>'
  +(canW('templates')?btn('tpl:edit','تعديل','s','data-id="'+_esc(t.id)+'"')+' '+btn('tpl:toggle',t.active?'تعطيل':'تفعيل',t.active?'r':'s','data-id="'+_esc(t.id)+'" data-active="'+(t.active?1:0)+'"'):'<small class="ca-muted">قراءة</small>')+'</td></tr>'));
 if(canW('templates'))h+='<div class="card"><b>قالب جديد</b><form data-cf="tpl:add"><div class="ca-filters"><label>الاسم<input name="name" required></label><label>الفئة<input name="category" required></label><label><input type="checkbox" name="women_only" style="width:auto"> حريمي بس</label><button class="s">إضافة</button></div><small>بيتعمل بحقل «التفاصيل» افتراضي، وتعدّل الحقول من زر تعديل (حتى 6 حقول).</small></form></div>';
 h+='<div id="ca-tpledit"></div>';render(h)}
async function tplEdit(id){try{const t=await _api(P+'/templates/'+id);const box=qs('#ca-tpledit');if(!box)return;
 const FT=[['text','نص'],['textarea','نص طويل'],['number','رقم'],['select','اختيار']];
 const fields=(t.fields||[]).map((f,i)=>'<tr><td>'+(i+1)+'</td><td><input type="hidden" name="fk" value="'+_esc(f.key||'')+'"><input name="fl" value="'+_esc(f.label||f.key)+'"></td><td><select name="ft">'+FT.map(([v,l])=>'<option value="'+v+'"'+(f.type==v?' selected':'')+'>'+l+'</option>').join('')+'</select></td><td><input name="fo" value="'+_esc((f.options||[]).join(','))+'" placeholder="اختيارات بفواصل"></td><td><input type="checkbox" name="fr" '+(f.required?'checked':'')+'></td></tr>').join('');
 box.innerHTML='<div class="card" style="border:2px solid var(--navy)"><b>تعديل قالب: '+_esc(t.name)+'</b><form data-cf="tpl:save" data-id="'+_esc(t.id)+'"><div class="ca-wrap"><table class="ca-tbl"><thead><tr><th>#</th><th>اسم الحقل</th><th>النوع</th><th>اختيارات (select)</th><th>مطلوب</th></tr></thead><tbody>'+fields+'</tbody></table></div><div class="row" style="margin-top:6px">'+btn('tpl:addfield','＋ حقل','s')+'<button class="s">نشر (نسخة جديدة)</button></div><small>النشر يستبدل القالب بنسخة جديدة ويبقي الطلبات المفتوحة على نسختها.</small></form></div>';
 let _ar=await _loadOr(_api(P+'/areas'),'تعذّر تحميل مناطق الدايرة'),ar=(_ar&&(_ar.items||_ar))||[]
 const on={};(t.areas||[]).forEach(a=>{on[a.area_id]=a.active});
 box.innerHTML+='<div class="card"><b>المناطق اللي القالب ظاهر فيها: '+_esc(t.name)+'</b><form data-cf="tpl:areas" data-id="'+_esc(t.id)+'">'+(ar.length?ar.map(a=>'<label style="display:block"><input type="checkbox" name="ar" value="'+_esc(a.id)+'" '+(on[a.id]?'checked':'')+' style="width:auto"> '+_esc(a.name)+' <small>#'+_esc(a.id)+'</small></label>').join(''):'<small>مفيش مناطق.</small>')+'<button class="s">حفظ المناطق</button></form></div>'}catch(e){_fail(e)}}
/* 14) الإعدادات: مفاتيح التفعيل والحدود (خ6، خ14) */
async function rSettings(){loading();if(!guard('settings'))return;
 let l;try{l=await _api(P+'/settings')}catch(e){return render(errView(e))}
 const s=l.settings||l;
  const FLAG='community_enabled';
 let h=card('مفاتيح التفعيل والحدود','<small>أي تغيير يتسجل في التدقيق بقيمة قبل/بعد (community.settings.update) ويحتاج تأكيد المدير.</small>');
 if(canW('settings')){h+='<div class="card"><form data-cf="settings:save">'+tbl(['المفتاح','القيمة','الوصف'],Object.keys(LBL_SET).map(k=>'<tr><td><code>'+k+'</code></td><td>'+(k==FLAG?'<select name="'+k+'"><option value="0"'+(String(s[k])!='1'?' selected':'')+'>0 — مطفي</option><option value="1"'+(String(s[k])=='1'?' selected':'')+'>1 — شغال</option></select>':'<input name="'+k+'" value="'+_esc(s[k]??'')+'">')+'</td><td><small>'+_esc(LBL_SET[k])+'</small></td></tr>'))+'<div class="ca-note">تغيير مفاتيح التفعيل يحتاج تأكيد المدير ويُسجل قبل/بعد.</div><button class="s">حفظ الإعدادات</button></form></div>'}
 else h+=tbl(['المفتاح','القيمة','الوصف'],Object.keys(LBL_SET).map(k=>'<tr><td><code>'+k+'</code></td><td><b>'+_esc(s[k]??'—')+'</b></td><td><small>'+_esc(LBL_SET[k])+'</small></td></tr>'));
 if(canW('settings')){let ad=[];if(S.role=='admin'){ad=((await _loadOr(_api('/admin/users?q='),'تعذّر تحميل قائمة الأدمن'))||[]).filter(x=>x.role=='admin')}
  const cur=String(s.community_owner_user_id||'');
  h+='<div class="card"><b>مالك الدايرة</b><p><small>المالك الحالي: رقم <b>'+_esc(cur||'—')+'</b>. المالك لازم يكون مستخدم بدور admin، وتغييره للمالك الحالي فقط ويتسجل في التدقيق.</small></p>'+(S.owner?'<form data-cf="owner:save"><label style="display:block;margin:6px 0">اختر من الأدمن<br><select name="owner_pick"><option value="">— اختر —</option>'+ad.map(x=>'<option value="'+(+x.id)+'"'+(String(x.id)==cur?' selected':'')+'>#'+(+x.id)+' — '+_esc(x.name||'')+'</option>').join('')+'</select></label><label style="display:block;margin:6px 0">أو اكتب رقم المستخدم (ID)<br><input name="owner_id" type="number" min="1" step="1" inputmode="numeric"></label><button class="s">حفظ المالك</button></form>':'<div class="ca-note">تغيير المالك متاح للمالك الحالي فقط.</div>')+'</div>'}
 render(h)}
/* 15) سجل التدقيق (خ15): ترقيم 50/صفحة + مرشحات */
async function rAudit(){loading();if(!guard('audit'))return;
 const f=S.flt.audit||{};const p=S.pg.audit||{page:1};
 const q=['page='+p.page];if(f.actor)q.push('actor='+encodeURIComponent(f.actor));if(f.action)q.push('action='+encodeURIComponent(f.action));if(f.from)q.push('from='+encodeURIComponent(f.from));if(f.to)q.push('to='+encodeURIComponent(f.to));
 let l;try{l=await _api(P+'/audit?'+q.join('&'))}catch(e){return render(errView(e))}
 const items=l.items||l||[];setPg('audit',p.page,items.length<50);
 let h=card('سجل التدقيق','<small>المدير يرى كل أفعال community.*؛ المشرف يرى أفعاله؛ المالي يرى المالية. ترقيم 50 لكل صفحة.</small>'
  +'<div class="ca-filters"><label>الفاعل<input data-flt="audit:actor" value="'+_esc(f.actor||'')+'"></label><label>الإجراء<input data-flt="audit:action" value="'+_esc(f.action||'')+'" placeholder="community."></label><label>من تاريخ<input type="date" data-flt="audit:from" value="'+_esc(f.from||'')+'"></label><label>إلى<input type="date" data-flt="audit:to" value="'+_esc(f.to||'')+'"></label>'+btn('flt:audit','تصفية','s')+'</div>');
 h+=tbl(['الوقت','الفاعل','الإجراء','الهدف','تفاصيل'],items.map(a=>'<tr><td><small>'+_dt(a.at||a.created_at)+'</small></td><td>'+_esc(a.actor||'—')+'</td><td><code>'+_esc(a.action)+'</code></td><td>'+_esc(a.target||'—')+'</td><td><small>'+_esc(a.detail||'')+'</small></td></tr>'));
 h+=pager('audit');render(h)}
/* 16) فريق الإدارة (خ6): الأدوار الستة فوق admin/staff */
async function rTeam(){loading();if(!guard('team'))return;
 let l;try{l=await _api(P+'/team')}catch(e){return render(errView(e))}
 const items=l.items||l||[];
 let h=card('فريق الإدارة والأدوار','<small>أدوار فريق الدايرة فوق admin/staff الحاليين من غير تغيير users.role. الإضافة والإزالة للمدير وتُسجل (community.team.*).</small>');
 h+=tbl(['الاسم','الدور','آخر دخول','إجراء'],items.map(m=>'<tr><td><b>'+_esc(m.name||('#'+m.user_id))+'</b></td><td>'+chip(RN[m.role]||m.role,'info')+'</td><td><small>'+(m.last_login?_dt(m.last_login):'—')+'</small></td><td>'+btn('team:del','إزالة','r','data-id="'+_esc(m.user_id)+'" data-role="'+_esc(m.role)+'"')+'</td></tr>'));
 if(canW('team'))h+='<div class="card"><b>إضافة عضو فريق (من مستخدمي admin/staff)</b><form data-cf="team:add"><div class="ca-filters"><label>رقم المستخدم<input name="user_id" type="number" required></label><label>الدور<select name="role">'+['manager','id_reviewer','moderator','area_lead','finance','observer'].map(r=>'<option value="'+r+'">'+RN[r]+'</option>').join('')+'</select></label><button class="s">إضافة</button></div></form></div>';
 render(h)}
/* ===== الأحداث (تفويض، بدون inline onclick) ===== */
const CLICK={
 'idq:view':el=>viewIdDoc(el.dataset.mid,el.dataset.kind,el),
 'rep:img':el=>viewReportImg(el),
 'mem:reveal':el=>revealMember(el.dataset.id),
 'mem:status':el=>memberStatus(el.dataset.id),
 'area:status':el=>areaStatus(el.dataset.id),
 'area:lead':el=>areaLead(el.dataset.id),
 'cm:enable':async()=>{if(!confirm('تفعيل الدايرة للمستخدمين؟ يتسجل في التدقيق.'))return _can('اتلغى — مفيش أي تغيير اتحفظ');await _api(P+'/settings',{community_enabled:1});_okm('تم تفعيل الدايرة');open(S.tab)},
 'cm:retry':()=>open(S.tab),
 'pickup:toggle':async el=>{try{await _api(P+'/pickup-points/'+el.dataset.id+'/status',{active:el.dataset.active=='1'?false:true});_okm('تم');rPickup()}catch(e){_fail(e)}},
 'req:mod':el=>reqModerate(el.dataset.id),
 'fund:approve':async el=>{if(!confirm('اعتماد القيد؟ الاعتماد يحتاج شخصًا غير منشئه.'))return _can('اتلغى — مفيش أي تغيير اتحفظ');try{await _api(P+'/fund/'+el.dataset.id+'/approve',{});_okm('تم الاعتماد');rFund()}catch(e){_fail(e)}},
 'tpl:edit':el=>tplEdit(el.dataset.id),
 'tpl:toggle':async el=>{try{await _api(P+'/templates/'+el.dataset.id+'/toggle',{active:el.dataset.active=='1'?false:true});_okm('تم');rTemplates()}catch(e){_fail(e)}},

 'tpl:addfield':el=>{const tb=el.closest('form').querySelector('tbody');const n=tb.rows.length+1;tb.insertAdjacentHTML('beforeend','<tr><td>'+n+'</td><td><input type="hidden" name="fk" value=""><input name="fl"></td><td><select name="ft"><option value="text">نص</option><option value="textarea">نص طويل</option><option value="number">رقم</option><option value="select">اختيار</option></select></td><td><input name="fo" placeholder="اختيارات بفواصل"></td><td><input type="checkbox" name="fr"></td></tr>')},
 'team:del':async el=>{if(!confirm('إزالة العضو من فريق الدايرة؟'))return _can('اتلغى — مفيش أي تغيير اتحفظ');try{await _api(P+'/team/remove',{user_id:num(el.dataset.id),role:el.dataset.role});_okm('تمت الإزالة');rTeam()}catch(e){_fail(e)}}
};
const FORM={
 'invites.gen':async f=>{const r=await _api(P+'/invites/generate',{area_id:num(val('area_id',f)),count:num(val('count',f))});qs('#ca-codes').innerHTML='<div class="card"><b>الكودات (تظهر الآن فقط):</b><br>'+(r.codes||[]).map(c=>'<span class="ca-codebox">'+_esc(c)+'</span>').join('')+'</div>';_okm('تم توليد الكودات — انسخها الآن')},
 'idq:view0':async()=>{},
 'idq:dec':async()=>{},
 'area:add':async f=>{await _api(P+'/areas',{name:val('name',f),pack:val('pack',f)});_okm('تمت الإضافة');rAreas()},
 'area:status':async f=>{await _api(P+'/areas/'+f.dataset.id+'/status',{status:val('status',f)});_okm('تم تحديث الحالة');rAreas()},
 'area:lead':async f=>{await _api(P+'/areas/'+f.dataset.id+'/lead',{member_id:num(val('member_id',f))});_okm('تم تعيين كبير الحتة (مسجل في التدقيق)');f.reset()},
 'mem:status':async f=>{const a=val('action',f);if(a=='ban'&&!confirm('تأكيد الحظر النهائي؟ الحظر للمدير فقط ويُسجل.'))return _can('اتلغى — مفيش أي تغيير اتحفظ');
  await _api(P+'/members/'+f.dataset.id+'/status',{action:a,days:num(val('days',f))||undefined,reason:val('reason',f)});_okm('تم تنفيذ الإجراء');rMembers()},
 'req:mod':async f=>{const a=val('action',f),r=val('reason',f);if(a!='approve'&&!r)return _fail('السبب إلزامي للرفض/الإخفاء');
  await _api(P+'/requests/'+f.dataset.id+'/moderate',{action:a,reason:r||undefined});_okm('تم');rRequests()},
 'pickup:add':async f=>{await _api(P+'/pickup-points',{area_id:num(val('area_id',f)),shop_id:num(val('shop_id',f))});_okm('تم الربط');rPickup()},
 'rep:resolve':async f=>{const pt=val('penalty',f),pr=val('penalty_reason',f);if(pt&&!pr)return _fail('اكتب سبب العقوبة');await _api(P+'/reports/'+f.dataset.id+'/resolve',{resolution:val('resolution',f),penalty:pt?{type:pt,days:pt=='suspend'?num(val('days',f))||1:undefined,reason:pr}:undefined});_okm('تم الحسم');rReports()},
 'appeal:decide':async(f,sub)=>{if(!sub||!sub.value)return _fail('تعذّر تحديد زر القرار — أعد المحاولة');await _api(P+'/appeals/'+f.dataset.id+'/decide',{accept:sub.value=='1',reason:val('reason',f)});_okm('تم تسجيل القرار');rReports()},
 'title:promote':async f=>{await _api(P+'/titles/promote',{member_id:num(val('member_id',f)),title:val('title',f)});_okm('تمت الترقية');f.reset()},
 'title:demote':async f=>{await _api(P+'/titles/demote',{member_id:num(val('member_id',f)),reason:val('reason',f)});_okm('تم السحب');f.reset()},
 'trust:save':async f=>{const w={};qsa('input[type=number]',f).forEach(i=>{w[i.name]=num(i.value)});await _api(P+'/trust-weights',w);_okm('تم حفظ الأوزان')},
 'fees:save':async f=>{await _api(P+'/fees/settings',{fee_type:val('fee_type',f),fee_value:num(val('fee_value',f))});_okm('تم الحفظ');rFees()},
 'fund:add':async f=>{await _api(P+'/fund/entry',{kind:val('kind',f),amount:num(val('amount',f)),note:val('note',f)});_okm('تم إنشاء القيد — بانتظار اعتماد المدير');rFund()},
 'tpl:areas':async f=>{const id=f.dataset.id;for(const x of qsa('[name=ar]',f)){await _api(P+'/templates/'+id+'/areas',{area_id:num(x.value),active:!!x.checked})}_okm('تم حفظ المناطق');tplEdit(id)},
 'tpl:add':async f=>{await _api(P+'/templates',{name:val('name',f),category:val('category',f),women_only:chk('women_only',f),fields:[{key:'details',label:'التفاصيل',type:'textarea',required:true}]});_okm('تمت الإضافة، عدّل الحقول من زر تعديل');rTemplates()},
 'tpl:save':async f=>{const K=qsa('[name=fk]',f),L=qsa('[name=fl]',f),T=qsa('[name=ft]',f),R=qsa('[name=fr]',f),O=qsa('[name=fo]',f);
  const fields=[];L.forEach((x,i)=>{if(!x.value.trim())return;const o={key:(K[i]&&K[i].value)||('f'+(i+1)+'_'+Date.now().toString(36)),label:x.value.trim(),type:T[i].value,required:!!R[i].checked};if(o.type=='select'&&O[i]&&O[i].value.trim())o.options=O[i].value.split(',').map(z=>z.trim()).filter(Boolean);fields.push(o)});
  if(!confirm('النشر ينشئ نسخة جديدة وتبقى الطلبات المفتوحة على نسختها. متابعة؟'))return _can('اتلغى — مفيش أي تغيير اتحفظ');
  await _api(P+'/templates/'+f.dataset.id+'/publish',{fields});_okm('تم النشر كنسخة جديدة');rTemplates()},
 'owner:save':async f=>{const a=val('owner_pick',f),b=val('owner_id',f),v=b||a;if(!/^\d+$/.test(v)||+v<1)return _fail('اختر مالكًا أو اكتب رقم مستخدم صحيح');if(a&&b&&a!==b)return _fail('اختر من القائمة أو اكتب الرقم، مش الاتنين مختلفين');if(!confirm('تأكيد نقل ملكية الدايرة إلى المستخدم رقم '+v+'؟ يُسجل في التدقيق.'))return _can('اتلغى — مفيش أي تغيير اتحفظ');await _api(P+'/settings',{community_owner_user_id:+v});_okm('تم حفظ المالك');rSettings()},
 'settings:save':async f=>{const o={};Object.keys(LBL_SET).forEach(k=>{o[k]=val(k,f)});for(const k in RNG_SET){const r=RNG_SET[k],t=o[k];if(!/^\d+$/.test(t)||+t<r[0]||+t>r[1])return _fail(LBL_SET[k]+': لازم رقم صحيح بين '+r[0]+' و'+r[1])}if(!confirm('تأكيد حفظ الإعدادات؟ يُسجل التغيير قبل/بعد.'))return _can('اتلغى — مفيش أي تغيير اتحفظ');await _api(P+'/settings',o);_okm('تم حفظ الإعدادات');rSettings()},
 'team:add':async f=>{await _api(P+'/team',{user_id:num(val('user_id',f)),role:val('role',f)});_okm('تمت الإضافة');rTeam()},
 'mem:reveal':async f=>{const r=await _api(P+'/members/'+f.dataset.id+'/reveal-identity',{reason:val('reason',f)});qs('#ca-reveal').innerHTML='<div class="ca-reveal"><b>هوية العضو (ظهرت لمرة واحدة — الكشف مسجل):</b><p>الاسم: <b>'+_esc(r.name)+'</b><br>التليفون: <b>'+_esc(r.phone)+'</b></p><small>لا تنسخ البيانات إلا لغرض السبب المسجل.</small></div>'}
};
document.addEventListener('click',e=>{const el=e.target.closest('[data-ca]');if(!el)return;
 const k=el.dataset.ca;
 if(k.startsWith('pg:')){const[,t,d]=k.split(':');
  if(t=='audit'){const p=S.pg[t]||{page:1};S.pg[t]={page:Math.max(1,p.page+(d=='next'?1:-1))}}
  else{const c=CUR[t]||(CUR[t]={hist:[]});if(d=='next'&&c.next!=null)c.hist.push(c.next);else if(d=='prev')c.hist.pop()}
  open(t);return}
 if(k.startsWith('flt:')){const t=k.slice(4);S.flt[t]=S.flt[t]||{};qsa('[data-flt^="'+t+':"]').forEach(x=>{S.flt[t][x.dataset.flt.split(':')[1]]=x.value});S.pg[t]={page:1};CUR[t]={hist:[]};open(t);return}
 if(k.startsWith('idq:')&&k=='idq:dec')return;
 const fn=CLICK[k];if(fn){e.preventDefault();Promise.resolve(fn(el)).catch(x=>_fail(x))}});
document.addEventListener('submit',e=>{const f=e.target.closest('form[data-cf]');if(!f)return;e.preventDefault();
 const k=f.dataset.cf,sub=e.submitter;
 if(k.startsWith('idq:')){const dec=sub&&sub.value;if(!dec)return _fail('تعذّر تحديد زر القرار — أعد المحاولة');
  return _api(P+'/id-review',{member_id:num(f.dataset.mid||f.dataset.id),decision:dec,reason:val('reason',f)||undefined}).then(()=>{_okm('تم تسجيل القرار');rIdq()}).catch(x=>_fail(x))}
 const fn=FORM[k];if(fn)Promise.resolve(fn(f,sub)).catch(x=>_fail(x))});
const R={metrics:rMetrics,invites:rInvites,idqueue:rIdq,members:rMembers,areas:rAreas,pickup:rPickup,requests:rRequests,reports:rReports,titles:rTitles,trust:rTrust,fees:rFees,fund:rFund,templates:rTemplates,settings:rSettings,audit:rAudit,team:rTeam};
async function open(tab){if(!CTABS[tab])return;S.tab=tab;await detectRole();
 qsa('nav button[data-k]').forEach(b=>{b.classList.toggle('on',b.dataset.k=='c_'+tab)});
 try{await R[tab]()}catch(e){_fail(e)}}
async function badges(){try{const m=await _api(P+'/metrics');const c=m.counters||m;const o={};if(c.id_pending)o.idqueue=c.id_pending;const rv=(c.requests&&c.requests.review)??c.requests_review;if(rv)o.requests=rv;if(c.reports_open)o.reports=c.reports_open;if(c.appeals_open)o.reports=(o.reports||0)+c.appeals_open;return o}catch(e){return{}}}
let installed=false;
function installInto(T,V,G){
 if(installed)return true;
 if(!T||!V||!Array.isArray(G))return false;
 try{Object.keys(CTABS).forEach(k=>{T['c_'+k]=CTABS[k];V['c_'+k]=()=>open(k)});
  CGROUPS.forEach(([g,ks])=>G.push(['الدايرة · '+g,ks.map(k=>'c_'+k)]));installed=true;return true}catch(e){return false}}
function install(){const glob=n=>{try{return (0,eval)('typeof '+n+'!=="undefined"?'+n+':null')}catch(e){return null}};
 return installInto(glob('TABS'),glob('V'),glob('NAV_GROUPS'))}
const reset=()=>{S.role=null;S.tab=null;S.pg={};S.flt={}};
window.LaqinoCommunityAdmin={version:'1.2.0',reset,detect:detectRole,canRead:canR,prefix:P,tabs:CTABS,groups:CGROUPS,open,badges,install,installInto,role:()=>S.role};
})();

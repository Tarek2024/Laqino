
/* المرحلة 70 (م5 المحلات): واجهة العميل = أنواع + محلات المنطقة + أصناف المحل بصور + طلب (لو مفعّل). كل نص من الخادم يمر عبر esc. */
const T=localStorage.getItem('t'),m=document.getElementById('m'),$=i=>document.getElementById(i);let R=+localStorage.getItem('rg')||0;
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const rgHdr=()=>{try{const g=localStorage.getItem('rg');return g?{'X-Region-Id':g}:{}}catch(e){return {}}};
var __API_MS=30000,__apiSig=function(ms){try{if(typeof AbortSignal!=='undefined'&&AbortSignal.timeout)return AbortSignal.timeout(ms);if(typeof AbortController!=='undefined'){var c=new AbortController();setTimeout(function(){c.abort()},ms);return c.signal}}catch(e){}return undefined};
const api=async(p,b)=>{const r=await fetch('/api'+p,{method:b===undefined?'GET':'POST',headers:{'Content-Type':'application/json',...rgHdr(),...(T?{Authorization:'Bearer '+T}:{})},body:b===undefined?undefined:JSON.stringify(b),signal:__apiSig(__API_MS)}).catch(e=>{throw(e&&e.name==='AbortError')?new Error('الطلب اتأخر عن الرد، جرّب تاني'):e});const j=await r.json().catch(()=>({}));if(!r.ok){const e=new Error(j.error||'تعذّر التنفيذ');if(j.code){e.code=j.code;e.status=r.status;e.data=j}throw e}return j};
/* بوابة المنطقة (region-gate.js): تفاصيل المحل — البروفايل والمنيو — لو رجعت REGION_REQUIRED أو OUT_OF_REGION
   بتفتح اختيار المنطقة وبتعيد نفس الطلب تلقائيًا بعد ما المستخدم يختار، من غير ريفريش. */
const apiGate=window.LaqRegionGate?LaqRegionGate.guard(api):api;
addEventListener('laqino:region',()=>{R=+localStorage.getItem('rg')||0});
let TY=0,Q='',ALL=0,SID=+(location.hash.match(/^#s(\d{1,9})$/)||[])[1]||0,CART=SID?LaqCart.shopLines(SID):{},SNAME='',KEY='',BUSY=0,msg='',isErr=0,TYPES=[];
const money=x=>Math.round(x*100)/100;
/* phase-82: الصور عامة ومخزَّنة في المتصفح عبر /api/shops/<محل>/images/<ملف>؛ تظهر للزائر بلا تسجيل دخول، وlazy، ولو فشلت تظهر أيقونة النوع بدلها. */
const imgUrl=(sid,f)=>'/api/shops/'+(+sid)+'/images/'+(+f);
const SHT={};
const tyIcon=id=>{const t=TYPES.find(x=>x.id==id);return t&&t.icon?t.icon:'🛍️'};
window.imf=el=>{const p=el.parentNode;if(!p)return;const d=document.createElement('span');d.className='imph '+(el.dataset.cls||'');d.setAttribute('aria-hidden','true');d.textContent=el.dataset.ic||'🛍️';p.replaceChild(d,el)};
const lgTag=(sid,f,ic,priority=false)=>f?imgTag(sid,f,'',ic,priority):phTag('',ic);
const cvTag=(sid,f,ic,priority=false)=>f?imgTag(sid,f,'',ic,priority):phTag('',ic);
const imgTag=(sid,f,cls,ic,priority=false)=>`<img class="${cls}" alt="" loading="${priority?'eager':'lazy'}" decoding="async" fetchpriority="${priority?'high':'auto'}" src="${imgUrl(sid,f)}" data-cls="${cls}" data-ic="${esc(ic)}" onerror="imf(this)">`;
const phTag=(cls,ic)=>`<span class="imph ${cls}" aria-hidden="true">${esc(ic)}</span>`;
window.sty=id=>{TY=id;list()};window.sall=v=>{ALL=v?1:0;list()};
let qt=0;window.sq=v=>{Q=v;clearTimeout(qt);qt=setTimeout(list,350)};
window.sopen=id=>{SID=id;CART=LaqCart.shopLines(id);SNAME='';KEY='';msg='';try{history.pushState({lqS:1},'','#s'+id)}catch(e){}menu()};
window.sback=()=>{SID=0;if(history.state&&history.state.lqS){try{history.back()}catch(e){}}else{try{history.replaceState(null,'',location.pathname)}catch(e){}}list()};
const badge=o=>o?'<span class="bd on">مفتوح الآن</span>':'<span class="bd off">مغلق حاليًا</span>';
/* كارت المحل: غلاف + لوجو + اسم + نوع + مفتوح/مغلق (الغلاف يرجع لأول صورة صنف لو المحل مارفعش غلاف) */
const shopCard=(s,index=0)=>(SHT[s.id]=s.type_id,`<button class="card sc shc" onclick="sopen(${s.id})"><div class="cv">${cvTag(s.id,s.cover_file_id,tyIcon(s.type_id),index<2)}</div><div class="lgw">${lgTag(s.id,s.logo_file_id,tyIcon(s.type_id),index<2)}</div><div class="sb"><b>${esc(s.name_ar)}</b> <small>${esc(s.type_name)}</small><br><small>${esc(s.region_name)}${s.address?' — '+esc(s.address):''}</small><br>${badge(s.is_open)} <small>· ${+s.item_count} صنف</small></div></button>`);

const shopApplyCard=()=>`<section class="card shop-apply" id="shop-apply"><h3>عندك محل؟</h3><p>انضم إلى محلات لاقينو وعرّف العملاء على منتجاتك وخدماتك.</p><button type="button" class="full" onclick="shopApplyToggle()">قدّم كمحل</button><div id="shop-apply-form" hidden></div></section>`;
window.shopApplyToggle=async()=>{const box=$('shop-apply-form');if(!box)return;if(box.hidden===false){box.hidden=true;return}if(!T){box.hidden=false;box.innerHTML='<p class="n">سجّل الدخول أولًا، وبعدها قدّم بيانات محلك.</p><a class="full" href="/?account=1&next=%2Fshops.html">تسجيل الدخول</a>';return}box.hidden=false;box.innerHTML='<p class="n">جاري تحميل بيانات التسجيل…</p>';try{const [rr,tt]=await Promise.all([api('/regions?parent_id=1'),api('/shop-types')]);if(!tt.enabled)throw new Error('تسجيل المحلات غير مفعّل حاليًا');const regs=rr||[];if(R&&!regs.some(x=>+x.id===R))regs.unshift({id:R,name_ar:localStorage.getItem('rgn')||'منطقتي'});box.innerHTML=`<form id="shop-apply-form-inner" onsubmit="shopApplySubmit(event)"><label>نوع المحل</label><select name="type_id" required><option value="">اختر النوع</option>${tt.items.map(x=>`<option value="${+x.id}">${esc(x.name_ar)}</option>`).join('')}</select><label>المنطقة</label><select name="region_id" required><option value="">اختر المنطقة</option>${regs.map(x=>`<option value="${+x.id}" ${+x.id===R?'selected':''}>${esc(x.name_ar)}</option>`).join('')}</select><label>اسم المحل</label><input name="name_ar" required minlength="3" maxlength="80" placeholder="اسم المحل"><label>العنوان بالتفصيل</label><input name="address" required minlength="3" maxlength="200" placeholder="الشارع والمنطقة"><label>رقم الهاتف</label><input name="phone" required inputmode="tel" placeholder="01xxxxxxxxx"><button class="full" type="submit">إرسال طلب الانضمام</button><p class="n">طلبك هيوصل للإدارة للمراجعة، والمحل هيظهر للعملاء بعد الموافقة.</p></form>`}catch(e){box.innerHTML=`<p class="e">${esc(e.message||e)}</p>`}};
window.shopApplySubmit=async e=>{e.preventDefault();const form=e.currentTarget,b=form.querySelector('button[type="submit"]');if(!form||!b)return;b.disabled=true;try{const d=Object.fromEntries(new FormData(form).entries());d.type_id=+d.type_id;d.region_id=+d.region_id;const r=await api('/shops/apply',d);form.innerHTML=`<p class="okm"><b>تم إرسال طلبك بنجاح ✓</b></p><p>رقم الطلب #${esc(r.id)} — طلبك قيد مراجعة الإدارة.</p>`; }catch(err){alert(err.message||'تعذّر إرسال الطلب');b.disabled=false}};
let ROLEQ=null;const roleQ=()=>ROLEQ||(ROLEQ=(T?api('/me').catch(()=>({})):Promise.resolve({})).then(x=>(x&&x.role)||''));
async function list(){
 try{const t=await api('/shop-types');if(!t.enabled){m.innerHTML='<div class="card"><b>قسم المحلات غير متاح حاليًا.</b><br><small>هيظهر هنا أول ما يتفعّل في منطقتك.</small></div>';return}TYPES=t.items;
 const role=await roleQ();const STAFF=role==='admin'||role==='staff';if(!STAFF)ALL=0;  /* «كل المناطق» للأدمن/الموظفين بس — السيرفر بيتجاهلها لأي حد تاني */
 const qs=[];if(ALL)qs.push('all_regions=1');else if(R)qs.push('region_id='+R);if(TY)qs.push('type_id='+TY);if(Q.trim())qs.push('q='+encodeURIComponent(Q.trim()));
 const l=await api('/shops'+(qs.length?'?'+qs.join('&'):''));const NEEDS=!!l.needs_region;
 const act=document.activeElement&&document.activeElement.id=='sqi';
 m.innerHTML=`<input id="sqi" value="${esc(Q)}" placeholder="ابحث باسم المحل" aria-label="بحث" oninput="sq(this.value)"><div class="chips" role="group" aria-label="نوع المحل"><button class="${TY?'':'on'}" onclick="sty(0)">الكل</button>${TYPES.map(x=>`<button class="${TY==x.id?'on':''}" onclick="sty(${x.id})">${esc(x.name_ar)}</button>`).join('')}</div>`
  +(R?(STAFF?`<label class="n"><input type="checkbox" ${ALL?'checked':''} onchange="sall(this.checked)"> كل المناطق</label>`:''):'<p class="n">اختار منطقتك من <a href="/">الصفحة الرئيسية</a> عشان تشوف محلات منطقتك.</p>')
  +(NEEDS?'<div class="card"><b>اختار منطقتك الأول</b><br><small>عشان نوريك محلات منطقتك. اختار المنطقة من الصفحة الرئيسية'+(STAFF?'، أو فعّل «كل المناطق» لو حابب تشوف الكل':'')+'.</small><br><a class="full" href="/">اختار منطقتك</a></div>':(l.items.length?l.items.map((s,i)=>shopCard(s,i)).join(''):'<div class="card"><small>لا توجد محلات مطابقة حاليًا.</small></div>'))+shopApplyCard();
 if(act){const e=$('sqi');e.focus();e.setSelectionRange(e.value.length,e.value.length)}}
 catch(e){m.innerHTML=`<div class="card"><p class="e">${esc(e&&e.message?e.message:e)}</p></div>`}}
let MENU_CAT=0,MENU_Q='',MENU_OFFSET=0,MENU_TOTAL=0,MENU_PAGE_INDEX=0,MENU_HAS_MORE=false,MENU_LOADING=false,MENU_TIMER=0,MENU_PAGE=40,MENU_ITEM_CACHE={},MENU_REQUEST_ID=0;
const findMenuItem=id=>MENU_ITEM_CACHE[+id]||((window.MENU||{}).items||[]).find(x=>+x.id===+id);
function updateMenuCategoryUI(){const strip=document.querySelector('#menu-tools-host .menu-cats');if(!strip)return;strip.querySelectorAll('button[data-category]').forEach(b=>{const on=+b.dataset.category===+MENU_CAT;b.classList.toggle('on',on);b.setAttribute('aria-pressed',on?'true':'false')});const active=strip.querySelector('button.on');if(active){const sr=strip.getBoundingClientRect(),br=active.getBoundingClientRect();if(br.left<sr.left+8||br.right>sr.right-8)active.scrollIntoView({block:'nearest',inline:'nearest',behavior:'smooth'})}}
window.mcat=id=>{MENU_CAT=+id;MENU_PAGE_INDEX=0;updateMenuCategoryUI();const results=$('menu-results');if(results)results.classList.add('is-loading');loadMenuItems(true)};
window.mq=value=>{MENU_Q=value;MENU_PAGE_INDEX=0;MENU_REQUEST_ID++;MENU_LOADING=false;clearTimeout(MENU_TIMER);MENU_TIMER=setTimeout(()=>loadMenuItems(true),300)};
async function loadMenuItems(reset=false){
 if(!SID||!window.MENU||(!reset&&MENU_LOADING))return;
 const requestId=++MENU_REQUEST_ID;
 MENU_LOADING=true;
 const results=$('menu-results');if(results)results.classList.add('is-loading');
 const offset=reset?0:MENU_OFFSET,params=new URLSearchParams({limit:String(MENU_PAGE),offset:String(offset)});
 if(MENU_CAT>0)params.set('category_id',String(MENU_CAT));  // -1 = «بدون قسم»: بنجيب الكل ونفلتر محليًا، مفيش category_id للسيرفر
 if(MENU_Q.trim())params.set('q',MENU_Q.trim());
 try{
  const d=await api('/shops/'+SID+'/menu?'+params.toString());
  if(requestId!==MENU_REQUEST_ID)return;
  let incoming=d.items||[];
  /* «بدون قسم» بيتفلتر محليًا (مفيش category_id=-1 للسيرفر)، فلو وقفنا على أول صفحة
     الصنف من غير قسم ممكن يكون في صفحة تانية والفلتر يطلع فاضي. هنا بنكمّل الصفحات
     لحد ما كل أصناف المحل تتحمّل، وبعدها بنرسم مرة واحدة. */
  if(MENU_CAT<0){
    const acc=incoming.slice();let next=offset+incoming.length,total=+d.total_items||0,guard=0;
    while((!!d.has_more||next<total)&&guard++<25){
      const p2=new URLSearchParams({limit:String(MENU_PAGE),offset:String(next)});
      if(MENU_Q.trim())p2.set('q',MENU_Q.trim());
      const d2=await api('/shops/'+SID+'/menu?'+p2.toString());
      if(requestId!==MENU_REQUEST_ID)return;
      const inc2=d2.items||[];if(!inc2.length)break;
      inc2.forEach(x=>acc.push(x));next+=inc2.length;total=+d2.total_items||total;
      if(!(!!d2.has_more||next<total))break;
    }
    incoming=acc;
  }
  incoming.forEach(x=>MENU_ITEM_CACHE[+x.id]=x);
  window.MENU.items=reset?incoming:(window.MENU.items||[]).concat(incoming);
  MENU_TOTAL=+d.total_items||0;MENU_OFFSET=offset+incoming.length;MENU_HAS_MORE=MENU_CAT<0?false:(!!d.has_more||MENU_OFFSET<MENU_TOTAL);
  drawMenu();

 }catch(e){if(requestId===MENU_REQUEST_ID){const results=$('menu-results');if(results)results.classList.remove('is-loading');let err=$('menu-load-error');if(!err&&results){err=document.createElement('p');err.id='menu-load-error';err.className='e';results.prepend(err)}if(err)err.textContent=e.message||'تعذّر تحميل الأصناف'}}
 finally{if(requestId===MENU_REQUEST_ID){MENU_LOADING=false;const more=$('menu-more');if(more){more.disabled=false;more.textContent='عرض المزيد من الأصناف'}}}
}
window.loadMoreMenu=()=>{if(!MENU_LOADING&&MENU_HAS_MORE)loadMenuItems(false)};
/* اسم بلغة الواجهة: الإنجليزي لو الواجهة إنجليزي ومعاه اسم إنجليزي، وإلا العربي.
   المنيو كان بيرسم name_ar دايمًا فكان عربي في وضع الإنجليزي (بند محمد). */
const LQEN=()=>{try{return document.documentElement.getAttribute('lang')==='en'}catch(e){return false}};
const nm=o=>{if(!o)return '';const a=o.name_ar||'',e=o.name_en||'';return LQEN()?(e||o.name||a):(a||o.name||e)};
let MENU_SWIPE_START=null,MENU_SWIPE_CLASS='',MENU_SUPPRESS_SWIPE_CLICK=false,MENU_SUPPRESS_SWIPE_TARGET=null;
function menuSwipeStart(e){if(!e||e.isPrimary===false||e.button>0)return;const card=e.target&&e.target.closest&&e.target.closest('#menu-results .gi');if(!card||e.target.closest('.opt-modal,[data-no-menu-swipe],input,select,textarea,a'))return;MENU_SWIPE_START={x:e.clientX,y:e.clientY,id:e.pointerId,target:e.target,card};}
function menuSwipeMove(e){const s=MENU_SWIPE_START;if(!s||e.pointerId!==s.id)return;s.dx=e.clientX-s.x;s.dy=e.clientY-s.y;}
function menuSwipeEnd(e){const s=MENU_SWIPE_START;if(!s||e.pointerId!==s.id)return;const dx=e.clientX-s.x,dy=e.clientY-s.y;MENU_SWIPE_START=null;if(Math.abs(dx)<46||Math.abs(dx)<Math.abs(dy)*1.3)return;MENU_SUPPRESS_SWIPE_CLICK=true;MENU_SUPPRESS_SWIPE_TARGET=s.target;setTimeout(()=>{MENU_SUPPRESS_SWIPE_CLICK=false;MENU_SUPPRESS_SWIPE_TARGET=null},250);if(e.cancelable)e.preventDefault();const cats=(window.MENU&&window.MENU.categories)||[],ids=[0,...cats.map(c=>+c.id)],at=ids.indexOf(+MENU_CAT),next=Math.max(0,Math.min(ids.length-1,(at<0?0:at)+(dx<0?1:-1)));if(next===at||ids[next]===undefined)return;MENU_SWIPE_CLASS=dx<0?'menu-swipe-next':'menu-swipe-prev';mcat(ids[next]);}
function menuSwipeClickGuard(e){if(!MENU_SUPPRESS_SWIPE_CLICK)return;const t=MENU_SUPPRESS_SWIPE_TARGET;if(!t||t===e.target||t.contains(e.target)||e.target.contains(t)){MENU_SUPPRESS_SWIPE_CLICK=false;MENU_SUPPRESS_SWIPE_TARGET=null;e.preventDefault();e.stopPropagation();if(e.stopImmediatePropagation)e.stopImmediatePropagation();}}
function bindMenuSwipe(){const el=$('menu-products');if(!el||el.dataset.swipeBound)return;el.dataset.swipeBound='1';el.addEventListener('pointerdown',menuSwipeStart,{passive:true});window.addEventListener('pointermove',menuSwipeMove,{passive:true});window.addEventListener('pointerup',menuSwipeEnd,{passive:false});window.addEventListener('pointercancel',()=>{MENU_SWIPE_START=null},{passive:true});document.addEventListener('click',menuSwipeClickGuard,true);}

// قرار هندسي 12 ديسمبر 2026: الأصناف اللي من غير قسم ما تختفيش لما تختار قسم.
// MENU_CAT: 0 = الكل، رقم موجب = قسم، -1 = «بدون قسم». الصنف من غير قسم بيظهر
// تحت «بدون قسم» (وفي «الكل»)، ومابيتحسبش في أي قسم تاني.
// شريط الأقسام بيتبني من كل الأصناف المحمّلة (مش أول صفحة): الأصناف اللي من غير
// قسم ممكن تظهر في صفحة تانية بعد أول رسم، فالزر لازم يظهر وقتها — قبل كده
// host.dataset.ready كان بيخلي الرسومات اللي بعدها تحدّث الاختيار من غير ما
// تعيد بناء الأزرار، فالزر ما كانش يظهر خالص.
function menuCatsHtml(cats,all){
 const uncat=all.some(x=>!+x.category_id);
 return '<button type="button" data-category="0" class="'+(!MENU_CAT?'on':'')+'" aria-pressed="'+(!MENU_CAT?'true':'false')+'" onclick="mcat(0)">الكل</button>'
  +cats.map(c=>'<button type="button" data-category="'+(+c.id)+'" class="'+(MENU_CAT==c.id?'on':'')+'" aria-pressed="'+(MENU_CAT==c.id?'true':'false')+'" onclick="mcat('+c.id+')">'+esc(nm(c))+'</button>').join('')
  +(uncat?'<button type="button" data-category="-1" class="'+(MENU_CAT==-1?'on':'')+'" aria-pressed="'+(MENU_CAT==-1?'true':'false')+'" onclick="mcat(-1)">بدون قسم</button>':'');
}
function menuToolsHtml(cats,all,swipeHint){
 return '<div class="menu-tools"><input id="menu-search" value="'+esc(MENU_Q)+'" oninput="mq(this.value)" placeholder="ابحث عن صنف..." aria-label="بحث في الأصناف"><div class="menu-cats">'+menuCatsHtml(cats,all)+'</div>'+swipeHint+'</div>';
}
function menuRowMatch(x){return !MENU_CAT||(MENU_CAT<0?!+x.category_id:+x.category_id===MENU_CAT);}
function drawMenu(){const d=window.MENU;if(!d)return;const can=!!window.MENU_CAN,cats=d.categories||[],all=d.items||[],q=MENU_Q.trim().toLocaleLowerCase();const featured=!MENU_CAT&&!q?all.filter(x=>x.is_featured).slice(0,20):[];const rows=all.filter(x=>menuRowMatch(x)&&(!q||String((x.name_ar||'')+' '+(x.name_en||'')+' '+(x.name||'')+' '+(x.description||'')).toLocaleLowerCase().includes(q))&&(MENU_CAT||q||!x.is_featured));const popular=!MENU_CAT&&!q?all.filter(x=>x.orders_count>0&&!x.is_featured).sort((a,b)=>b.orders_count-a.orders_count).slice(0,4):[];const swipeHint=cats.length>0?'<div class="menu-swipe-hint">اسحب يمين أو شمال للتنقل بين الأقسام</div>':'';const tools=menuToolsHtml(cats,all,swipeHint);const list=rows.length?'<div class="grid" style="display:block"><div class="menu-grid '+MENU_SWIPE_CLASS+'">'+rows.map((x,i)=>itemRow(x,can,i)).join('')+'</div></div>':(featured.length?'':'<div class="card"><small>لا توجد أصناف مطابقة في القسم أو البحث.</small></div>');const top=featured.length?'<div class="popular-wrap"><b>اختيارات المحل</b><div class="menu-grid">'+featured.map((x,i)=>itemRow(x,can,i)).join('')+'</div></div>':'';const pop=popular.length?'<div class="popular-wrap"><b>الأكثر طلبًا</b><div class="popular-row">'+popular.map(x=>'<button onclick="focusItem('+x.id+')"><b>'+esc(nm(x))+'</b><small>'+esc(money(x.price))+' ج · '+x.orders_count+' طلب</small></button>').join('')+'</div></div>':'';const more=MENU_HAS_MORE?'<div class="menu-more-wrap"><button type="button" id="menu-more" '+(MENU_LOADING?'disabled':'')+' onclick="loadMoreMenu()">'+(MENU_LOADING?'جاري تحميل الأصناف…':'عرض المزيد من الأصناف')+'</button></div>':'';
const host=$('menu-tools-host'),results=$('menu-results');/* شريط الأقسام بيوصف منيو المحل مش نتائج البحث: بنحدّثه من النداءات اللي مش بحث بس،
   عشان البحث ما يغيّرش الأقسام. وإعادة البناء بتمس قائمة الأقسام لوحدها — الخانة
   والبحث بره، فالتركيز والكيبورد ما يضيعوش. */
if(host&&!host.dataset.ready){host.innerHTML=tools;host.dataset.ready='1';host.dataset.uncat=all.some(x=>!+x.category_id)?'1':'0';bindMenuSwipe()}else if(host){/* حالة «فيه صنف من غير قسم» بتتحسب من نداء «الكل» بس: بعد اختيار قسم
     الرد بيستبدل MENU.items بأصناف القسم، فالحساب هنا كان بيخفي الزرار وانت
     جوّه قسم. الزرار لازم يفضل ظاهر على كل التابات. */
if(MENU_CAT<=0&&!MENU_Q.trim()){const uncatKey=all.some(x=>!+x.category_id)?'1':'0';if(host.dataset.uncat!==uncatKey){const strip=host.querySelector('.menu-cats');if(strip)strip.innerHTML=menuCatsHtml(cats,all);host.dataset.uncat=uncatKey}}updateMenuCategoryUI()}if(results){results.innerHTML=top+pop+list+more;results.classList.remove('is-loading');const grid=results.querySelector('.menu-grid');if(grid&&MENU_SWIPE_CLASS)grid.classList.add(MENU_SWIPE_CLASS);MENU_SWIPE_CLASS=''}}
window.focusItem=id=>{const el=$('it'+id);if(el)el.scrollIntoView({behavior:'smooth',block:'center'})};
const total=()=>money(Object.values(CART).reduce((a,x)=>a+x.p*x.q,0));
const cartQty=id=>Object.values(CART).filter(x=>+x.item_id===+id).reduce((a,x)=>a+x.q,0);
window.cartRemove=key=>{const x=CART[key];if(!x)return;delete CART[key];cartRefresh(x.item_id)};
window.cartMinus=key=>{const x=CART[key];if(!x)return;x.q=Math.max(0,x.q-1);if(!x.q)delete CART[key];cartRefresh(x.item_id)};
const cartRefresh=id=>{if(SID)LaqCart.saveShop(SID,CART,SNAME);if(id!==undefined){const q=$('q'+id);if(q)q.textContent=cartQty(id)}const t=$('ct');if(t)t.textContent=total()+' ج';const b=$('ob');if(b)b.disabled=!Object.keys(CART).length;const box=$('cart-lines');if(box)box.innerHTML=Object.entries(CART).map(([key,x])=>'<div class="cart-line"><div class="cart-line-info"><b>'+esc(x.q+'× '+(x.name||''))+'</b><small>'+esc((x.options||[]).map(v=>v.group_name+': '+v.name).join('، ')||'بدون إضافات')+'</small><span>'+esc(money(x.p*x.q))+' ج</span></div><div class="cart-line-actions">'+(((findMenuItem(x.item_id)||{}).options||[]).length?'<button type="button" aria-label="تعديل الاختيارات" onclick="cartEdit(\''+esc(key)+'\')">تعديل</button>':'')+'<button type="button" aria-label="تقليل الكمية" onclick="cartMinus(\''+esc(key)+'\')">−</button><button type="button" class="cart-remove" aria-label="حذف الصنف من السلة" onclick="cartRemove(\''+esc(key)+'\')">حذف</button></div></div>').join('')};
window.ISET={};
/* سلة موحّدة محفوظة (cart-store.js): أسعار الأصناف المحفوظة تتحدّث من المنيو الحالي لو الصنف ظاهر؛ الإرسال والأسعار الحقيقية عند الخادم زي ما هي */
const reconcileCart=()=>{for(const x of Object.values(CART)){const it=MENU_ITEM_CACHE[+x.item_id];if(!it)continue;const np=money(+it.price+(x.options||[]).reduce((a,v)=>a+(+v.price_delta||0),0));if(np>0&&np!==x.p)x.p=np}};
window.cartReload=id=>{if(SID===id){CART=LaqCart.shopLines(id);if(typeof cartRefresh==='function')cartRefresh()}};
const itemRow=(x,can,index=0)=>{const ids=x.image_ids||[],ic=tyIcon(SHT[SID]);ISET[x.id]=ids;return `<div class="gi" id="it${x.id}">${ids.length?`<button class="zb" aria-label="تكبير صورة ${esc(nm(x))}" onclick="zoom(${x.id},0)">${imgTag(SID,ids[0],'',ic,index<4)}${ids.length>1?`<span class="more">+${ids.length-1}</span>`:''}</button>`:`<div class="zb" style="cursor:default">${phTag('',ic)}</div>`}<div class="gb"><b>${esc(nm(x))}</b><span class="pr">${esc(money(x.price))} ج</span>${x.description?`<small>${esc(x.description)}</small>`:''}${can?`<div class="row"><button class="line" aria-label="أقل" onclick="cq(${x.id},-1)">−</button><b id="q${x.id}">${cartQty(x.id)}</b><button class="line" aria-label="أكثر" onclick="${x.options&&x.options.length?`chooseItem(${x.id})`:`cq(${x.id},1)`}">＋</button></div>`:''}</div></div>`};
/* المعاينة المكبّرة: كل صور الصنف، تمرير بالسحب أو الأسهم، إغلاق بالزر أو الخلفية أو Esc */
let LB=null;
const lbDraw=()=>{const l=LB;if(!l)return;const f=l.ids[l.i],ic=tyIcon(SHT[SID]);$('lbs').innerHTML=imgTag(SID,f,'',ic).replace('loading="lazy"','');$('lbc').textContent=(l.i+1)+' / '+l.ids.length;[...document.querySelectorAll('#lb .th button')].forEach((b,k)=>b.className=k==l.i?'on':'')};
window.lbgo=d=>{if(!LB)return;LB.i=(LB.i+d+LB.ids.length)%LB.ids.length;lbDraw()};
window.lbset=i=>{if(LB){LB.i=i;lbDraw()}};
window.lbclose=()=>{const e=$('lb');if(e)e.remove();document.body.style.overflow=LB?LB.ov:'';document.removeEventListener('keydown',lbkey);if(LB&&LB.back&&LB.back.focus)LB.back.focus();LB=null};
const lbkey=e=>{if(e.key=='Escape')lbclose();else if(e.key=='ArrowLeft')lbgo(1);else if(e.key=='ArrowRight')lbgo(-1)};
window.zoom=(id,i)=>{const ids=ISET[id]||[];if(!ids.length)return;LB={ids,i:i||0,ov:document.body.style.overflow,back:document.activeElement};
 const many=ids.length>1,ic=tyIcon(SHT[SID]),d=document.createElement('div');d.id='lb';d.setAttribute('role','dialog');d.setAttribute('aria-modal','true');d.setAttribute('aria-label','صور الصنف');
 d.innerHTML=`<span class="lc" id="lbc" aria-live="polite"></span><button class="lx" aria-label="إغلاق" onclick="lbclose()">✕</button><div class="st" id="lbs"></div>${many?`<button class="ln" aria-label="التالية" onclick="lbgo(1)">‹</button><button class="lp" aria-label="السابقة" onclick="lbgo(-1)">›</button><div class="th">${ids.map((f,k)=>`<button aria-label="صورة ${k+1}" onclick="lbset(${k})">${imgTag(SID,f,'',ic)}</button>`).join('')}</div>`:''}`;
 d.addEventListener('click',e=>{if(e.target===d||e.target.id=='lbs')lbclose()});let x0=null;d.addEventListener('touchstart',e=>{x0=e.touches[0].clientX},{passive:true});d.addEventListener('touchend',e=>{if(x0===null||!many)return;const dx=e.changedTouches[0].clientX-x0;x0=null;if(Math.abs(dx)>45)lbgo(dx<0?1:-1)},{passive:true});
 document.body.appendChild(d);document.body.style.overflow='hidden';document.addEventListener('keydown',lbkey);lbDraw();d.querySelector('.lx').focus()};
let OPT_EDIT_KEY=null;
window.cartEdit=key=>{const x=CART[key];if(x)chooseItem(x.item_id,key)};
window.chooseItem=(id,editKey)=>{const x=findMenuItem(id);OPT_EDIT_KEY=editKey||null;if(!x||!x.options||!x.options.length)return window.cq(id,1);const old=$('opt-modal');if(old)old.remove();const d=document.createElement('div');d.id='opt-modal';d.className='opt-modal';d.setAttribute('role','dialog');d.setAttribute('aria-modal','true');const prior=editKey&&CART[editKey]?CART[editKey].option_ids||[]:[];const groups=x.options.map((g,gi)=>'<fieldset><legend>'+esc(nm(g))+(g.required?' (مطلوب)':'')+'</legend>'+g.values.map(v=>'<label class="opt-choice"><input type="'+(g.kind==='variant'?'radio':'checkbox')+'" name="og'+gi+'" data-group="'+gi+'" value="'+v.id+'" '+(prior.includes(+v.id)?'checked':'')+'><span>'+esc(nm(v))+'</span><small>'+(v.price_delta>0?'+':'')+esc(v.price_delta)+' ج</small></label>').join('')+'</fieldset>').join('');d.innerHTML='<div class="opt-sheet"><button class="opt-close" onclick="optClose()" aria-label="إغلاق">✕</button><h3>'+esc(nm(x))+'</h3><p>اختار الخصائص والقيم المناسبة للصنف</p>'+groups+'<div class="opt-price" aria-live="polite">السعر بعد الاختيارات: <b id="opt-total">'+esc(money(+x.price))+'</b> ج</div><div class="row"><button class="full" onclick="optAdd('+id+')">'+(editKey?'حفظ التعديل':'إضافة للسلة')+'</button></div></div>';const updateOptTotal=()=>{const chosen=[...d.querySelectorAll('input[data-group]:checked')];const delta=chosen.reduce((sum,el)=>{const g=x.options[+el.dataset.group],v=g&&g.values.find(z=>+z.id===+el.value);return sum+(v?(+v.price_delta||0):0)},0);const total=d.querySelector('#opt-total');if(total)total.textContent=money(+x.price+delta)};d.addEventListener('change',e=>{if(e.target.matches('input[data-group]'))updateOptTotal()});d.addEventListener('click',e=>{if(e.target===d)optClose()});document.body.appendChild(d);updateOptTotal();d.querySelector('.opt-close').focus()};
window.optClose=()=>{const d=$('opt-modal');if(d)d.remove();OPT_EDIT_KEY=null};
window.optAdd=id=>{const x=findMenuItem(id),d=$('opt-modal');if(!x||!d)return;const ids=[],selected=[];for(let gi=0;gi<x.options.length;gi++){const g=x.options[gi],chosen=[...d.querySelectorAll('input[data-group="'+gi+'"]:checked')];if(g.required&&!chosen.length){alert('اختار '+nm(g)+' الأول');return}if(g.kind==='variant'&&chosen.length>1){alert('اختار قيمة واحدة من '+nm(g));return}for(const el of chosen){const v=g.values.find(z=>+z.id===+el.value);if(v){ids.push(+v.id);selected.push({id:+v.id,group_name:nm(g),kind:g.kind,name:nm(v),price_delta:+v.price_delta})}}}const unit=money(+x.price+selected.reduce((a,v)=>a+v.price_delta,0));if(unit<=0){alert('السعر بعد الاختيارات غير صالح');return}const editKey=OPT_EDIT_KEY,old=editKey?CART[editKey]:null,key=ids.length?String(id)+'|'+ids.slice().sort((a,b)=>a-b).join(','):String(id),targetExisting=key===editKey?0:((CART[key]||{}).q||0),nextQty=Math.min(50,(old?old.q:1)+targetExisting);if(editKey)delete CART[editKey];CART[key]={item_id:+id,name:nm(x),p:unit,q:nextQty,option_ids:ids,options:selected};OPT_EDIT_KEY=null;const modal=$('opt-modal');if(modal)modal.remove();cartRefresh(id)};
window.cq=(id,d)=>{const x=findMenuItem(id);if(!x)return;if(d>0&&x.options&&x.options.length)return chooseItem(id);const keys=Object.keys(CART).filter(k=>+CART[k].item_id===+id);if(d>0){const key=String(id),q=Math.min(50,((CART[key]||{q:0}).q)+1);CART[key]={item_id:+id,name:nm(x),p:x.price,q,option_ids:[],options:[]}}else if(keys.length){const key=keys[keys.length-1];CART[key].q=Math.max(0,CART[key].q-1);if(!CART[key].q)delete CART[key]}cartRefresh(id)};
async function menu(){
 clearTimeout(MENU_TIMER);MENU_Q='';MENU_CAT=0;MENU_PAGE_INDEX=0;MENU_TOTAL=0;MENU_REQUEST_ID++;MENU_LOADING=false;MENU_ITEM_CACHE={};
 try{const [d,pf]=await Promise.all([apiGate('/shops/'+SID+'/menu?limit='+MENU_PAGE+'&offset=0'),apiGate('/shops/'+SID+'/profile').catch(()=>null)]);
 window.MENU=d;MENU_ITEM_CACHE={};(d.items||[]).forEach(x=>MENU_ITEM_CACHE[+x.id]=x);MENU_TOTAL=+d.total_items||0;MENU_OFFSET=(d.items||[]).length;MENU_HAS_MORE=!!d.has_more||MENU_OFFSET<MENU_TOTAL;MENU_CAT=0;MENU_Q='';
 window.MENU_CAN=d.order_enabled&&d.shop&&d.shop.is_open&&!!T;if(!d.enabled||!d.shop){m.innerHTML='<div class="card"><p class="e">المحل غير متاح.</p></div>';return}
 const s=d.shop;SNAME=nm(s)||'';reconcileCart();const can=d.order_enabled&&s.is_open&&!!T,pi=pf||{},ic=tyIcon(SHT[SID]||s.type_id)||pi.type_icon||'🛍️';SHT[SID]=SHT[SID]||s.type_id;
 m.innerHTML=`<button class="line" onclick="sback()">‹ كل المحلات</button><div class="hero"><div class="cv big">${cvTag(SID,pi.cover_file_id,ic,true)}</div><div class="lgw big">${lgTag(SID,pi.logo_file_id,ic,true)}</div></div><div class="ht"><h2>${esc(nm(s))}</h2><small>${esc(s.type_name)}${pi.region_name?' · '+esc(pi.region_name):''}${pi.address?' — '+esc(pi.address):''}</small><p>${badge(s.is_open)}${s.is_open?'':' <small>الأصناف للتصفح فقط</small>'}</p></div>`
  +(msg?`<p class="${isErr?'e':'okm'}" role="status">${msg}</p>`:'')
  +(d.items.length?'<div id="menu-products"><div id="menu-tools-host"></div><div id="menu-results"></div></div>':'<div class="card"><small>لا توجد أصناف متاحة الآن.</small></div>')
  +(can&&d.items.length?`<div class="card"><b>سلة الطلب: <span id="ct">0 ج</span></b><div id="cart-lines"></div><br><small>ثمن الأصناف بتدفعه للمندوب أو المحل عند الاستلام؛ لاقينو مبتحصّلش مدفوعات. أجرة التوصيل بيقترحها المندوب وانت توافق.</small><input id="da" maxlength="300" placeholder="عنوان التسليم" aria-label="عنوان التسليم"><input id="dn" maxlength="300" placeholder="ملاحظة (اختياري)" aria-label="ملاحظة"><button class="full" id="ob" disabled onclick="ord()">اطلب من المحل</button></div>`:'')
  +(!T&&s.is_open&&d.order_enabled?'<div class="card"><small>سجّل الدخول من <a href="/?account=1&next=%2Fshops.html">حسابي</a> عشان تطلب.</small></div>':'');drawMenu();cartRefresh();
}catch(e){m.innerHTML=`<div class="card"><button class="line" onclick="sback()">‹ رجوع</button><p class="e">${esc(e&&e.message?e.message:e)}</p></div>`}}
window.ord=async()=>{if(BUSY||!Object.keys(CART).length)return;
 // تحقق محلي من عنوان التسليم: قبل كده كان السيرفر هو اللي يرفض، فالصفحة
 // كلها كانت تتعاد رسمها والسلة ترجع من جديد.
 const daEl=$('da');
 let err=$('ord-err');
 if(!err&&daEl&&daEl.parentNode){err=document.createElement('p');err.id='ord-err';err.className='e';err.setAttribute('role','alert');daEl.parentNode.insertBefore(err,daEl.nextSibling);}
 if(daEl&&daEl.value.trim().length<3){if(err)err.textContent='اكتب عنوان التسليم الأول (الشارع والعمارة على الأقل).';daEl.focus();return;}
 if(err)err.textContent='';
 BUSY=1;const b=$('ob');if(b)b.disabled=true;
 try{KEY=KEY||(typeof crypto!='undefined'&&crypto.randomUUID?crypto.randomUUID():Date.now()+'-'+Math.random());
 const r=await api('/shops/'+SID+'/order',{request_key:KEY,items:Object.values(CART).map(x=>({item_id:+x.item_id,qty:x.q,option_ids:x.option_ids||[]})),dropoff_text:$('da').value,note:$('dn').value});
 CART={};LaqCart.clearShop(SID);KEY='';m.innerHTML=`<div class="card"><b class="okm">تم إرسال طلبك ✓</b><p>رقم الطلب #${esc(r.id)} — رمز التسليم: <b>${esc(r.delivery_code)}</b></p><small>جاري تحويلك لمتابعة طلبك… المندوب هيقترح أجرة التوصيل وانت توافق من <a href="/#orders">طلباتي ← التوصيل</a>.</small></div><button class="line" onclick="sback()">‹ كل المحلات</button>`;setTimeout(()=>{location.href='/#orders'},1200)}  /* م84: تحويل تلقائي لمتابعة الطلب */
 catch(e){msg=esc(e&&e.message?e.message:e);isErr=1;const da=$('da')?$('da').value:'',dn=$('dn')?$('dn').value:'',c=CART;await menu();CART=c;Object.values(c).forEach(x=>{const q=$('q'+x.item_id);if(q)q.textContent=cartQty(x.item_id)});if($('da')){$('da').value=da;$('dn').value=dn;$('ct').textContent=total()+' ج';$('ob').disabled=!Object.keys(c).length}msg='';isErr=0}
 BUSY=0};
addEventListener('hashchange',()=>{const k=+(location.hash.match(/^#s(\d{1,9})$/)||[])[1]||0;if(k!=SID){SID=k;CART=k?LaqCart.shopLines(k):{};SNAME='';SID?menu():list()}});
SID?menu():list();
// Generic fake-DOM harness: runs a static page's real <script> in node against a live server. NOT a browser (no layout/CSS/real clicks).
// usage: node test_ui_page_harness.js <page> <base> <token> '<steps json>'   step: {js, prompt, confirm, snap}
const fs=require('fs'),vm=require('vm'),path=require('path');
const [,, page, base, token, stepsJson]=process.argv;
const html=require('./pagesrc').pageText(page);
const code=[...html.matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m=>m[1]).join('\n;\n');
// عناصر مبنية بـcreateElement (زي رسالة رفض المنطقة في index.js) — الحد اللي التستات بتستخدمه بس.
const mkEl=t=>({tagName:String(t).toUpperCase(),className:'',type:'',style:{},dataset:{},textContent:'',innerHTML:'',children:[],setAttribute(){},getAttribute(){return null},addEventListener(){},remove(){},appendChild(c){this.children.push(c);this.textContent=(this.textContent||'')+(c&&c.textContent||'');return c},append(...cs){cs.forEach(c=>this.appendChild(c))},querySelector:()=>null,querySelectorAll:()=>[]});
const els={};const el=i=>els[i]||(els[i]={value:'',innerHTML:'',textContent:'',hidden:false,className:'',checked:false,files:[],options:[],dataset:{},style:{},querySelectorAll:()=>[],addEventListener(){},scrollIntoView(){},setAttribute(){},getAttribute(){return null},closest(){return null},querySelector(){return null},insertAdjacentHTML(){},appendChild(c){(this.children=this.children||[]).push(c);this.textContent=(this.textContent||'')+(c&&c.textContent||'');return c},remove(){}});
let inflight=0;let promptAns=null,confirmAns=true;const alerts=[],errs=[];
const store=t=>({getItem:k=>(k==='t'||k==='at')?(token||null):(k==='rg'?'3':null),setItem(){},removeItem(){}});
const ctx={document:{hidden:false,activeElement:{tagName:'BODY'},querySelectorAll:()=>[],getElementById:el,createElement:mkEl,body:{},addEventListener(){},querySelector:()=>el('q')},localStorage:store(),sessionStorage:store(),
 fetch:(u,o)=>{inflight++;return fetch(base+u,o).finally(()=>{inflight--})},alert:x=>alerts.push(String(x)),confirm:()=>confirmAns,prompt:()=>promptAns,console,Promise,JSON,Math,String,Date,Object,Array,parseFloat,setTimeout,clearTimeout,setInterval:()=>0,clearInterval:()=>{},Set,navigator:{},URL,URLSearchParams,location:{hash:'',pathname:'/',search:''},history:{replaceState(){},pushState(){}},MutationObserver:class{observe(){}disconnect(){}}};
ctx.addEventListener=()=>{};ctx.removeEventListener=()=>{};ctx.dispatchEvent=()=>true;ctx.window=ctx;vm.createContext(ctx);
if(/data-pd="shop"/.test(html)){ctx.document.currentScript={dataset:{pd:'shop'}};try{vm.runInContext(fs.readFileSync(path.join(__dirname,'static','pdelivery.js'),'utf8'),ctx)}catch(e){console.error('PDLOAD '+e)}ctx.document.currentScript=null}  // م82: المكتبة المشتركة لصفحة المحل
process.on('unhandledRejection',e=>errs.push(String(e)));
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
// استقرار الشبكة: بعد المهلة الثابتة ننتظر انتهاء كل fetch جارٍ (حتى 15ث) مع فترتين هدوء، فلا يعتمد الاختبار على سرعة العدّاء (CI أبطأ من الجهاز المحلي)
const settle=async()=>{for(let k=0;k<2;k++){const t=Date.now();while(inflight>0&&Date.now()-t<15000)await sleep(40);await sleep(150)}};
(async()=>{
 try{vm.runInContext(code,ctx)}catch(e){errs.push('LOAD '+e)}
 await sleep(500);await settle();const out={};
 for(const st of JSON.parse(stepsJson||'[]')){
  if(st.prompt!==undefined)promptAns=st.prompt; if(st.confirm!==undefined)confirmAns=st.confirm;
  if(st.js){try{await vm.runInContext(st.js,ctx)}catch(e){errs.push('JS '+e)}}
  await sleep(st.wait||600);await settle();
  if(st.snap)out[st.snap+(st.as?'':'')]=el(st.snap).innerHTML||el(st.snap).textContent;if(st.snap==='m')out.m=(out.m||'')+Object.keys(els).filter(k=>/^c_/.test(k)).map(k=>els[k].innerHTML).join('');  // لوحة المندوب أقسام c_* داخل m
 }
 out.alerts=alerts;out.errs=errs;out.diagnostics=ctx.__laqinoHomeDiagnostics||[];out.promo=el('homePromoTrack').innerHTML;out.tiles=el('homeTiles').innerHTML;out.services=el('homeServices').innerHTML;out.panels=el('homePanels').innerHTML;out.account=el('homeAccount').innerHTML;console.log(JSON.stringify(out));
})();

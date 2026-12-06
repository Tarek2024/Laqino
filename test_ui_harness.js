// Runs static/courier.html's real script in node against the live test server. Fake DOM only: this is NOT a browser render.
const fs=require('fs'),vm=require('vm');
const [,, base, token, scenario]=process.argv;
const html=require('./pagesrc').pageText('courier');
const code=html.match(/<script>([\s\S]*?)<\/script>/)[1];
const els={m:{innerHTML:''},ta:{value:''},tr:{value:''},tn:{value:''}};
const alerts=[];let confirmAns=true;
const ctx={document:{hidden:false,activeElement:{tagName:'BODY'},querySelectorAll:()=>[],getElementById:i=>els[i]||(els[i]={value:'',innerHTML:''})},localStorage:{getItem:()=>token||null},
 fetch:(u,o)=>fetch(base+u,o),alert:x=>alerts.push(x),confirm:()=>confirmAns,console,Promise,JSON,Math,String,parseFloat,Date,Set,navigator:{},setInterval:()=>0,setTimeout,clearTimeout};
vm.createContext(ctx);
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{
 vm.runInContext(code+';this.__f={acc,adv,rel,topup,load,cacc,crej,cfare,cctr,cpick,cadv,chov,crel}  // + دوال طلبات السلة (cart.py) عشان اختبار صفحة المندوب يغطيها',ctx);await sleep(400);
 const out={};const html0=()=>els.m.innerHTML+Object.keys(els).filter(k=>/^c_/.test(k)).map(k=>els[k].innerHTML).join('');  // اللوحة أقسام (c_*) داخل m: اللقطة تجمعها
 const steps=JSON.parse(scenario||'[]');
 for(const st of steps){
  if(st.set)for(const k in st.set){if(!new RegExp('id="'+k+'"').test(html0()))throw new Error('no such element in the page: '+k);(els[k]=els[k]||{value:'',innerHTML:''}).value=st.set[k]}  // حقل مش موجود في الصفحة = فشل واضح بدل عنصر وهمي
  if(st.confirm!==undefined)confirmAns=st.confirm;
  if(st.call)await ctx.__f[st.call](...(st.args||[]));
  await sleep(500);
  if(st.snap)out[st.snap]=html0();
 }
 out.alerts=alerts;out.final=html0();
 console.log(JSON.stringify(out));
})();

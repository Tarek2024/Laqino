import os as _o, sys as _s, subprocess, tempfile, json
_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
# قرار المالك (12 ديسمبر 2026): رف «إعلانات مميزة» في صفحة السوق لازم يتوصل.
# الفحص ده بيشغّل static/js/market.js الحقيقي في node على DOM وهمي وشبكة وهمية،
# وبيتأكد إن الرف بينادي /api/listings?...&featured=1 مرة واحدة بس لكل عرض للصفحة،
# وإن «عرض المزيد» ما بيناديش الرف تاني.

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

js = open(_o.path.join(_R, "static", "js", "market.js"), encoding="utf-8").read()
ok("market.js بيستدعي الرف", "loadFeatured();" in js)
ok("الرف متعرّف في market.js", "function loadFeatured()" in js)

NODE = r'''
const fs = require("fs"), vm = require("vm");
const src = fs.readFileSync(process.argv[2], "utf8");
const calls = [], REG = {}, created = [];
const mk = (tag) => ({tag, attrs:{}, children:[], style:{}, listeners:{}, value:"", textContent:"",
  setAttribute(k,v){ this.attrs[k]=v; if(k==="id") REG[v]=this; },
  getAttribute(k){ return this.attrs[k]; },
  appendChild(c){ this.children.push(c); return c; },
  insertBefore(c){ this.children.unshift(c); return c; },
  removeChild(c){ this.children=this.children.filter(x=>x!==c); },
  addEventListener(k,f){ (this.listeners[k]=this.listeners[k]||[]).push(f); },
  removeEventListener(){}, focus(){}, scrollIntoView(){}, click(){},
  classList:{add(){},remove(){}}, remove(){}, contains(){return false}, querySelector(){return null}});
const PRE = ["app","grid","foot","filters","q","cat","reg","cond","sort","min","max","mychats","myfav"];
const document = {
  // الـid الغير موجود بيرجع null (زي المتصفح) — عشان فحص $("feat") يفضل صح، فمفيش إنشاء تلقائي.
  getElementById(id){ if(!REG[id] && PRE.indexOf(id) >= 0){ const e=mk("div"); e.attrs.id=id; REG[id]=e; } return REG[id] || null; },
  createElement(tag){ const e=mk(tag); created.push(e); return e; },
  createTextNode(t){ return {tag:"#text", textContent:t}; },
  querySelector(){ return null; }, addEventListener(){}, removeEventListener(){},
  body: mk("body"), hidden:false, activeElement:null, title:"" };
const now = Math.floor(Date.now()/1000);
const listings = (n) => Array.from({length:n}, (_,i)=>({id:1000+i, title:"إعلان "+i, price:100, images:[], created_at:now, seller:"بائع", closed_kind:null, featured:false}));
// جسم الرد في الـAPI: مصفوفة النتايج نفسها، والعدد الكلي في هيدر X-Total-Count.
function respond(url){
  if (url.indexOf("featured=1") >= 0) return {body:[{id:7, title:"مميز", price:500, images:[], created_at:now, featured:true}], total:"1"};
  if (url.indexOf("/api/listings?") === 0) return {body:listings(20), total:"40"};
  return {body:[], total:"0"};
}
const fetch = (url) => { calls.push(String(url)); const d = respond(String(url));
  return Promise.resolve({ok:true, headers:{get:(k)=>(String(k).toLowerCase()==="x-total-count"?d.total:null)}, json:()=>Promise.resolve(d.body)}); };
const store = {};
const ctx = { document,
  window:{addEventListener(){}, removeEventListener(){}, scrollTo(){}},
  location:{hash:"", pathname:"/market.html", search:""},
  localStorage:{getItem:k=>(k in store?store[k]:null), setItem:(k,v)=>{store[k]=String(v)}, removeItem:k=>{delete store[k]}},
  fetch, console, setTimeout, clearTimeout, setInterval:()=>0, clearInterval:()=>{},
  fmtPrice:(v)=>String(v)+" ج.م", encodeURIComponent, atob:(s)=>Buffer.from(s,"base64").toString("binary") };
ctx.globalThis = ctx; ctx.self = ctx;
vm.createContext(ctx);
vm.runInContext(src, ctx, {filename:"market.js"});
const wait = (ms) => new Promise(r=>setTimeout(r,ms));
(async () => {
  await wait(150);
  const feat = () => calls.filter(u => u.indexOf("featured=1") >= 0);
  const out = {load_calls: feat().length, url: feat()[0] || "",
    feat_sections: created.filter(e => e.attrs && e.attrs.id === "feat").length,
    grid_cards: REG["grid"] ? REG["grid"].children.length : -1,
    has_more: !!REG["more"]};
  if (REG["more"]) { (REG["more"].listeners.click || []).forEach(f => f()); }
  await wait(150);
  out.more_calls = feat().length;
  out.grid_after_more = REG["grid"] ? REG["grid"].children.length : -1;
  out.rail_cards = 0;
  const sec = created.filter(e => e.attrs && e.attrs.id === "feat")[0];
  if (sec) sec.children.forEach(c => { if (c.attrs && c.attrs.class === "feat-row") out.rail_cards = c.children.length; });
  process.stdout.write(JSON.stringify(out));
})();
'''

tf = _o.path.join(tempfile.mkdtemp(prefix="laqino-feat-rail-"), "harness.js")
open(tf, "w", encoding="utf-8").write(NODE)
r = subprocess.run(["node", tf, _o.path.join(_R, "static", "js", "market.js")],
                   capture_output=True, text=True, timeout=120)
ok("node شغّل market.js على DOM وهمي", r.returncode == 0)
if r.returncode != 0:
    print(r.stdout[-2000:]); print(r.stderr[-2000:])
    raise SystemExit(1)
res = json.loads(r.stdout.strip())
print("DEBUG " + json.dumps(res, ensure_ascii=False))
ok("الرف بينادي featured=1 مرة واحدة بس بعد تحميل الصفحة", res["load_calls"] == 1)
ok("الطلب رايح على /api/listings بـ featured=1 وoffset=0", res["url"].startswith("/api/listings?") and "featured=1" in res["url"] and "offset=0" in res["url"])
ok("قسم «إعلانات مميزة» اتعمل مرة واحدة بس", res["feat_sections"] == 1)
ok("الرف فيه كارت واحد لكل إعلان مميز رجع من السيرفر", res["rail_cards"] == 1)
ok("شبكة الكروت الفردية فضلت شغالة (20 كارت)", res["grid_cards"] == 20)
ok("«عرض المزيد» موجود مع نتايج أكتر من صفحة", res["has_more"] is True)
ok("«عرض المزيد» ما بيناديش الرف تاني", res["more_calls"] == 1)
ok("«عرض المزيد» كمّل الشبكة (40 كارت)", res["grid_after_more"] == 40)
print("ALL PASSED")

# خروج صريح بعد الطباعة (نفس نمط باقي الفحوص): خيوط السيرفر لو اشتغلت بتكتب على stderr وقت الإنهاء.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)

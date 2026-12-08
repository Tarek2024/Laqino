import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# نص زرار إعلان الرئيسية (cta_label): عمود اختياري + API + الويب + الأدمن.
# فاضي = التطبيق والويب بيحسبوا النص من الوجهة؛ مليان = نص المالك زي ما هو.
import os, json, threading, urllib.request, urllib.error, tempfile, time
_TMP = tempfile.mkdtemp(prefix="laqino-campaign-cta-")
os.environ["LAQINO_DB"] = os.path.join(_TMP, "test.db")
os.environ["LAQINO_UPLOADS"] = os.path.join(_TMP, "uploads")
os.environ["LAQINO_WA_VERIFY"] = "0"
os.makedirs(os.environ["LAQINO_UPLOADS"])
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(_TMP)), "ISOLATION BROKEN: refusing to run"
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
time.sleep(.2)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
def call(method, path, data=None, token=None):
    req = urllib.request.Request(BASE + "/api" + path, json.dumps(data).encode() if data is not None else None,
        {"Content-Type":"application/json", **({"Authorization":"Bearer "+token} if token else {})}, method=method)
    try:
        with urllib.request.urlopen(req) as r: return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def ok(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond: raise SystemExit(1)

admin = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ok("عمود cta_label موجود في الجدول", "cta_label" in [r[1] for r in __import__("sqlite3").connect(server.DB).execute("PRAGMA table_info(home_campaigns)").fetchall()])

st, created = call("POST", "/admin/home-campaigns", {"title": "إعلان بنص زرار", "description": "وصف",
    "destination_type": "shops", "destination_value": "", "sort_order": 1, "is_active": True,
    "cta_label": "اطلب من هنا"}, admin)
ok("إنشاء إعلان بنص زرار (201)", st == 201 and created.get("id"))
cid = created["id"]

pub = call("GET", "/home-campaigns")[1]
row = next((x for x in pub if x["id"] == cid), None)
ok("الـAPI العام بيرجّع cta_label زي ما اتكتب", row is not None and row.get("cta_label") == "اطلب من هنا")
ok("الـAPI العام بيرجّع الحقل حتى لو فاضي", all("cta_label" in x for x in pub))

st2, err = call("POST", "/admin/home-campaigns", {"title": "إعلان طويل", "destination_type": "shops",
    "sort_order": 2, "is_active": True, "cta_label": "ا" * 41}, admin)
ok("نص أطول من 40 حرف بيترفض برسالة", st2 == 400 and "40" in str(err.get("error", "")))
st3, _ = call("POST", "/admin/home-campaigns", {"title": "إعلان حد 40", "destination_type": "shops",
    "sort_order": 3, "is_active": True, "cta_label": "ا" * 40}, admin)
ok("40 حرف بالظبط مقبول", st3 == 201)

st4, _ = call("POST", "/admin/home-campaigns/%d" % cid, {"title": "إعلان بنص زرار", "destination_type": "shops",
    "sort_order": 1, "is_active": True, "cta_label": "   "}, admin)
pub2 = call("GET", "/home-campaigns")[1]
row2 = next((x for x in pub2 if x["id"] == cid), None)
ok("مسافات بس بتتخزن فاضية (النص المحسوب)", st4 == 200 and row2.get("cta_label") == "")

adm = call("GET", "/admin/home-campaigns", None, admin)[1]
ok("لوحة الإدارة بتشوف الحقل", all("cta_label" in x for x in adm))

idx = open("static/js/index.js", encoding="utf-8").read()
admj = open("static/js/admin.js", encoding="utf-8").read()
srvsrc = open("server.py", encoding="utf-8").read()
ok("الويب: adCta بتاخد نص المالك الأول", "const adCta=(h,label)=>{const own=String(label||'').trim();if(own)return own;" in idx and "adCta(a.href,a.cta_label)" in idx)
ok("الأدمن: خانة نص الزرار + بتتبعت في الحفظ", 'id="hc-cta"' in admj and "cta_label:ctaLabel" in admj)
ok("الأدمن: المعاينة بتعرض النص المكتوب فورًا", "esc(cta||hcAdCta(href))" in admj)
ok("السيرفر: العمود في الإنشاء والتعديل", "INSERT INTO home_campaigns(title,description,cta_label," in srvsrc and "UPDATE home_campaigns SET title=?,description=?,cta_label=?" in srvsrc)
print("ALL CAMPAIGN CTA LABEL CHECKS PASSED")

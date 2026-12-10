import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""(بند ٤ من عيوب A-to-Z): مندوب اترفض لأن رصيده قليل مايتقفلش عليه الطلب للأبد.
لما أول أجرة (draft) تترفض بسبب الرصيد، الطلب بيتحرر ويرجع للبحث — والسيرفر مايسجلش صف rejected،
فأول ما المندوب يشحن الرصيد الطلب يظهر له تاني من غير أي تدخل. الحدث نفسه يفضل في audit_log."""
import os,sys,json,sqlite3,tempfile,threading,time,urllib.request,urllib.error
DB=tempfile.mktemp(suffix=".db")
os.environ["LAQINO_DB"]=DB; os.environ["LAQINO_UPLOADS"]=tempfile.mkdtemp(prefix="balrel-"); os.environ["LAQINO_WA_VERIFY"]="0"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000","AdminPass123")
srv=ThreadingHTTPServer(("127.0.0.1",0),server.H); threading.Thread(target=srv.serve_forever,daemon=True).start()
base="http://127.0.0.1:%d/api"%srv.server_address[1]
F=[]
def call(m,p,d=None,t=None):
    r=urllib.request.Request(base+p,json.dumps(d).encode() if d is not None else None,{"Content-Type":"application/json",**({"Authorization":"Bearer "+t} if t else {})},method=m)
    try:
        with urllib.request.urlopen(r,timeout=10) as x: return x.status,json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n,c,note=""):
    print(("PASS " if c else "FAIL ")+n+((" :: "+str(note)) if note and not c else ""),flush=True)
    if not c: F.append(n)
def sql(q,*a):
    c=sqlite3.connect(DB); r=c.execute(q,a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST","/register",{"phone":ph,"name":"u"+ph[-3:],"password":"password1"})
    t=call("POST","/login",{"phone":ph,"password":"password1"})[1]["token"]
    call("POST","/me/region",{"region_id":3},t)
    return t
at=call("POST","/login",{"phone":"01000000000","password":"AdminPass123"})[1]["token"]
call("POST","/admin/region-fees",{"region_id":3,"fee":40},at)
call("POST","/admin/settings",{"commission_type":"percent","commission_value":10},at)  # نسبة: بلا أجرة = عمولة 0 فالقبول يعدي

cust=user("01077770000")
CT=user("01011110000"); ci=call("GET","/me",None,CT)[1]["id"]
apply_docs(call, CT); call("POST","/admin/couriers/%d/review"%ci,{"status":"approved"},at); call("POST","/courier/heartbeat",{"resume":True},CT)
ok("المندوب رصيده صفر فعلًا", sql("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?",ci)[0][0]==0)

oid=call("POST","/delivery/orders",{"region_id":3,"pickup_text":"aaa","dropoff_text":"bbb"},cust)[1]["id"]
def _av():
    st, b = call("GET","/courier/available",None,CT)
    if not isinstance(b, list):
        print("AVAIL_DEBUG", st, str(b)[:200], flush=True); return []
    return b
def avail(): return [x["id"] for x in _av()]
ok("الطلب ظاهر للمندوب (عمولة الأجرة المجهولة = 0)", oid in avail())
s,_=call("POST","/courier/orders/%d/accept"%oid,{},CT); ok("القبول نجح", s==200, s)
s,r=call("POST","/courier/orders/%d/fare"%oid,{"fee":100},CT)  # عمولة 10 ج والرصيد صفر
ok("الأجرة اترفضت 402 بسبب الرصيد", s==402, (s,r))
ok("الرد بيقول إن الطلب اتحرر", bool((r or {}).get("released")), r)
st=sql("SELECT status,courier_id,fare_status FROM delivery_orders WHERE id=?",oid)[0]
ok("الطلب رجع searching ومش مسند", st[0]=="searching" and st[1] is None, st)

# جوهر الإصلاح: مفيش صف rejected اتكتب للمندوب على الطلب ده
ok("مفيش صف rejected للمندوب على الطلب (ده اللي كان بيقفله للأبد)",
   sql("SELECT COUNT(*) FROM order_offers WHERE order_id=? AND courier_id=? AND status='rejected'",oid,ci)[0][0]==0)
ok("الحدث لسه متسجل في audit_log", sql("SELECT COUNT(*) FROM audit_log WHERE action='order.fare_refused_balance' AND actor_id=? AND target=?",ci,str(oid))[0][0]>=1)
# الطلب بعد التحرير عمولته صفر (مفيش أجرة)، فقايمة المرشحين بتسيبه يظهر للمندوب المفلس — ده سلوك قايمة
# المرشحين الموجود أصلًا (بتحسب عمولة الطلب الحالية). المهم إنه مش متقفل عليه، وإن أول ما يشحن يعدي.
ok("الطلب مش متقفل عليه: لسه بيظهر له في القايمة بعد التحرير", oid in avail())

# شحن الرصيد (طلب شحن + اعتماد أدمن) — الطلب يرجع يظهر له تلقائيًا
call("POST","/courier/topups",{"amount":300,"transfer_ref":"REFBAL1"},CT)
tp=call("GET","/admin/topups",None,at)[1][0]
ok("اعتماد الشحن 200", call("POST","/admin/topups/%d/review"%tp["id"],{"status":"approved"},at)[0]==200)
ok("بعد الشحن الطلب ظهر له تاني", oid in avail())
s,_=call("POST","/courier/orders/%d/accept"%oid,{},CT); ok("وبيقدر يقبله تاني", s==200, s)
s,r=call("POST","/courier/orders/%d/fare"%oid,{"fee":100},CT); ok("وبيقدر يبعت الأجرة بعد الشحن", s==200, (s,r))

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)

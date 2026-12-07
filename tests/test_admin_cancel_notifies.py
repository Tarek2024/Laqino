import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""إلغاء الأدمن لطلب توصيل لازم يوصل للعميل وللمندوب (7 ديسمبر 2026).

العيب: POST /api/admin/orders/{id}/cancel كان بيغيّر الحالة ويسجّل audit ويعكس العمولة، وبس.
العميل والمندوب ما حدش بيتبعتلهم push، والإشعار اللي بيطلع من الـtrigger نصه عام («تم إلغاء طلب التوصيل»)
ومش بيقول إنه إلغاء إداري ولا السبب — بينما مسار السلة (cart.py) بيعمل _note بالسبب + _push للاتنين.
الاختبار: صف طلب مسند لمندوب → إلغاء أدمن بجسم فيه reason → لازم (1) إشعار للعميل و(2) إشعار للمندوب
فيهم السبب، و(3) نداء push للاتنين بعد الحفظ.
"""
import os, json, tempfile, threading, sqlite3, time, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-admcancel-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN"
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None

def db():
    cn = sqlite3.connect(os.environ["LAQINO_DB"]); cn.isolation_level = None; cn.row_factory = sqlite3.Row; return cn

# --- مستخدمون: عميل ومنوب بالـAPI ثم تعديل الدور والاعتماد مباشرة (الدور courier مرفوض من مسار الأدمن عمدًا) ---
st, r = call("POST", "/register", {"phone": "01111111111", "name": "عميل فحص", "password": "password1"})
assert st in (200, 201), (st, r)
st, r = call("POST", "/register", {"phone": "01222222222", "name": "مندوب فحص", "password": "password1"})
assert st in (200, 201), (st, r)
cn = db()
cust = cn.execute("SELECT id FROM users WHERE phone='01111111111'").fetchone()["id"]
cour = cn.execute("SELECT id FROM users WHERE phone='01222222222'").fetchone()["id"]
cn.execute("UPDATE users SET role='courier' WHERE id=?", (cour,))
reg = cn.execute("SELECT id FROM regions LIMIT 1").fetchone()
if not reg:
    cn.execute("INSERT INTO regions(name_ar,is_active) VALUES('منطقة فحص',1)"); reg = cn.execute("SELECT id FROM regions LIMIT 1").fetchone()
rid = reg["id"]
cn.execute("INSERT OR REPLACE INTO couriers(user_id,status,region_id,vehicle_type,is_available,last_seen,created_at) VALUES(?,?,?,?,?,?,?)", (cour, "approved", rid, "motorcycle", 1, int(time.time()), int(time.time())))
now = int(time.time())
cn.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,courier_id,status,commission,created_at,updated_at,vehicle_type,search_started_at,fare_status) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",
           (cust, rid, "من الصيدلية", "عنوان العميل", 25.0, cour, "assigned", 5.0, now, now, "motorcycle", now, "approved"))
oid = cn.execute("SELECT last_insert_rowid() AS i").fetchone()["i"]
cn.execute("DELETE FROM notifications WHERE user_id IN (?,?)", (cust, cour))
cn.close()

# --- مراقبة الـpush: نستبدل الدالة اللي بتوصل للأجهزة ---
pushes = []
server._user_event_push = lambda uid, kind, target="/", oid=None, oid_kind=None: pushes.append((uid, kind, target, oid, oid_kind))

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
st, r = call("POST", "/admin/orders/%d/cancel" % oid, {"reason": "الصيدلية قافلة النهاردة"}, at)
print("رد الإلغاء:", st, r)
assert st == 200, (st, r)

cn = db()
rows = [dict(x) for x in cn.execute("SELECT user_id,kind,title,body,link,ref_type,ref_id FROM notifications WHERE ref_type IN ('order','courier_order') AND ref_id=? ORDER BY id", (oid,))]
print("إشعارات الطلب بعد الإلغاء:")
for x in rows: print("   ", x)
print("نداءات push:", pushes)
cn.close()

cust_rows = [x for x in rows if x["user_id"] == cust]
cour_rows = [x for x in rows if x["user_id"] == cour]
fails = []
if not cust_rows: fails.append("مفيش إشعار للعميل")
if not cour_rows: fails.append("مفيش إشعار للمندوب")
if not any("الإدارة" in (x["title"] or "") or "إداري" in (x["title"] or "") for x in rows):
    fails.append("الإشعار مش بيقول إنه إلغاء إداري")
if not any("الصيدلية قافلة" in ((x["body"] or "") + (x["title"] or "")) for x in rows):
    fails.append("السبب اللي الأدمن كتبه مش واصل في أي إشعار")
pushed = {p[0] for p in pushes}
if cust not in pushed: fails.append("مفيش push للعميل")
if cour not in pushed: fails.append("مفيش push للمندوب")

print()
if fails:
    print("FAILS: " + " | ".join(fails))
    raise SystemExit(1)
print("ALL PASS — العميل والمندوب اتبعتلهم إشعار بالسبب وpush")

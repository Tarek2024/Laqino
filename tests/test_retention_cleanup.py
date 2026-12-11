import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""تنظيف البيانات القديمة حسب مدد الاحتفاظ في سياسة الخصوصية: بيمسح اللي لازم بس، ومقفول افتراضيًا."""
import json, os, sqlite3, tempfile, threading, time, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, retention, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
testutil.seed_zones()
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8794), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8794"; DB = os.environ["LAQINO_DB"]; UP = os.environ["LAQINO_UPLOADS"]
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def q(sql, *a):
    c = sqlite3.connect(DB); c.execute("PRAGMA foreign_keys=ON"); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r


def reg(ph):
    call("POST", "/register", {"phone": ph, "name": "اسم" + ph[-2:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]


def blob(name):
    p = os.path.join(UP, name)
    open(p, "wb").write(b"x")
    return p


def new_file(owner, name, created):
    c = sqlite3.connect(DB); c.execute("PRAGMA foreign_keys=ON")
    fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (owner, name, "image/png", 1, created)).lastrowid
    c.commit(); c.close(); blob(name); return fid


now = int(time.time())
OLD = now - 400 * 86400        # أقدم من ١٢ شهرًا
OLD5 = now - 1900 * 86400      # أقدم من ٥ سنوات
OLD24 = now - 800 * 86400      # أقدم من ٢٤ شهرًا
NEW = now - 10 * 86400         # جديد
zone = q("SELECT id FROM regions LIMIT 1")[0][0]
cust_t, cust = reg("01055550001")
cour_t, cour = reg("01055550002")
cour2_t, cour2 = reg("01055550003")
idle_t, idle = reg("01055550004")
q("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,'approved',?,1,?)", cour, zone, OLD)
q("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,'approved',?,1,?)", idle, zone, OLD)
q("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,'suspended',?,0,?)", cour2, zone, OLD)
q("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at) VALUES(?,?,?,?,?,'approved',?)", cour2, "صيدلية", "pharmacy", zone, "شارع", OLD)

# --- صور الروشتات ---
old_rx_img1 = new_file(cust, "rx_old_1.png", OLD)
old_rx_img2 = new_file(cust, "rx_old_2.png", OLD)
old_rx_main = new_file(cust, "rx_old_main.png", OLD)
new_rx_img = new_file(cust, "rx_new.png", NEW)
q("INSERT INTO prescriptions(id,customer_id,region_id,file_id,note,status,created_at,kind) VALUES(7001,?,?,?,'ملاحظة','closed',?,'rx')", cust, zone, old_rx_main, OLD)
q("INSERT INTO rx_images(prescription_id,file_id,pos) VALUES(7001,?,0)", old_rx_img1)
q("INSERT INTO rx_images(prescription_id,file_id,pos) VALUES(7001,?,1)", old_rx_img2)
q("INSERT INTO prescriptions(id,customer_id,region_id,file_id,note,status,created_at,kind) VALUES(7002,?,?,?,'ملاحظة','forwarded',?,'rx')", cust, zone, new_rx_img, NEW)

# --- روشتة قديمة بس عليها نشاط جديد (رد صيدلية): صورتها تفضل، العبرة بآخر نشاط مش بالإنشاء ---
touched_img = new_file(cust, "rx_touched.png", OLD)
q("INSERT INTO prescriptions(id,customer_id,region_id,file_id,note,status,created_at,kind) VALUES(7003,?,?,?,'ملاحظة','closed',?,'rx')", cust, zone, touched_img, OLD)
q("INSERT INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at) VALUES(7003,?,'available',10,'رد',?)", cour2, NEW)

# --- بطاقات المناديب: معتمد ونشط تفضل، غير نشط أو موقوف تتمسح ---
keep_doc = new_file(cour, "courier_active.png", OLD)
drop_doc_idle = new_file(idle, "courier_idle.png", OLD)
drop_doc_susp = new_file(cour2, "courier_susp.png", OLD)
q("INSERT INTO courier_documents(courier_id,kind,file_id,created_at) VALUES(?,'id_front',?,?)", cour, keep_doc, OLD)
q("INSERT INTO courier_documents(courier_id,kind,file_id,created_at) VALUES(?,'id_front',?,?)", idle, drop_doc_idle, OLD)
q("INSERT INTO courier_documents(courier_id,kind,file_id,created_at) VALUES(?,'id_front',?,?)", cour2, drop_doc_susp, OLD)

# --- محادثات ---
cat = q("SELECT id FROM categories LIMIT 1")
if not cat:
    q("INSERT INTO categories(section,slug,name_ar,is_active) VALUES('souq','souq','سوق لاقينو',0)"); cat = q("SELECT id FROM categories LIMIT 1")
listing = q("INSERT INTO listings(user_id,category_id,region_id,title,status,created_at) VALUES(?,?,?,'إعلان','approved',?)", cust, cat[0][0], zone, OLD)
lid = sqlite3.connect(DB).execute("SELECT id FROM listings ORDER BY id DESC LIMIT 1").fetchone()[0]
q("INSERT INTO chat_threads(id,listing_id,buyer_id,seller_id,created_at,last_message_at) VALUES(8001,?,?,?,?,?)", lid, cust, cour, OLD, OLD)
q("INSERT INTO listings(user_id,category_id,region_id,title,status,created_at) VALUES(?,?,?,'إعلان 2','approved',?)", cust, cat[0][0], zone, NEW)
lid2 = sqlite3.connect(DB).execute("SELECT MAX(id) FROM listings").fetchone()[0]
q("INSERT INTO chat_threads(id,listing_id,buyer_id,seller_id,created_at,last_message_at) VALUES(8002,?,?,?,?,?)", lid2, cust, cour2, NEW, NEW)
chat_file = new_file(cust, "chat_old.png", OLD)
q("INSERT INTO chat_messages(thread_id,sender_id,body,created_at,file_id) VALUES(8001,?,'رسالة قديمة',?,?)", cust, OLD, chat_file)
q("INSERT INTO chat_messages(thread_id,sender_id,body,created_at) VALUES(8002,?,'رسالة جديدة',?)", cust, NEW)

# --- طلبات منتهية قديمة وجديدة + طلب مفتوح قديم ---
def order(oid, status, updated, courier_id=None):
    q("INSERT INTO delivery_orders(id,customer_id,region_id,pickup_text,dropoff_text,fee,status,courier_id,created_at,updated_at) VALUES(?,?,?,'أ','ب',10,?,?,?,?)",
      oid, cust, zone, status, courier_id, updated, updated)

order(9001, "completed", OLD5, cour)   # يتمسح
order(9002, "completed", NEW, cour)    # يفضل
order(9003, "searching", OLD5)         # مفتوح: يفضل مهما كان قديم
q("INSERT INTO ratings(order_id,customer_id,courier_id,stars,comment,created_at) VALUES(9001,?,?,5,'تمام',?)", cust, cour, OLD5)
q("INSERT INTO order_offers(order_id,courier_id,status,offered_at) VALUES(9001,?,'accepted',?)", cour, OLD5)

# --- محفظة ---
q("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,'commission',4.0,'order',9001,?)", cour, OLD5)
q("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,'commission',4.0,'order',9002,?)", cour, NEW)

# --- سجل الأمان ---
q("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", cust, "account.delete", "x", "{}", OLD24)
q("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", cust, "phone.verified", "y", "{}", NEW)

c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; c.execute("PRAGMA foreign_keys=ON")
p = retention.plan(c, now)
s = retention.summary(p)
ok("plan counts old prescription images only", s["prescription_images"] == 1 and s["prescription_image_files"] == 3)
ok("plan keeps an active approved courier's ID photo", s["courier_documents"] == 2)
ok("plan deletes only the stale chat thread", s["chat_threads"] == 1)
ok("plan deletes only finished orders older than five years", s["finished_orders"] == 1)
ok("plan never plans to delete wallet entries (the balance is computed from them)", s["wallet_entries"] == 0)
ok("plan deletes only audit rows older than 24 months", s["audit_rows"] == 1)
ok("a prescription touched in the last year keeps its image although it was created 400 days ago",
   q("SELECT file_id FROM prescriptions WHERE id=7003")[0][0] == touched_img and touched_img not in p["rx_images"]["files"])

os.environ.pop("LAQINO_RETENTION", None)
try:
    retention.apply(c, p, UP); refused = False
except RuntimeError:
    refused = True
ok("apply refuses while the flag is off", refused)
ok("nothing was deleted while the flag is off",
   q("SELECT COUNT(*) FROM rx_images")[0][0] == 2 and q("SELECT COUNT(*) FROM chat_threads")[0][0] == 2
   and q("SELECT COUNT(*) FROM delivery_orders")[0][0] == 3)

before_balance = server.wallet_free(c, cour)  # الرصيد قبل التنظيف
os.environ["LAQINO_RETENTION"] = "1"
done, paths = retention.apply(c, p, UP); c.commit(); retention.remove_paths(paths)
ok("apply deletes exactly the planned rows",
   done == {"prescription_images": 1, "courier_documents": 2, "chat_threads": 1,
            "finished_orders": 1, "wallet_entries": 0, "audit_rows": 1})
ok("old prescription images are gone, the new one stays",
   q("SELECT COUNT(*) FROM rx_images")[0][0] == 0 and q("SELECT file_id FROM prescriptions WHERE id=7002")[0][0] == new_rx_img
   and q("SELECT file_id FROM prescriptions WHERE id=7001")[0][0] is None)
ok("inactive couriers' ID photos deleted, the active courier's kept",
   q("SELECT COUNT(*) FROM courier_documents")[0][0] == 1 and q("SELECT courier_id FROM courier_documents")[0][0] == cour)
ok("stale chat thread and its messages deleted, the fresh one kept",
   q("SELECT COUNT(*) FROM chat_threads")[0][0] == 1 and q("SELECT COUNT(*) FROM chat_messages WHERE thread_id=8001")[0][0] == 0
   and q("SELECT COUNT(*) FROM chat_messages WHERE thread_id=8002")[0][0] == 1)
ok("old finished order and its children deleted, open and fresh orders kept",
   q("SELECT COUNT(*) FROM delivery_orders WHERE id=9001")[0][0] == 0 and q("SELECT COUNT(*) FROM ratings WHERE order_id=9001")[0][0] == 0
   and q("SELECT COUNT(*) FROM order_offers WHERE order_id=9001")[0][0] == 0
   and q("SELECT COUNT(*) FROM delivery_orders WHERE id IN (9002,9003)")[0][0] == 2)
# إصلاح ١١ ديسمبر ٢٠٢٦: رصيد المندوب محسوب من صفوف wallet_entries نفسها (server.py wallet_free)،
# فمسح الصفوف القديمة بيغيّر الرصيد. الصح: الصفوف كلها تفضل، والرصيد قبل التنظيف = بعده.
ok("wallet ledger untouched: both entries still there", q("SELECT COUNT(*) FROM wallet_entries")[0][0] == 2)
ok("courier balance identical before and after cleanup",
   server.wallet_free(c, cour) == before_balance)
ok("old audit row deleted, the fresh one kept",
   q("SELECT COUNT(*) FROM audit_log")[0][0] == 1 and q("SELECT action FROM audit_log")[0][0] == "phone.verified")
ok("deleted image files removed from disk",
   not any(os.path.exists(os.path.join(UP, x)) for x in ("rx_old_1.png", "rx_old_2.png", "rx_old_main.png", "chat_old.png"))
   and os.path.exists(os.path.join(UP, "rx_new.png")) and os.path.exists(os.path.join(UP, "courier_active.png")))
ok("files rows for deleted images are gone, kept ones stay",
   q("SELECT COUNT(*) FROM files WHERE id IN (?,?,?,?)", old_rx_img1, old_rx_img2, old_rx_main, chat_file)[0][0] == 0
   and q("SELECT COUNT(*) FROM files WHERE id IN (?,?,?)", new_rx_img, keep_doc, drop_doc_idle)[0][0] == 2)
p2 = retention.plan(c, now)
ok("a second run finds nothing left to delete", all(v == 0 for v in retention.summary(p2).values()))
os.environ.pop("LAQINO_RETENTION", None)
print("ALL OK")

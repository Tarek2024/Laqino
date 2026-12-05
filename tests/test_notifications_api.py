import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# واجهة الإشعارات (notif.py): قائمة مرقّمة من الأحدث للأقدم بمؤشرين (after للجديد، before للأقدم)،
# عدّاد غير المقروء، تعليم إشعار واحد، وتعليم الكل — وكلها محصورة بصاحب الإشعار (لا تسريب بين المستخدمين).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_TEST_PRESENCE"] = "1"; os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 9011; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read())
        except Exception: return e.code, {}
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"], sql("SELECT id FROM users WHERE phone=?", ph)[0][0]

ta, ua = user("01077000001")
tb, ub = user("01077000002")
now = int(time.time())
# 5 إشعارات للمستخدم A (بأنواع ومراجع مختلفة زي ما الـ triggers بتولّدها) و2 للمستخدم B
refs = [("order", 101), ("prescription", 55), ("inquiry", 7), ("courier", ua), ("order", 102)]
ids_a = []
for i, (rt, rid) in enumerate(refs):
    cur = sqlite3.connect(DB)
    cur.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)",
                (ua, "test.kind%d" % i, "عنوان %d" % i, "نص %d" % i, "orders", rt, rid, now + i))
    ids_a.append(cur.execute("SELECT MAX(id) FROM notifications WHERE user_id=?", (ua,)).fetchone()[0]); cur.commit(); cur.close()
ids_b = []
for i in range(2):
    cur = sqlite3.connect(DB)
    cur.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)",
                (ub, "test.b%d" % i, "B %d" % i, "bb", "orders", "order", 900 + i, now + i))
    ids_b.append(cur.execute("SELECT MAX(id) FROM notifications WHERE user_id=?", (ub,)).fetchone()[0]); cur.commit(); cur.close()

print("--- الحماية: بلا تسجيل دخول ---")
ok("GET /notifications بلا توكن = 401", call("GET", "/notifications")[0] == 401)
ok("GET /notifications/count بلا توكن = 401", call("GET", "/notifications/count")[0] == 401)
ok("POST /notifications/read بلا توكن = 401", call("POST", "/notifications/read", {"all": True})[0] == 401)
ok("POST /notifications/read-all بلا توكن = 401", call("POST", "/notifications/read-all")[0] == 401)
ok("POST /notifications/<id>/read بلا توكن = 401", call("POST", "/notifications/%d/read" % ids_a[0])[0] == 401)

print("--- القائمة: من الأحدث للأقدم + الحقول المطلوبة ---")
s, r = call("GET", "/notifications?limit=10", None, ta)
items = r["items"]
ok("200 وقائمة", s == 200 and isinstance(items, list))
ok("خمسة إشعارات للمستخدم A فقط (لا شيء من B)", [i["id"] for i in items] == sorted(ids_a, reverse=True))
ok("كل عنصر فيه id/kind/title/body/created_at/read/ref_type/ref_id/link",
   all({"id", "kind", "title", "body", "created_at", "read", "read_at", "ref_type", "ref_id", "link"} <= set(i) for i in items))
ok("المراجع للفتح موجودة (order/prescription/inquiry/courier)",
   {(i["ref_type"], i["ref_id"]) for i in items} >= {("order", 101), ("prescription", 55), ("inquiry", 7), ("courier", ua)})
ok("الكل غير مقروء في البداية (read=false)", all(i["read"] is False for i in items))
ok("unread = 5", r["unread"] == 5)

print("--- التقليب: before للأقدم، after للجديد، والحافة ---")
s, p1 = call("GET", "/notifications?limit=2", None, ta)
ok("الصفحة الأولى = أحدث 2", [i["id"] for i in p1["items"]] == sorted(ids_a, reverse=True)[:2])
ok("مؤشر الصفحة التالية = آخر id في الصفحة", p1["items"][-1]["id"] == sorted(ids_a, reverse=True)[1])
s, p2 = call("GET", "/notifications?limit=2&before=%d" % p1["items"][-1]["id"], None, ta)
ok("الصفحة الثانية أقدم ومفيش تكرار", [i["id"] for i in p2["items"]] == sorted(ids_a, reverse=True)[2:4] and not ({i["id"] for i in p2["items"]} & {i["id"] for i in p1["items"]}))
s, p3 = call("GET", "/notifications?limit=2&before=%d" % p2["items"][-1]["id"], None, ta)
ok("الصفحة الأخيرة عنصر واحد، والصفحة اللي بعدها فاضية", len(p3["items"]) == 1 and call("GET", "/notifications?limit=2&before=%d" % p3["items"][-1]["id"], None, ta)[1]["items"] == [])
s, pa = call("GET", "/notifications?after=%d" % max(ids_a), None, ta)
ok("after=أحدث id → مفيش جديد", pa["items"] == [])
s, pl = call("GET", "/notifications?limit=999", None, ta)
ok("limit=999 بيتحدد بـ100 (مفيش خطأ)", s == 200 and len(pl["items"]) <= 100)
s, pz = call("GET", "/notifications?limit=0", None, ta)
ok("limit=0 → الافتراضي 30", s == 200)

print("--- عدّاد غير المقروء ---")
s, cnt = call("GET", "/notifications/count", None, ta)
ok("count.unread = 5 و latest_id = أحدث id", cnt["unread"] == 5 and cnt["latest_id"] == max(ids_a))

print("--- تعليم إشعار واحد ---")
target = ids_a[2]
s, m1 = call("POST", "/notifications/%d/read" % target, {}, ta)
ok("تعليم واحد → marked=1", s == 200 and m1["marked"] == 1)
s, m2 = call("POST", "/notifications/%d/read" % target, {}, ta)
ok("إعادة نفس التعليم → marked=0 (idempotent)", m2["marked"] == 0)
s, r = call("GET", "/notifications?limit=10", None, ta)
it = {i["id"]: i for i in r["items"]}
ok("الإشعار بقى read=true وله read_at", it[target]["read"] is True and it[target]["read_at"])
ok("عدّاد غير المقروء بقى 4", r["unread"] == 4)

print("--- لا تسريب بين المستخدمين ---")
s, rb = call("GET", "/notifications?limit=50", None, tb)
ok("قائمة B فيها إشعاراته فقط", {i["id"] for i in rb["items"]} == set(ids_b))
s, mb = call("POST", "/notifications/%d/read" % max(ids_a), {}, tb)
ok("B يحاول تعليم إشعار A → marked=0", s == 200 and mb["marked"] == 0)
ok("إشعار A لسه غير مقروء فعلًا", sql("SELECT read_at FROM notifications WHERE id=?", max(ids_a))[0][0] is None)
s, rab = call("POST", "/notifications/read-all", {}, tb)
ok("B يعلّم الكل → يعلّم إشعاراته فقط (2)", rab["marked"] == 2)
ok("A لسه عنده 4 غير مقروء", call("GET", "/notifications/count", None, ta)[1]["unread"] == 4)

print("--- تعليم الكل ---")
s, ma = call("POST", "/notifications/read-all", {}, ta)
ok("A يعلّم الكل → marked=4", s == 200 and ma["marked"] == 4)
ok("عدّاد A = 0", call("GET", "/notifications/count", None, ta)[1]["unread"] == 0)
s, ma2 = call("POST", "/notifications/read-all", {}, ta)
ok("إعادة تعليم الكل → marked=0", ma2["marked"] == 0)
s, ra2 = call("GET", "/notifications?limit=10", None, ta)
ok("كل عناصر A read=true", all(i["read"] is True for i in ra2["items"]))
s, allread = call("POST", "/notifications/read", {"all": True}, ta)
ok("الصيغة القديمة {all:true} لسه شغالة → marked=0", s == 200 and allread["marked"] == 0)

print("--- إشعار حقيقي من trigger (مسار المندوب) مع مرجعه ---")
ct, cu = user("01077000003")
apply_docs(call, ct)
s, rr = call("GET", "/notifications?limit=5", None, ct)
real = [i for i in rr["items"] if i["kind"].startswith("application.courier")]
ok("إشعار انضمام المندوب موجود بمرجعه", bool(real) and real[0]["ref_type"] == "couriers" and real[0]["ref_id"] == cu)

print("--- مسارات غير موجودة لا تتحول لنجاح ---")
ok("POST /notifications/999999999/read → marked=0", call("POST", "/notifications/999999999/read", {}, ta)[1].get("marked") == 0)
print("\nALL NOTIFICATIONS API TESTS PASSED")

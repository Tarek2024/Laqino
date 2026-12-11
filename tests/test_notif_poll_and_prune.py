import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بندان من المتوسط (11 ديسمبر 2026):
٣٨) استطلاع /api/notifications بـafter كان بيرجّع الأحدث، فلو وصل أكتر من limit بين استطلاعين
    الأقدم كان بيضيع للأبد. التست بيحاكي 40 إشعار جديد بـlimit 30 ويثبت إن مفيش فجوة.
٣٩) _prune كان بيمسح غير المقروء لو زاد عن السقف. التست بيثبت إن غير المقروء بيفضل والمقروء هو اللي بيتشال."""
import os, sys, json, time, sqlite3, tempfile, threading, urllib.request, urllib.error
TMP = tempfile.mkdtemp(prefix="laqino-notif-")
os.environ["LAQINO_DB"] = os.path.join(TMP, "t.db")
os.environ["LAQINO_UPLOADS"] = os.path.join(TMP, "up"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server, notif
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(TMP)), "ISOLATION BROKEN"

def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
PORT = srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request("http://127.0.0.1:%d/api%s" % (PORT, p), json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")

call("POST", "/register", {"phone": "01095550001", "name": "عميل إشعارات", "password": "password1"})
tok = call("POST", "/login", {"phone": "01095550001", "password": "password1"})[1]["token"]
uid = call("GET", "/me", None, tok)[1]["id"]

def add(n, read=0):
    c = sqlite3.connect(os.environ["LAQINO_DB"])
    for _ in range(n):
        c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at,read_at) VALUES(?,?,?,?,?,?,?,?,?)",
                  (uid, "test", "عنوان", "نص", "", "x", 0, int(time.time()), (int(time.time()) if read else None)))
    c.commit(); ids = [r[0] for r in c.execute("SELECT id FROM notifications WHERE user_id=? ORDER BY id", (uid,))]; c.close(); return ids

ids = add(60)
st, resp = call("GET", "/notifications", None, tok)
rows = resp["items"]
ok("التحميل الأول بيرجّع الأحدث ٣٠ زي الأول", st == 200 and len(rows) == 30 and rows[0]["id"] == ids[-1])
after = ids[-1]
new_ids = [i for i in add(40) if i > after]
st, batch = call("GET", "/notifications?after=%d&limit=30" % after, None, tok)
got = [r["id"] for r in batch["items"]]
ok("الدفعة الأولى بعد after = أقدم ٣٠ من الجداد (مش الأحدث) فالوسط ما بيضيعش", st == 200 and len(got) == 30 and got[-1] == new_ids[0] and got[0] == new_ids[29])
ok("الترتيب في الرد زي الأول (الأحدث الأول)", got == sorted(got, reverse=True))
st, batch2 = call("GET", "/notifications?after=%d&limit=30" % new_ids[29], None, tok)
got2 = [r["id"] for r in batch2["items"]]
ok("الدفعة التانية بتكمّل من غير فجوة لحد آخر إشعار", len(got2) == 10 and set(got2) | set(got) == set(new_ids) and not (set(got) & set(got2)))

c = sqlite3.connect(os.environ["LAQINO_DB"])
c.execute("UPDATE notifications SET read_at=? WHERE user_id=?", (int(time.time()), uid)); c.commit()
first5 = [r[0] for r in c.execute("SELECT id FROM notifications WHERE user_id=? ORDER BY id LIMIT 5", (uid,))]
c.execute("UPDATE notifications SET read_at=NULL WHERE id IN (%s)" % ",".join("?" * 5), first5); c.commit(); c.close()
old_keep = notif.KEEP_PER_USER
notif.KEEP_PER_USER = 10
try:
    c = server.db(); notif._prune(c, uid); c.commit()
    left = [r[0] for r in c.execute("SELECT id FROM notifications WHERE user_id=? ORDER BY id", (uid,))]; c.close()
finally:
    notif.KEEP_PER_USER = old_keep
ok("غير المقروء بيفضل بعد الكنس حتى لو بره السقف", all(i in left for i in first5))
ok("المقروء الزايد عن السقف بيتشال", len(left) == 15)

# ---- ٣٩ (تكملة): سقف الغير مقروء — الأقدم من ١٨٠ يوم بيتكنس مهما كان، وفوق كده أحدث ٥٠٠ بس
call("POST", "/register", {"phone": "01095550002", "name": "عميل تاني", "password": "password1"})
tok2 = call("POST", "/login", {"phone": "01095550002", "password": "password1"})[1]["token"]
uid2 = call("GET", "/me", None, tok2)[1]["id"]
NOW = int(time.time())
c = sqlite3.connect(os.environ["LAQINO_DB"])
def ins(title, created, read=None):
    c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at,read_at) VALUES(?,?,?,?,?,?,?,?,?)",
              (uid2, "test", title, "نص", "", "x", 0, created, read))
    return c.execute("SELECT MAX(id) FROM notifications WHERE user_id=?", (uid2,)).fetchone()[0]
old_unread = [ins("قديم غير مقروء %d" % i, NOW - 200 * 86400) for i in range(3)]   # أقدم من ١٨٠ يوم
recent = [ins("حديث %d" % i, NOW) for i in range(600)]                              # ٦٠٠ غير مقروء حديث
read_new = [ins("مقروء %d" % i, NOW, NOW) for i in range(5)]                        # مقروء حديث
c.commit()
c2 = server.db(); notif._prune(c2, uid2); c2.commit()
rows2 = c2.execute("SELECT id,read_at FROM notifications WHERE user_id=? ORDER BY id", (uid2,)).fetchall(); c2.close(); c.close()
left_ids = {r[0] for r in rows2}
ok("غير المقروء الأقدم من ١٨٠ يوم بيتكنس مهما كان", not any(i in left_ids for i in old_unread))
unread_left = [i for i in left_ids if i in recent]
ok("غير المقروء فوق الـ٥٠٠ بيتكنس الأقدم منهم (أحدث ٥٠٠ بس)", len(unread_left) == notif.UNREAD_KEEP and set(unread_left) == set(recent[-notif.UNREAD_KEEP:]))
ok("الأحدث من الاتنين بيفضل (آخر إشعار غير مقروء لسه موجود)", recent[-1] in left_ids)
ok("المقروء ما بيتأثرش بسقف الغير مقروء", all(i in left_ids for i in read_new))
print("كل اختبارات الإشعارات (٣٨ و٣٩ + سقف الغير مقروء) نجحت")

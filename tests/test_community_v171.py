"""v171 behaviour: own-request flags, status visibility, contact filter, accept timeout, admin list shapes, templates."""
import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_COMMUNITY_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, community
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8791; BASE = f"http://127.0.0.1:{PORT}"
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"{}")
def ok(n, c): print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
DB = sqlite3.connect(os.environ["LAQINO_DB"], check_same_thread=False)
DB.execute("INSERT INTO settings VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value=excluded.value"); DB.commit()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
aid = call("POST", "/admin/community/areas", {"name": "الكوم", "pack": "village"}, at)[1]["id"]
call("POST", f"/admin/community/areas/{aid}/status", {"status": "collecting"}, at)
codes = call("POST", "/admin/community/invites/generate", {"area_id": aid, "count": 3}, at)[1]["codes"]
t1 = user("01011111111", "أ"); t2 = user("01022222222", "ب")
ok("join1", call("POST", "/community/join", {"code": codes[0], "nickname": "مالك"}, t1)[0] == 201)
ok("join2", call("POST", "/community/join", {"code": codes[1], "nickname": "جار2"}, t2)[0] == 201)
me = call("GET", "/community/me", None, t1)[1]
ok("me has area_status", me.get("area_status") == "collecting")
tp = call("GET", "/community/templates", None, t1)[1]
ok("templates linked to new area", len(tp) > 0)
t = tp[0]; data = {f["key"]: ("5" if f["type"] == "number" else (f["options"][0] if f["type"] == "select" else "حاجة بسيطة")) for f in t["fields"]}
st, r = call("POST", "/community/requests", {"template_id": t["id"], "data": data, "title": "طلب اختبار", "budget": 30}, t1)
ok("post request %s" % st, st == 201); rid = r["id"]
lst = call("GET", "/community/requests", None, t1)[1]
ok("list marks own request", any(x["id"] == rid and x.get("is_mine") for x in lst))
lst2 = call("GET", "/community/requests", None, t2)[1]
ok("other sees it not mine", any(x["id"] == rid and not x.get("is_mine") for x in lst2))
ok("owner cannot ask on own", call("POST", f"/community/requests/{rid}/ask", {"body": "سؤال"}, t1)[0] == 403)
ok("contact words blocked in ask", call("POST", f"/community/requests/{rid}/ask", {"body": "كلمني واتساب"}, t2)[0] == 400)
ok("slash-separated phone blocked", call("POST", f"/community/requests/{rid}/ask", {"body": "010/123/4567"}, t2)[0] == 400)
ok("normal ask ok", call("POST", f"/community/requests/{rid}/ask", {"body": "محتاجه النهارده؟"}, t2)[0] == 201)
# cancelled request is hidden from other members by id
ok("cancel", call("POST", f"/community/requests/{rid}/cancel", {}, t1)[0] == 200)
ok("other member cannot read cancelled by id", call("GET", f"/community/requests/{rid}", None, t2)[0] == 404)
ok("owner can read cancelled", call("GET", f"/community/requests/{rid}", None, t1)[0] == 200)
# admin list shapes
ok("admin requests all", isinstance(call("GET", "/admin/community/requests?status=all", None, at)[1], list) and len(call("GET", "/admin/community/requests?status=all", None, at)[1]) >= 1)
ok("areas ops_week", "ops_week" in call("GET", "/admin/community/areas", None, at)[1][0])
ok("fund kind deposit", call("POST", "/admin/community/fund/entry", {"kind": "payout", "amount": 10, "note": "x"}, at)[0] == 201)
call("POST", "/admin/community/pickup-points", {"area_id": aid, "shop_id": 1}, at)
# new template links to areas
nt = call("POST", "/admin/community/templates", {"name": "قالب جديد", "category": "road", "fields": [{"key": "a", "label": "أ", "type": "text"}]}, at)
ok("new template created", nt[0] == 201)
links = DB.execute("select count(*) from community_template_areas where template_id=? and area_id=?", (nt[1]["id"], aid)).fetchone()[0]
ok("new template auto-linked to areas", links == 1)
# accept timeout: accepted request older than the window gets frozen by sweep
DB.execute("INSERT INTO community_requests(member_id,template_id,template_version_id,area_id,category,title,data,budget,status,accepted_by,accepted_at,created_at) SELECT 1,template_id,template_version_id,area_id,category,'قديم',data,0,'accepted',2,'2020-01-01 00:00:00','2020-01-01 00:00:00' FROM community_requests LIMIT 1"); DB.commit()
call("POST", "/community/requests", {"template_id": t["id"], "data": data, "title": "تاني", "budget": 30}, t1)  # any successful write runs sweep()
ok("stale accepted request frozen", DB.execute("select status from community_requests where title='قديم'").fetchone()[0] == "frozen")
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)

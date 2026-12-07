import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_COMMUNITY_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import png
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8793; BASE = f"http://127.0.0.1:{PORT}"
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def raw(m, p, t=None):
    r = urllib.request.Request(BASE + "/api" + p, None, ({"Authorization": "Bearer " + t} if t else {}), method=m)
    try: x = urllib.request.urlopen(r); return x.status, x.headers, x.read()
    except urllib.error.HTTPError as e: return e.code, e.headers, e.read()
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
_DBX = sqlite3.connect(os.environ["LAQINO_DB"]); dbx = lambda: _DBX

m1 = user("01111111111", "عضو أ"); m2 = user("01222222222", "عضو ب"); m3 = user("01233333333", "عضو ج")
dbx().execute("INSERT INTO settings VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value=excluded.value"); dbx().commit()
aid = call("POST", "/admin/community/areas", {"name": "قرية 1", "pack": "village"}, at)[1]["id"]
call("POST", f"/admin/community/areas/{aid}/status", {"status": "collecting"}, at)
for t_ in call("GET", "/admin/community/templates", None, at)[1]: call("POST", f"/admin/community/templates/{t_['id']}/areas", {"area_id": aid, "active": True}, at)
codes = call("POST", "/admin/community/invites/generate", {"area_id": aid, "count": 4}, at)[1]["codes"]
def notes(t): return [(n["body"], n.get("ref_id")) for n in (lambda j: j if isinstance(j, list) else j.get("items", []))(call("GET", "/notifications?limit=50", None, t)[1]) if n.get("kind") == "community"]
def has(t, txt): return any(txt in b for b, _ in notes(t))
ok("join m1", call("POST", "/community/join", {"code": codes[0], "nickname": "جار 1", "gender": "m"}, m1)[0] == 201)
mid1 = dbx().execute("SELECT id FROM community_members WHERE nickname='جار 1'").fetchone()[0]
dbx().execute("UPDATE community_areas SET lead_member_id=? WHERE id=?", (mid1, aid)); dbx().commit()
ok("join m2", call("POST", "/community/join", {"code": codes[1], "nickname": "جار 2", "gender": "m"}, m2)[0] == 201)
ok("lead notified of join", has(m1, "عضو جديد انضم"))
ok("joiner not notified of own join", not has(m2, "عضو جديد انضم"))
ok("join3", call("POST", "/community/join", {"code": codes[2], "nickname": "جار 3", "gender": "m"}, m3)[0] == 201)
tpls = call("GET", "/community/templates", None, m1)[1]
d0 = {f["key"]: ("قرية 1 إلى المدينة" if f["type"] == "text" else "تفاصيل تجريبية") for f in tpls[0]["fields"]}
st, req1 = call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k1", "data": d0, "budget": 30}, m2)
ok("create request", st == 201 and req1["status"] == "open")
ok("area members notified of new request", has(m1, "خبر منطقتك") and has(m3, "خبر منطقتك"))
ok("owner not notified of own request", not has(m2, "خبر منطقتك"))
call("POST", "/community/notif-prefs", {"area_new": 0}, m3)
st, r2 = call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k2", "data": d0}, m1)
n3 = sum(1 for b, _ in notes(m3) if "خبر منطقتك" in b)
ok("pref off respected for area_new", n3 == 1)
ok("new prefs default on", call("GET", "/community/notif-prefs", None, m1)[1].get("joins") == 1 and call("GET", "/community/notif-prefs", None, m1)[1].get("req_status") == 1 and call("GET", "/community/notif-prefs", None, m1)[1].get("moderation") == 1)
# cancel: asker notified
r3 = call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k3", "data": d0}, m3)[1]["id"]
ok("ask", call("POST", f"/community/requests/{r3}/ask", {"body": "فين بالظبط؟"}, m1)[0] in (200, 201))
ok("cancel", call("POST", f"/community/requests/{r3}/cancel", {}, m3)[0] == 200)
ok("asker notified of cancel", has(m1, "اتلغى"))
# id queue
tk = lambda t: [call("POST", "/community/id-docs-upload", {"data": png()}, t)[1]["token"] for _ in range(3)]
t1 = tk(m1)
stafft = user("01244444444", "موظف")
dbx().execute("UPDATE users SET role='staff' WHERE phone='01244444444'"); dbx().execute("INSERT INTO community_team_roles(user_id, role) VALUES((SELECT id FROM users WHERE phone='01244444444'),'id_reviewer')"); dbx().commit()
ok("submit id", call("POST", "/community/id-docs", {"id_front_token": t1[0], "id_back_token": t1[1], "selfie_token": t1[2]}, m1)[0] == 201)
ok("id reviewer notified", has(stafft, "طلب توثيق جديد"))
ok("admin notified of id queue", has(at, "طلب توثيق جديد"))
call("POST", "/admin/community/id-review", {"member_id": mid1, "decision": "approve"}, stafft)
# accept / deliver / confirm
dbx().execute("UPDATE community_areas SET status='active' WHERE id=?", (aid,)); dbx().commit()
_r = call("POST", f"/community/requests/{req1['id']}/accept", {}, m1); ok("m1 accepts", _r[0] == 200)
code = call("POST", f"/community/requests/{req1['id']}/code", {}, m2)[1]["code"]
ok("deliver", call("POST", f"/community/requests/{req1['id']}/deliver", {"code": code}, m1)[0] == 200)
ok("requester notified delivered", has(m2, "اتسلّم"))
ok("confirm", call("POST", f"/community/requests/{req1['id']}/confirm", {}, m2)[0] == 200)
ok("helper notified confirmed", has(m1, "أكّد التسليم"))
# report resolve + penalty
st, rep = call("POST", f"/community/requests/{req1['id']}/report", {"reason": "off_app_deal", "body": "حاول يتفق على كاش بره"}, m2)
ok("report", st == 201)
ok("resolve uphold w/ warning", call("POST", f"/admin/community/reports/{rep['id']}/resolve", {"resolution": "uphold", "penalty": {"type": "warning", "reason": "اختبار"}}, at)[0] == 200)
ok("reporter notified", has(m2, "اتقرر بلاغك"))
ok("penalized notified", has(m1, "إجراء على حسابك"))
# moderation
r4 = req1["id"]
ok("hide", call("POST", f"/admin/community/requests/{r4}/moderate", {"action": "hide", "reason": "اختبار"}, at)[0] == 200)
ok("owner notified of moderation", has(m2, "اتخفى"))
ok("no sensitive data in notes", all("جار" not in b and "قرية" not in b for t in (m1, m2, m3) for b, _ in notes(t)))
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)

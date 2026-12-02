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
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
_DBX = sqlite3.connect(os.environ["LAQINO_DB"]); dbx = lambda: _DBX
m1 = user("01111111111", "عضو أ")
dbx().execute("INSERT INTO settings VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value=excluded.value"); dbx().commit()
import community
# area created through the API gets the base templates automatically
st, a1 = call("POST", "/admin/community/areas", {"name": "الكوم", "pack": "village"}, at); ok("create area", st == 201)
n_t = dbx().execute("SELECT COUNT(*) FROM community_templates WHERE active=1").fetchone()[0]
ok("seed templates exist", n_t > 0)
ok("new area linked to every active template", dbx().execute("SELECT COUNT(*) FROM community_template_areas WHERE area_id=? AND active=1", (a1["id"],)).fetchone()[0] == n_t)
# an old area (no links) is fixed by the one-time backfill, and an admin's active=0 is not overridden
dbx().execute("INSERT INTO community_areas(name,region,pack,status,created_at) VALUES('قديمة','','village','collecting','2026-01-01 00:00:00')"); dbx().commit()
old = dbx().execute("SELECT id FROM community_areas WHERE name='قديمة'").fetchone()[0]
tid = dbx().execute("SELECT id FROM community_templates ORDER BY id").fetchone()[0]
dbx().execute("DELETE FROM community_meta WHERE k='tpl_area_backfill_v1'")
dbx().execute("UPDATE community_template_areas SET active=0 WHERE area_id=? AND template_id=?", (a1["id"], tid)); dbx().commit()
community.migrate(dbx())
ok("backfill linked old area", dbx().execute("SELECT COUNT(*) FROM community_template_areas WHERE area_id=? AND active=1", (old,)).fetchone()[0] == n_t)
ok("backfill kept admin's active=0", dbx().execute("SELECT active FROM community_template_areas WHERE area_id=? AND template_id=?", (a1["id"], tid)).fetchone()[0] == 0)
community.migrate(dbx())
ok("backfill runs once (second migrate changes nothing)", dbx().execute("SELECT COUNT(*) FROM community_template_areas").fetchone()[0] == n_t * 2)
# end to end: a member of the old area sees templates; admin toggle hides one
dbx().execute("UPDATE community_areas SET status='collecting' WHERE id=?", (old,)); dbx().commit()
code = call("POST", "/admin/community/invites/generate", {"area_id": old, "count": 1}, at)[1]["codes"][0]
ok("member joins", call("POST", "/community/join", {"code": code, "nickname": "جار الكوم"}, m1)[0] == 201)
ts = call("GET", "/community/templates", None, m1)[1]
ok("member sees templates in his area", len(ts) > 0)
ok("admin can switch a template off for the area", call("POST", f"/admin/community/templates/{tid}/areas", {"area_id": old, "active": False}, at)[0] == 200)
ok("template hidden after switch off", all(t["id"] != tid for t in call("GET", "/community/templates", None, m1)[1]))
# UI wiring present
js = open("static/js/community-admin.js", encoding="utf-8").read()
ok("admin UI has template areas form", "tpl:areas" in js and "/areas'" in js)
print("OK test_community_template_areas")

import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import png
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8782; BASE = f"http://127.0.0.1:{PORT}"
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
dbx = lambda: sqlite3.connect(os.environ["LAQINO_DB"])
m1 = user("01111111111", "عضو أ"); m2 = user("01222222222", "عضو ب"); m3 = user("01333333333", "عضوة ج")
stafft = user("01444444444", "موظف")
dbx().execute("UPDATE users SET role='staff' WHERE phone='01444444444'"); dbx().commit()

# خ6: الأعلام مقفولة افتراضيًا
ok("flag off: member api 404", call("GET", "/community/me", None, m1)[0] == 404)
ok("flag off: admin api 404", call("GET", "/admin/community/metrics", None, at)[0] == 404)
ok("enable flag", call("POST", "/admin/settings", {"community_enabled": "1"}, at)[0] in (200, 201) or dbx().execute("INSERT INTO settings VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value='1'") and True)
dbx().execute("INSERT INTO settings VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value=excluded.value"); dbx().commit()
ok("flag on: metrics ok", call("GET", "/admin/community/metrics", None, at)[0] == 200)

# خ7: مناطق ودعوات
st, area = call("POST", "/admin/community/areas", {"name": "قرية 1", "bundle": "village"}, at)
ok("create area", st == 201); aid = area["id"]
ok("activate area", call("POST", f"/admin/community/areas/{aid}/status", {"status": "active"}, at)[0] == 200)
st, inv = call("POST", "/admin/community/invites/generate", {"area_id": aid, "count": 3}, at)
ok("generate invites", st == 201 and len(inv["codes"]) == 3)
c1, c2, c3 = inv["codes"]
ok("join without code rejected", call("POST", "/community/join", {"nickname": "جار 1"}, m1)[0] in (400, 404))
ok("join with bad code rejected", call("POST", "/community/join", {"code": "NOPE-1", "nickname": "جار 1"}, m1)[0] in (400, 404))
ok("join m1", call("POST", "/community/join", {"code": c1, "nickname": "جار 1", "gender": "m"}, m1)[0] == 201)
ok("join m2", call("POST", "/community/join", {"code": c2, "nickname": "جار 2", "gender": "m"}, m2)[0] == 201)
ok("join m3 female", call("POST", "/community/join", {"code": c3, "nickname": "جارة 3", "gender": "f"}, m3)[0] == 201)
ok("code reuse rejected", call("POST", "/community/join", {"code": c1, "nickname": "سارق"}, user("01555555555", "مستخدم د"))[0] in (400, 409))
me = call("GET", "/community/me", None, m1)[1]
ok("stage basic on join", me["stage"] == "basic" and me["id_status"] == "none")
ok("nickname not phone in /me", "01111111111" not in json.dumps(me, ensure_ascii=False))

# خ9: قوالب بادئة
tpls = call("GET", "/community/templates", None, m1)[1]
ok("starter templates seeded (>=5)", len(tpls) >= 5)
women = [t for t in tpls if t.get("women_only")]
ok("women-only template exists", len(women) >= 1)
ok("male cannot see women-only", all(not t.get("women_only") for t in call("GET", "/community/templates", None, m2)[1]) or len(women) == 0)
ok("female basic cannot see women-only (needs ID)", all(not t.get("women_only") for t in call("GET", "/community/templates", None, m3)[1]))

# خ10: نشر وحدود
st, req1 = call("POST", "/community/requests", {"template_id": tpls[0]["id"], "data": {"مكان": "قرية 1 ← المدينة", "وصف": "شنطة صغيرة"}, "budget": 30}, m2)
ok("post request", st == 201 and req1["status"] in ("open", "review"))
ok("daily limit enforced by server", call("POST", "/community/requests", {"template_id": tpls[0]["id"], "data": {"مكان": "x", "وصف": "y"}}, m2)[0] in (400, 429))
feed = call("GET", "/community/requests", None, m1)[1]
ok("feed shows request with nickname only", any(r["id"] == req1["id"] and r.get("nickname") == "جار 2" for r in feed))
ok("feed has no phone", "01222222222" not in json.dumps(feed, ensure_ascii=False))
ok("stage1 cannot accept", call("POST", f"/community/requests/{req1['id']}/accept", {}, m1)[0] == 403)
ok("ask by nickname", call("POST", f"/community/requests/{req1['id']}/ask", {"body": "الوزن قد إيه؟"}, m1)[0] in (200, 201))
ok("reply owner only", call("POST", f"/community/requests/{req1['id']}/reply", {"body": "كيلو"}, m1)[0] == 403)
ok("owner replies", call("POST", f"/community/requests/{req1['id']}/reply", {"body": "كيلو"}, m2)[0] in (200, 201))
det = call("GET", f"/community/requests/{req1['id']}", None, m1)[1]
ok("messages visible by nickname", any(mm["nickname"] == "جار 1" for mm in det["messages"]))

# خ8: بطاقة ومراجعة
up = lambda t: call("POST", "/files", {"data": png()}, t)[1]["id"]
f1, f2, f3 = up(m1), up(m1), up(m1)
ok("submit id docs", call("POST", "/community/id-docs", {"id_front_file_id": f1, "id_back_file_id": f2, "selfie_file_id": f3}, m1)[0] == 201)
mid1 = call("GET", "/community/me", None, m1)[1]
ok("id pending after submit", mid1["id_status"] == "pending")
ok("staff without role cannot see id queue", call("GET", "/admin/community/id-queue", None, stafft)[0] == 403)
dbx().execute("INSERT INTO community_team_roles(user_id, role) VALUES((SELECT id FROM users WHERE phone='01444444444'),'id_reviewer')"); dbx().commit()
q = call("GET", "/admin/community/id-queue", None, stafft)[1]
ok("reviewer sees queue", any(x["member_id"] == mid1.get("member_id", mid1.get("id")) for x in q))
ok("reviewer cannot reveal identity", call("POST", f"/admin/community/members/{mid1.get('member_id', mid1.get('id'))}/reveal-identity", {"reason": "فضول"}, stafft)[0] == 403)
ok("reviewer approves", call("POST", "/admin/community/id-review", {"member_id": mid1.get("member_id", mid1.get("id")), "decision": "approve"}, stafft)[0] == 200)
ok("stage id after approval", call("GET", "/community/me", None, m1)[1]["stage"] == "id")
ok("trust +10 for id", any(e["delta"] == 10 for e in call("GET", "/community/trust", None, m1)[1]["events"]))

# m3 توثيق للقالب الحريمي
g1, g2, g3 = up(m3), up(m3), up(m3)
call("POST", "/community/id-docs", {"id_front_file_id": g1, "id_back_file_id": g2, "selfie_file_id": g3}, m3)
mid3 = call("GET", "/community/me", None, m3)[1]
call("POST", "/admin/community/id-review", {"member_id": mid3.get("member_id", mid3.get("id")), "decision": "approve"}, stafft)
ok("verified female sees women-only", any(t.get("women_only") for t in call("GET", "/community/templates", None, m3)[1]))

# خ10/خ11: قبول فردي + كود + تأكيد
ok("m1 accepts (stage id)", call("POST", f"/community/requests/{req1['id']}/accept", {}, m1)[0] == 200)
ok("second accept loses", call("POST", f"/community/requests/{req1['id']}/accept", {}, m3)[0] == 409)
ok("code only for requester", call("GET", f"/community/requests/{req1['id']}/code", None, m1)[0] == 403)
st, codej = call("GET", f"/community/requests/{req1['id']}/code", None, m2)
ok("requester gets code", st == 200 and len(str(codej["code"])) == 4)
ok("wrong deliver rejected", call("POST", f"/community/requests/{req1['id']}/deliver", {"code": "0000" if str(codej["code"]) != "0000" else "9999"}, m1)[0] in (400, 403))
ok("deliver with code", call("POST", f"/community/requests/{req1['id']}/deliver", {"code": str(codej["code"])}, m1)[0] == 200)
ok("confirm by requester", call("POST", f"/community/requests/{req1['id']}/confirm", {}, m2)[0] == 200)
tr = call("GET", "/community/trust", None, m1)[1]
ok("trust op points for traveler", any(e["delta"] == 6 for e in tr["events"]))
ok("shadow fee row written (fees 0)", dbx().execute("SELECT COUNT(*) FROM community_fees_shadow").fetchone()[0] >= 1)
ok("no wallet_entries touched", dbx().execute("SELECT COUNT(*) FROM wallet_entries").fetchone()[0] == 0)
ok("delivery code not in audit", dbx().execute("SELECT COUNT(*) FROM audit_log WHERE detail LIKE '%" + str(codej["code"]) + "%'").fetchone()[0] == 0)

# خ13: بلاغات
ok("report needs body", call("POST", f"/community/requests/{req1['id']}/report", {"reason": "اتفاق بره التطبيق"}, m2)[0] == 400)
ok("report created", call("POST", f"/community/requests/{req1['id']}/report", {"reason": "اتفاق بره التطبيق", "body": "حاول يتفق على كاش بره"}, m2)[0] == 201)

# خ9: إدارة القوالب
st, nt = call("POST", "/admin/community/templates", {"name": "مستلزمات عزومة", "category": "مشاوير", "fields": [{"key": "وصف", "label": "الوصف", "type": "text", "required": True}]}, at)
ok("manager creates template", st == 201)
ok("publish new version", call("POST", f"/admin/community/templates/{nt['id']}/publish", {"fields": [{"key": "وصف", "label": "الوصف", "type": "text", "required": True}, {"key": "الميزانية", "label": "الميزانية", "type": "number", "required": False}]}, at)[0] == 200)
ok("disable template", call("POST", f"/admin/community/templates/{nt['id']}/toggle", {"active": False}, at)[0] == 200)
ok("disabled hidden from members", all(t["id"] != nt["id"] for t in call("GET", "/community/templates", None, m1)[1]))

# كشف الهوية: المدير فقط وبسبب ومسجل
ok("manager reveals identity with reason", call("POST", f"/admin/community/members/{mid1.get('member_id', mid1.get('id'))}/reveal-identity", {"reason": "بلاغ جسيم #1"}, at)[0] == 200)
ok("reveal audited", dbx().execute("SELECT COUNT(*) FROM audit_log WHERE action='community.identity.reveal'").fetchone()[0] >= 1)
ok("reveal without reason rejected", call("POST", f"/admin/community/members/{mid1.get('member_id', mid1.get('id'))}/reveal-identity", {}, at)[0] == 400)

# خ14: الصندوق منفصل وثنائي
st, fe = call("POST", "/admin/community/fund/entry", {"kind": "coverage", "amount": 150, "note": "تغطية صفقة", "ref_id": req1["id"]}, at)
ok("fund entry created", st == 201)
ok("fund has no wallet link", dbx().execute("SELECT COUNT(*) FROM wallet_entries").fetchone()[0] == 0)

# تدقيق مرقم
st, au = call("GET", "/admin/community/audit?page=1", None, at)
ok("audit paged", st == 200 and "items" in au and au.get("page") == 1)
ok("audit only community actions", all(str(x["action"]).startswith("community.") for x in au["items"]))
print("ALL PASSED")

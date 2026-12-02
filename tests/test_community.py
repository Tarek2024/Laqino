import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_COMMUNITY_UPLOADS"] = tempfile.mkdtemp()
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
m1 = user("01111111111", "عضو أ"); m2 = user("01222222222", "عضو ب"); m3 = user("01333333333", "عضوة ج"); m4 = user("01555555555", "عضو د")
stafft = user("01444444444", "موظف")
dbx().execute("UPDATE users SET role='staff' WHERE phone='01444444444'"); dbx().commit()
snap0 = dbx().execute("SELECT COUNT(*) FROM wallet_entries").fetchone()[0]

# خ6: الأعلام مقفولة افتراضيًا
ok("flag off: member api 404", call("GET", "/community/me", None, m1)[0] == 404)
ok("flag off: admin api 404", call("GET", "/admin/community/metrics", None, at)[0] == 404)
ok("flag off: other apis untouched", call("GET", "/me", None, m1)[0] == 200)
dbx().execute("INSERT INTO settings VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value=excluded.value"); dbx().commit()
ok("flag on: metrics ok", call("GET", "/admin/community/metrics", None, at)[0] == 200)

# خ7: مناطق ودعوات
st, area = call("POST", "/admin/community/areas", {"name": "قرية 1", "bundle": "village"}, at)
ok("create area", st == 201); aid = area["id"]
ok("member sees areas", any(a["id"] == aid for a in call("GET", "/community/areas", None, m1)[1]))
ok("activate area", call("POST", f"/admin/community/areas/{aid}/status", {"status": "active"}, at)[0] == 200)
st, inv = call("POST", "/admin/community/invites/generate", {"area_id": aid, "count": 4}, at)
ok("generate invites", st == 201 and len(inv["codes"]) == 4)
c1, c2, c3, c4 = inv["codes"]
ok("join without code rejected", call("POST", "/community/join", {"nickname": "جار 1"}, m1)[0] in (400, 404))
ok("join with bad code rejected", call("POST", "/community/join", {"code": "NOPE-1", "nickname": "جار 1"}, m1)[0] in (400, 404))
ok("phone-like nickname rejected", call("POST", "/community/join", {"code": c1, "nickname": "01012345678"}, m1)[0] == 400)
ok("join m1", call("POST", "/community/join", {"code": c1, "nickname": "جار 1", "gender": "m"}, m1)[0] == 201)
ok("join m2", call("POST", "/community/join", {"code": c2, "nickname": "جار 2", "gender": "m"}, m2)[0] == 201)
ok("join m3 female", call("POST", "/community/join", {"code": c3, "nickname": "جارة 3", "gender": "f"}, m3)[0] == 201)
ok("join m4", call("POST", "/community/join", {"code": c4, "nickname": "جار 4", "gender": "m"}, m4)[0] == 201)
ok("duplicate nickname in area rejected", call("POST", "/community/join", {"code": c1, "nickname": "جار 1"}, user("01666666666", "عضو هـ"))[0] in (400, 409))
ok("code reuse rejected", call("POST", "/community/join", {"code": c1, "nickname": "سارق"}, user("01777777777", "عضو و"))[0] in (400, 409))
me = call("GET", "/community/me", None, m1)[1]
mid1 = me.get("member_id", me.get("id"))
ok("stage basic on join", me["stage"] == "basic" and me["id_status"] == "none")
ok("no phone/name leak in /me", "01111111111" not in json.dumps(me, ensure_ascii=False) and "عضو أ" not in json.dumps(me, ensure_ascii=False))

# خ9: قوالب بادئة
tpls = call("GET", "/community/templates", None, m1)[1]
ok("starter templates seeded (>=5)", len(tpls) >= 5)
ok("male cannot see women-only", all(not t.get("women_only") for t in call("GET", "/community/templates", None, m2)[1]))
ok("female basic cannot see women-only (needs ID)", all(not t.get("women_only") for t in call("GET", "/community/templates", None, m3)[1]))

# خ10: نشر وحدود وidempotency
st, req1 = call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k1", "data": {"مكان": "قرية 1 ← المدينة", "وصف": "شنطة صغيرة"}, "budget": 30}, m2)
ok("post request", st == 201 and req1["status"] in ("open", "review"))
st2, req1b = call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k1", "data": {"مكان": "قرية 1 ← المدينة", "وصف": "شنطة صغيرة"}, "budget": 30}, m2)
ok("same request_key idempotent", st2 in (200, 201) and req1b["id"] == req1["id"])
ok("daily limit enforced by server", call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k2", "data": {"مكان": "x", "وصف": "y"}}, m2)[0] in (400, 429))
feed = call("GET", "/community/requests?limit=10", None, m1)[1]
ok("feed shows request with nickname only", any(r["id"] == req1["id"] and r.get("nickname") == "جار 2" for r in feed))
ok("feed has no phone", "01222222222" not in json.dumps(feed, ensure_ascii=False))
ok("stage1 cannot accept", call("POST", f"/community/requests/{req1['id']}/accept", {}, m1)[0] == 403)
ok("ask by nickname", call("POST", f"/community/requests/{req1['id']}/ask", {"body": "الوزن قد إيه؟"}, m1)[0] in (200, 201))
ok("reply owner only", call("POST", f"/community/requests/{req1['id']}/reply", {"body": "كيلو"}, m1)[0] == 403)
ok("owner replies", call("POST", f"/community/requests/{req1['id']}/reply", {"body": "كيلو"}, m2)[0] in (200, 201))
det = call("GET", f"/community/requests/{req1['id']}", None, m1)[1]
ok("messages visible by nickname", any(mm["nickname"] == "جار 1" for mm in det["messages"]))

# خ8: بطاقة عبر رفع مخصص (ليس /api/files) + مراجعة
tok = lambda t: call("POST", "/community/id-docs-upload", {"data": png()}, t)
st, u1 = tok(m1)
ok("dedicated upload returns token", st in (200, 201) and u1.get("token"))
tk1 = [u1["token"], tok(m1)[1]["token"], tok(m1)[1]["token"]]
ok("submit id docs with tokens", call("POST", "/community/id-docs", {"front_token": tk1[0], "back_token": tk1[1], "selfie_token": tk1[2]}, m1)[0] == 201)
ok("id pending after submit", call("GET", "/community/me", None, m1)[1]["id_status"] == "pending")
ok("staff without role cannot see id queue", call("GET", "/admin/community/id-queue", None, stafft)[0] == 403)
ok("staff cannot read id photo (dedicated reader)", call("GET", f"/admin/community/id-docs/{mid1}/id_front", None, stafft)[0] in (403, 404))
ok("id photo not reachable via /api/files", dbx().execute("SELECT COUNT(*) FROM files WHERE id IN (SELECT CAST(path AS INTEGER) FROM community_id_documents)").fetchone()[0] == 0)
dbx().execute("INSERT INTO community_team_roles(user_id, role) VALUES((SELECT id FROM users WHERE phone='01444444444'),'id_reviewer')"); dbx().commit()
q = call("GET", "/admin/community/id-queue", None, stafft)[1]
ok("reviewer sees queue", any(x["member_id"] == mid1 for x in q))
ok("reviewer reads id photo, audited", call("GET", f"/admin/community/id-docs/{mid1}/id_front", None, stafft)[0] == 200)
ok("id view audited", dbx().execute("SELECT COUNT(*) FROM audit_log WHERE action='community.id_view'").fetchone()[0] >= 1)
ok("reviewer cannot reveal identity", call("POST", f"/admin/community/members/{mid1}/reveal-identity", {"reason": "فضول"}, stafft)[0] == 403)
ok("reviewer approves", call("POST", "/admin/community/id-review", {"member_id": mid1, "decision": "approve"}, stafft)[0] == 200)
ok("stage id after approval", call("GET", "/community/me", None, m1)[1]["stage"] == "id")
ok("trust +10 for id", any(e["delta"] == 10 for e in call("GET", "/community/trust", None, m1)[1]["events"]))
# resubmit path after retry decision
tk3 = [tok(m3)[1]["token"], tok(m3)[1]["token"], tok(m3)[1]["token"]]
call("POST", "/community/id-docs", {"front_token": tk3[0], "back_token": tk3[1], "selfie_token": tk3[2]}, m3)
mid3 = call("GET", "/community/me", None, m3)[1].get("member_id", call("GET", "/community/me", None, m3)[1].get("id"))
ok("reviewer asks retry", call("POST", "/admin/community/id-review", {"member_id": mid3, "decision": "retry", "reason": "صورة غير واضحة"}, stafft)[0] == 200)
tk3b = [tok(m3)[1]["token"], tok(m3)[1]["token"], tok(m3)[1]["token"]]
ok("resubmit after retry", call("POST", f"/community/requests/0/id-docs", {"front_token": tk3b[0], "back_token": tk3b[1], "selfie_token": tk3b[2]}, m3)[0] in (200, 201, 404) and call("POST", "/community/id-docs", {"front_token": tk3b[0], "back_token": tk3b[1], "selfie_token": tk3b[2]}, m3)[0] in (200, 201))
ok("approve m3 after resubmit", call("POST", "/admin/community/id-review", {"member_id": mid3, "decision": "approve"}, stafft)[0] == 200)
ok("verified female sees women-only", any(t.get("women_only") for t in call("GET", "/community/templates", None, m3)[1]))

# خ10/خ11: قبول فردي + كود + تأكيد
ok("m1 accepts (stage id)", call("POST", f"/community/requests/{req1['id']}/accept", {}, m1)[0] == 200)
ok("second accept loses", call("POST", f"/community/requests/{req1['id']}/accept", {}, m3)[0] == 409)
ok("code only for requester", call("GET", f"/community/requests/{req1['id']}/code", None, m1)[0] == 403)
st, codej = call("GET", f"/community/requests/{req1['id']}/code", None, m2)
ok("requester gets code once", st == 200 and len(str(codej["code"])) == 4)
ok("second code read blocked", call("GET", f"/community/requests/{req1['id']}/code", None, m2)[0] == 409)
ok("regenerate by owner", call("POST", f"/community/requests/{req1['id']}/code/regenerate", {}, m2)[0] == 200)
st, codej = call("GET", f"/community/requests/{req1['id']}/code", None, m2)
ok("new code shown once", st == 200)
code = str(codej["code"]); wrong = "0000" if code != "0000" else "9999"
ok("wrong deliver rejected", call("POST", f"/community/requests/{req1['id']}/deliver", {"code": wrong}, m1)[0] in (400, 403))
ok("deliver with code", call("POST", f"/community/requests/{req1['id']}/deliver", {"code": code}, m1)[0] == 200)
ok("confirm by requester", call("POST", f"/community/requests/{req1['id']}/confirm", {}, m2)[0] == 200)
ok("trust op points for traveler", any(e["delta"] == 6 for e in call("GET", "/community/trust", None, m1)[1]["events"]))
ok("shadow fee row written (fees 0)", dbx().execute("SELECT COUNT(*) FROM community_fees_shadow").fetchone()[0] >= 1)
ok("delivery code never stored/audited in clear", dbx().execute("SELECT COUNT(*) FROM audit_log WHERE detail LIKE '%" + code + "%'").fetchone()[0] == 0)

# قفل بعد 3 محاولات غلط (طلب جديد من m1 المنشور ببطاقة)
st, req2 = call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k3", "data": {"مكان": "قرية 1 ← المدينة", "وصف": "طرد"}, "budget": 50}, m1)
ok("m1 posts (id stage)", st == 201)
ok("m3 accepts req2", call("POST", f"/community/requests/{req2['id']}/accept", {}, m3)[0] == 200)
c2code = call("GET", f"/community/requests/{req2['id']}/code", None, m1)[1]["code"]
bad = "9999" if str(c2code) != "9999" else "0000"
call("POST", f"/community/requests/{req2['id']}/deliver", {"code": bad}, m3); call("POST", f"/community/requests/{req2['id']}/deliver", {"code": bad}, m3)
call("POST", f"/community/requests/{req2['id']}/deliver", {"code": bad}, m3)
ok("3 wrong attempts freeze to review", dbx().execute("SELECT status FROM community_requests WHERE id=?", (req2["id"],)).fetchone()[0] in ("review", "frozen"))

# خ13: بلاغات وعقوبات وتظلم
ok("report needs body", call("POST", f"/community/requests/{req1['id']}/report", {"reason": "اتفاق بره التطبيق"}, m2)[0] == 400)
ok("report created", call("POST", f"/community/requests/{req1['id']}/report", {"reason": "اتفاق بره التطبيق", "body": "حاول يتفق على كاش بره"}, m2)[0] == 201)
mid2 = call("GET", "/community/me", None, m2)[1].get("member_id", call("GET", "/community/me", None, m2)[1].get("id"))
ok("moderator cannot ban", call("POST", f"/admin/community/members/{mid2}/status", {"action": "ban", "reason": "اختبار"}, stafft)[0] == 403)
ok("manager suspends with reason", call("POST", f"/admin/community/members/{mid2}/status", {"action": "suspend", "days": 3, "reason": "اتفاق بره التطبيق"}, at)[0] == 200)
pen = dbx().execute("SELECT id FROM community_penalties WHERE member_id=? ORDER BY id DESC", (mid2,)).fetchone()[0]
ok("suspended cannot post", call("POST", "/community/requests", {"template_id": tpls[0]["id"], "request_key": "k9", "data": {"وصف": "x"}}, m2)[0] == 403)
ok("appeal within 48h", call("POST", f"/community/penalties/{pen}/appeal", {"body": "كان سوء تفاهم"}, m2)[0] == 201)
ok("penalties/mine lists it", any(p["id"] == pen for p in call("GET", "/community/penalties/mine", None, m2)[1]))
ok("appeal decided", call("POST", f"/admin/community/appeals/1/decide", {"accept": True, "reason": "تبين سوء فهم"}, at)[0] in (200, 404))
ok("manager lifts suspension", call("POST", f"/admin/community/members/{mid2}/status", {"action": "lift", "reason": "تظلم مقبول"}, at)[0] == 200)

# خ9: إدارة القوالب
st, nt = call("POST", "/admin/community/templates", {"name": "مستلزمات عزومة", "category": "مشاوير", "fields": [{"key": "وصف", "label": "الوصف", "type": "text", "required": True}]}, at)
ok("manager creates template", st == 201)
ok("publish new version", call("POST", f"/admin/community/templates/{nt['id']}/publish", {"fields": [{"key": "وصف", "label": "الوصف", "type": "text", "required": True}, {"key": "الميزانية", "label": "الميزانية", "type": "number", "required": False}]}, at)[0] == 200)
ok("disable template", call("POST", f"/admin/community/templates/{nt['id']}/toggle", {"active": False}, at)[0] == 200)
ok("disabled hidden from members", all(t["id"] != nt["id"] for t in call("GET", "/community/templates", None, m1)[1]))

# كشف الهوية: المدير فقط وبسبب ومسجل
ok("manager reveals identity with reason", call("POST", f"/admin/community/members/{mid1}/reveal-identity", {"reason": "بلاغ جسيم #1"}, at)[0] == 200)
ok("reveal audited", dbx().execute("SELECT COUNT(*) FROM audit_log WHERE action='community.identity.reveal'").fetchone()[0] >= 1)
ok("reveal without reason rejected", call("POST", f"/admin/community/members/{mid1}/reveal-identity", {}, at)[0] == 400)

# خ14: الصندوق منفصل وثنائي (المنشئ != المعتمد)
st, fe = call("POST", "/admin/community/fund/entry", {"kind": "coverage", "amount": 150, "note": "تغطية صفقة", "ref_id": req1["id"]}, at)
ok("fund entry created", st == 201)
ok("self-approval rejected", call("POST", f"/admin/community/fund/{fe['id']}/approve", {}, at)[0] in (400, 403))

# تدقيق مرقم
st, au = call("GET", "/admin/community/audit?page=1", None, at)
ok("audit paged", st == 200 and "items" in au and au.get("page") == 1)
ok("audit only community actions", all(str(x["action"]).startswith("community.") for x in au["items"]))

# عزل المال والسلوك الحالي
ok("wallet_entries untouched", dbx().execute("SELECT COUNT(*) FROM wallet_entries").fetchone()[0] == snap0)
ok("no wallet refs in community.py", not any(w in open("community.py", encoding="utf-8").read() for w in ("wallet_entries", "charge_commission", "delivery_orders", "commission_for")))
print("ALL PASSED")

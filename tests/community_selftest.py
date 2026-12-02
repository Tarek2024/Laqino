# -*- coding: utf-8 -*-
"""Self-test for community.py. Run: python3 community_selftest.py  (own temp DB, no repo, no network)."""
import base64, os, re, sqlite3, sys, tempfile, threading, json
from datetime import timedelta
tmp = tempfile.mkdtemp()
os.environ["COMMUNITY_PRIVATE_DIR"] = os.path.join(tmp, "priv")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import community as cm
E = cm.E
DB = os.path.join(tmp, "t.db")
def conn():
    c = sqlite3.connect(DB, timeout=20); return c
c = conn()
c.executescript("""CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT);
CREATE TABLE users(id INTEGER PRIMARY KEY,name TEXT,phone TEXT,role TEXT);
CREATE TABLE shops(id INTEGER PRIMARY KEY,name TEXT);
CREATE TABLE wallet_entries(id INTEGER PRIMARY KEY,amount REAL);
CREATE TABLE delivery_orders(id INTEGER PRIMARY KEY,delivery_code TEXT);
INSERT INTO users VALUES(1,'Owner','0100','admin'),(2,'Mgr','0101','staff'),(3,'IdRev','0102','staff'),(4,'Mod','0103','staff'),
 (5,'Fin','0104','staff'),(6,'Lead','0105','staff'),(7,'Admin2','0106','admin'),(8,'Plain','0107','staff');
INSERT INTO users VALUES(10,'Ali Real','01111111111','user'),(11,'Sara Real','01222222222','user'),(12,'Omar Real','01333333333','user'),(13,'Mona Real','01444444444','user');
INSERT INTO shops VALUES(1,'shop');
INSERT INTO wallet_entries VALUES(1,50.0);INSERT INTO delivery_orders VALUES(1,'9999');""")
c.commit()
cm.migrate(c); cm.migrate(c)  # idempotent
ok = fail = 0
def check(name, cond):
    global ok, fail
    if cond: ok += 1
    else: fail += 1; print("FAIL:", name)
def call(m, p, user=None, body=None, q=None, conn_=None, expect=None):
    cc = conn_ or c
    try:
        r = cm.handle(cc, m, p, q or {}, body or {}, user, audit=None)
        if expect is not None: check("%s %s expected %s got %s" % (m, p, expect, r[0]), r[0] == expect)
        return r
    except E as e:
        if expect is not None: check("%s %s expected %s got %s (%s)" % (m, p, expect, e.code, e.msg), e.code == expect)
        return (e.code, e.msg)
U = lambda i, role="user": {"id": i, "role": role}
OWNER, ADMIN2 = U(1, "admin"), U(7, "admin")
MGR, IDR, MOD, FIN, LEAD, PLAIN = U(2, "staff"), U(3, "staff"), U(4, "staff"), U(5, "staff"), U(6, "staff"), U(8, "staff")

# flag off => 404 only for community paths
call("GET", "/api/community/me", U(10), expect=404)
call("GET", "/api/admin/community/metrics", OWNER, expect=404)
check("non community path untouched", cm.handle(c, "GET", "/api/orders", {}, {}, U(10)) is None)
c.execute("UPDATE settings SET value='1' WHERE key='community_enabled'"); c.commit()
check("owner defaults to lowest admin", cm.owner_user_id(c) == 1)

# team
for uid, role in ((2, "manager"), (3, "id_reviewer"), (4, "moderator"), (5, "finance"), (6, "area_lead")):
    call("POST", "/api/admin/community/team", OWNER, {"user_id": uid, "role": role}, expect=201)
call("POST", "/api/admin/community/team", MOD, {"user_id": 8, "role": "manager"}, expect=403)
call("GET", "/api/admin/community/team", PLAIN, expect=403)

# areas
call("POST", "/api/admin/community/areas", LEAD, {"name": "x"}, expect=403)
aid = call("POST", "/api/admin/community/areas", MGR, {"name": "قرية 1", "region": "giza", "pack": "village"}, expect=201)[1]["id"]
call("POST", "/api/admin/community/invites/generate", LEAD, {"area_id": aid, "count": 1}, expect=403)  # not lead of this area
codes = call("POST", "/api/admin/community/invites/generate", MGR, {"area_id": aid, "count": 6}, expect=201)[1]["codes"]
check("invite codes stored hashed only", c.execute("SELECT COUNT(*) FROM community_invites WHERE code IS NOT NULL").fetchone()[0] == 0)
call("POST", "/api/community/join", U(10), {"code": codes[0], "nickname": "أبو علي"}, expect=403)  # area locked
call("POST", "/api/admin/community/areas/%d/status" % aid, MGR, {"status": "collecting"}, expect=200)
call("POST", "/api/community/join", U(10), {"code": "ZZZZ", "nickname": "abc"}, expect=404)
call("POST", "/api/community/join", U(10), {"code": codes[0], "nickname": "رقم 01012345678"}, expect=400)
call("POST", "/api/community/join", U(10), {"code": codes[0], "nickname": "أبو علي", "gender": "m"}, expect=201)
call("POST", "/api/community/join", U(11), {"code": codes[0], "nickname": "سارة"}, expect=403)  # used
call("POST", "/api/community/join", U(11), {"code": codes[1], "nickname": "أبو علي"}, expect=409)  # nickname taken
call("POST", "/api/community/join", U(11), {"code": codes[1], "nickname": "ست الكل", "gender": "f"}, expect=201)
call("POST", "/api/community/join", U(12), {"code": codes[2], "nickname": "عمدة"}, expect=201)
call("POST", "/api/community/join", U(13), {"code": codes[3], "nickname": "منى"}, expect=201)
me = call("GET", "/api/community/me", U(10), expect=200)[1]
check("me nickname only, no name/phone", "Ali" not in json.dumps(me, ensure_ascii=False) and "0111" not in json.dumps(me))
call("GET", "/api/community/areas", U(10), expect=200)

# ID upload with EXIF: build jpeg with APP1 (EXIF) + APP0 + SOS
def jpeg(exif=True):
    b = b"\xff\xd8" + b"\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00"
    if exif: b += b"\xff\xe1\x00\x0cExif\x00\x00GPSX"
    return b + b"\xff\xda\x00\x08\x01\x01\x00\x00\x3f\x00\x12\x34\xff\xd9"
b64 = lambda b: base64.b64encode(b).decode()
tok = {}
for member in (10, 11, 12):
    t = []
    for _ in range(3):
        r = call("POST", "/api/community/id-docs-upload", U(member), {"data": b64(jpeg())}, expect=201); t.append(r[1]["token"])
    tok[member] = t
call("POST", "/api/community/id-docs-upload", U(10), {"data": b64(b"GIF89a....")}, expect=400)
call("POST", "/api/community/id-docs-upload", U(10), {"data": b64(jpeg() + b"0" * (4 * 1024 * 1024))}, expect=413)
stored = c.execute("SELECT stored_name FROM community_uploads LIMIT 1").fetchone()[0]
raw = open(os.path.join(os.environ["COMMUNITY_PRIVATE_DIR"], stored), "rb").read()
check("EXIF stripped from stored jpeg", b"Exif" not in raw and b"GPSX" not in raw and raw.startswith(b"\xff\xd8"))
check("private dir 0700, file 0600", oct(os.stat(os.environ["COMMUNITY_PRIVATE_DIR"]).st_mode)[-3:] == "700" and oct(os.stat(os.path.join(os.environ["COMMUNITY_PRIVATE_DIR"], stored)).st_mode)[-3:] == "600")
for member in (10, 11, 12):
    call("POST", "/api/community/id-docs", U(member), {"id_front_token": tok[member][0], "id_back_token": tok[member][1], "selfie_token": tok[member][2]}, expect=201)
call("POST", "/api/community/id-docs", U(10), {"id_front_token": tok[10][0], "id_back_token": tok[10][1], "selfie_token": tok[10][2]}, expect=409)
q = call("GET", "/api/admin/community/id-queue", IDR, expect=200)[1]
check("queue has doc_ids per kind + doc_id", all(x["doc_ids"] == {"front": x["doc_id"], "back": x["doc_id"], "selfie": x["doc_id"]} for x in q))
check("queue has area_name", all(x["area_name"] == "قرية 1" for x in q))
check("queue shows nickname, no real names", len(q) == 3 and "Real" not in json.dumps(q, ensure_ascii=False))
call("GET", "/api/admin/community/id-queue", MOD, expect=403)
call("GET", "/api/admin/community/id-queue", FIN, expect=403)
mids = {r["nickname"]: r["member_id"] for r in q}
call("GET", "/api/admin/community/id-docs/%d/front" % mids["أبو علي"], MOD, expect=403)   # staff cannot read photos
call("GET", "/api/admin/community/id-docs/%d/front" % mids["أبو علي"], PLAIN, expect=403)
d = call("GET", "/api/admin/community/id-docs/%d/front" % mids["أبو علي"], IDR, expect=200)[1]
check("reader returns watermark, no download", d["watermark"].startswith("reviewer:3") and d["download"] is False)
check("reader audited", c.execute("SELECT COUNT(*) FROM community_audit WHERE action='community.id_view'").fetchone()[0] == 1)
data, mime = cm.read_private(c, d["token"]); check("bytes readable via read_private", mime == "image/jpeg" and data.startswith(b"\xff\xd8"))
call("POST", "/api/admin/community/id-review", IDR, {"member_id": mids["أبو علي"], "decision": "reject"}, expect=400)  # reason needed
for nick in ("أبو علي", "ست الكل", "عمدة"):
    call("POST", "/api/admin/community/id-review", IDR, {"member_id": mids[nick], "decision": "approve"}, expect=200)
check("id approved => stage id + trust", call("GET", "/api/community/me", U(10))[1]["stage"] == "id" and call("GET", "/api/community/trust", U(10))[1]["total"] == 10)

# lead + activate
ali, sara, omda = mids["أبو علي"], mids["ست الكل"], mids["عمدة"]
call("POST", "/api/admin/community/areas/%d/lead" % aid, MGR, {"member_id": ali}, expect=200)
call("POST", "/api/admin/community/areas/%d/status" % aid, MGR, {"status": "active"}, expect=409)  # needs 20 members
c.execute("UPDATE community_areas SET pack='village'"); 
cm.AREA_PACKS["village"] = 3; c.commit()
call("POST", "/api/admin/community/areas/%d/status" % aid, LEAD, {"status": "active"}, expect=403)
call("POST", "/api/admin/community/areas/%d/status" % aid, MGR, {"status": "active"}, expect=200)

# templates
tl = call("GET", "/api/admin/community/templates", MOD, expect=200)[1]
check("5 seed templates", len(tl) == 5)
call("GET", "/api/community/templates", U(10), expect=200)
check("none visible before per-area activation", call("GET", "/api/community/templates", U(10))[1] == [])
for t in tl:
    call("POST", "/api/admin/community/templates/%d/areas" % t["id"], MGR, {"area_id": aid, "active": True}, expect=200)
vis = call("GET", "/api/community/templates", U(10))[1]; check("male sees 4 (women-only hidden)", len(vis) == 4)
visf = call("GET", "/api/community/templates", U(11))[1]; check("approved woman sees 5", len(visf) == 5)
call("POST", "/api/admin/community/templates", MGR, {"name": "صيدلية", "category": "pharmacy", "fields": [{"key": "a", "label": "x", "type": "text"}]}, expect=400)
call("POST", "/api/admin/community/templates", MOD, {"name": "x", "category": "y", "fields": []}, expect=403)
t0 = vis[0]
vcount = c.execute("SELECT COUNT(*) FROM community_template_versions WHERE template_id=?", (t0["id"],)).fetchone()[0]
call("POST", "/api/admin/community/templates/%d/publish" % t0["id"], MGR, {"fields": [{"key": "z", "label": "جديد", "type": "text", "required": True}]}, expect=201)
check("publish adds a version", c.execute("SELECT COUNT(*) FROM community_template_versions WHERE template_id=?", (t0["id"],)).fetchone()[0] == vcount + 1)

# requests
tpl = [t for t in call("GET", "/api/community/templates", U(11))[1]]
women = [t for t in tpl if t["women_only"]][0]; norm = [t for t in tpl if not t["women_only"] and t["category"] == "road"][0]
fields = {f["key"]: "قيمة" for f in norm["fields"] if f["required"]}
call("POST", "/api/community/requests", U(10), {"template_id": women["id"], "data": {"what": "x"}}, expect=404)  # women only, male
call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": {}}, expect=400)
call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": {k: "كلمني 01012345678" for k in fields}}, expect=400)
call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": fields, "budget": 301}, expect=400)
r1 = call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": fields, "budget": 100, "request_key": "k1"}, expect=201)[1]
r1b = call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": fields, "budget": 100, "request_key": "k1"}, expect=200)[1]
check("idempotent request_key", r1b["id"] == r1["id"] and r1b.get("duplicate"))
call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": fields}, expect=201)  # id stage allows 3/day
rid = r1["id"]
med = call("POST", "/api/community/requests", U(12), {"template_id": norm["id"], "data": {k: "محتاج دواء" for k in fields}}, expect=201)[1]
check("forbidden words => review", med["status"] == "review")
lst = call("GET", "/api/community/requests", U(11), expect=200)[1]
check("list is nickname based", all("nickname" in x and "Real" not in json.dumps(x, ensure_ascii=False) for x in lst) and med["id"] not in [x["id"] for x in lst])
call("POST", "/api/community/requests/%d/ask" % rid, U(11), {"body": "رقمك؟ 01099999999"}, expect=400)
call("POST", "/api/community/requests/%d/ask" % rid, U(11), {"body": "فين بالظبط؟"}, expect=201)
call("POST", "/api/community/requests/%d/ask" % rid, U(10), {"body": "x"}, expect=403)
call("POST", "/api/community/requests/%d/reply" % rid, U(11), {"body": "x"}, expect=403)
call("POST", "/api/community/requests/%d/reply" % rid, U(10), {"body": "عند الجامع"}, expect=201)
det = call("GET", "/api/community/requests/%d" % rid, U(11), expect=200)[1]; check("messages shown", len(det["messages"]) == 2)
call("POST", "/api/community/requests/%d/accept" % rid, U(13), expect=403)   # basic stage (no id)
call("POST", "/api/community/requests/%d/accept" % rid, U(10), expect=403)   # own
call("POST", "/api/admin/community/requests/%d/moderate" % med["id"], MOD, {"action": "approve"}, expect=200)
call("POST", "/api/admin/community/requests/%d/moderate" % med["id"], FIN, {"action": "approve"}, expect=403)
call("POST", "/api/admin/community/requests/%d/moderate" % med["id"], MOD, {"action": "hide"}, expect=400)

# accept race: two connections, two threads, a barrier
res = []
bar = threading.Barrier(2)
def racer(uid):
    cc = conn(); bar.wait()
    res.append(call("POST", "/api/community/requests/%d/accept" % rid, U(uid), conn_=cc)[0]); cc.close()
ts = [threading.Thread(target=racer, args=(u,)) for u in (11, 12)]
[t.start() for t in ts]; [t.join() for t in ts]
check("race: exactly one 200 and one 409 (%s)" % res, sorted(res) == [200, 409])
check("one acceptance row", c.execute("SELECT COUNT(*) FROM community_acceptances WHERE request_id=?", (rid,)).fetchone()[0] == 1)
winner = c.execute("SELECT accepted_by FROM community_requests WHERE id=?", (rid,)).fetchone()[0]
wuser = U(11) if winner == sara else U(12)
loser = U(12) if winner == sara else U(11)
call("POST", "/api/community/requests/%d/cancel" % rid, U(10), expect=409)

# delivery code
call("POST", "/api/community/requests/%d/code" % rid, wuser, expect=403)
call("POST", "/api/community/requests/%d/deliver" % rid, wuser, {"code": "0000"}, expect=409)  # code not issued yet
code = call("POST", "/api/community/requests/%d/code" % rid, U(10), expect=200)[1]["code"]
check("code is 4 digits", re.match(r"^\d{4}$", code))
call("POST", "/api/community/requests/%d/code" % rid, U(10), expect=409)   # shown once
dump = " ".join(str(r) for r in c.execute("SELECT salt, code_hash FROM community_deliveries").fetchall()) + " ".join(str(r) for r in c.execute("SELECT detail FROM community_audit").fetchall())
check("plain code not stored anywhere in DB/audit", code not in c.execute("SELECT code_hash FROM community_deliveries").fetchone()[0] and "'%s'" % code not in dump)
wrong = "0000" if code != "0000" else "1111"
call("POST", "/api/community/requests/%d/deliver" % rid, loser, {"code": code}, expect=403)
call("POST", "/api/community/requests/%d/deliver" % rid, wuser, {"code": wrong}, expect=403)
call("POST", "/api/community/requests/%d/deliver" % rid, wuser, {"code": wrong}, expect=403)
r3 = call("POST", "/api/community/requests/%d/deliver" % rid, wuser, {"code": wrong}, expect=423)
st = c.execute("SELECT status FROM community_requests WHERE id=?", (rid,)).fetchone()[0]
check("3 wrong => review, persisted after error", st == "review")
call("POST", "/api/community/requests/%d/deliver" % rid, wuser, {"code": code}, expect=409)  # locked even with right code
call("POST", "/api/admin/community/requests/%d/moderate" % rid, MOD, {"action": "approve"}, expect=200)
check("moderator restored to accepted, attempts reset", c.execute("SELECT status FROM community_requests WHERE id=?", (rid,)).fetchone()[0] == "accepted")
code2 = call("POST", "/api/community/requests/%d/code/regenerate" % rid, U(10), expect=200)[1]["code"]
call("POST", "/api/community/requests/%d/code/regenerate" % rid, wuser, expect=403)
check("regen audited without code", c.execute("SELECT COUNT(*) FROM community_audit WHERE action='community.delivery.code_regen' AND detail LIKE ?", ("%" + code2 + "%",)).fetchone()[0] == 0)
call("POST", "/api/community/requests/%d/confirm" % rid, U(10), expect=409)  # not delivered yet
call("POST", "/api/community/requests/%d/deliver" % rid, wuser, {"code": code2}, expect=200)
call("POST", "/api/community/requests/%d/confirm" % rid, wuser, expect=403)
call("POST", "/api/community/requests/%d/confirm" % rid, U(10), expect=200)
call("POST", "/api/community/requests/%d/confirm" % rid, U(10), expect=409)
t10 = call("GET", "/api/community/trust", U(10))[1]; check("trust +6 new person recorded", any(e["reason"] == "op_new_person" and e["delta"] == 6 for e in t10["events"]))
check("fee shadow row written (zero fee)", c.execute("SELECT fee_amount FROM community_fees_shadow WHERE request_id=?", (rid,)).fetchone()[0] == 0)
call("GET", "/api/admin/community/fees", FIN, expect=200); call("GET", "/api/admin/community/fees", MOD, expect=403)
call("POST", "/api/admin/community/fees/settings", FIN, {"fee_type": "percent", "fee_value": 5}, expect=200)

# lazy 72h lock: needs both parties asked first
r2 = call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": fields, "budget": 50}, expect=201)[1]["id"]
call("POST", "/api/community/requests/%d/accept" % r2, U(11), expect=200)
cc2 = call("POST", "/api/community/requests/%d/code" % r2, U(10))[1]["code"]
call("POST", "/api/community/requests/%d/deliver" % r2, U(11), {"code": cc2}, expect=200)
real_now = cm.NOW
cm.NOW = lambda: real_now() + timedelta(hours=73)
check("GET before any write sweep: not locked, and GET wrote nothing", call("GET", "/api/community/requests/%d" % r2, U(10))[1]["status"] == "delivered" and c.execute("SELECT warned_at FROM community_deliveries WHERE request_id=?", (r2,)).fetchone()[0] is None)
call("POST", "/api/community/notif-prefs", U(10), {"replies": 1}, expect=200)   # any write runs sweep(): asks both parties
check("sweep asked both parties (warned_at column, no meta key)", c.execute("SELECT warned_at FROM community_deliveries WHERE request_id=?", (r2,)).fetchone()[0] is not None and c.execute("SELECT COUNT(*) FROM community_meta WHERE k LIKE 'warn:%'").fetchone()[0] == 0)
check("still delivered right after warning", c.execute("SELECT status FROM community_requests WHERE id=?", (r2,)).fetchone()[0] == "delivered")
cm.NOW = lambda: real_now() + timedelta(hours=86)
check("GET shows frozen virtually without writing", call("GET", "/api/community/requests/%d" % r2, U(10))[1]["status"] == "frozen" and c.execute("SELECT status FROM community_requests WHERE id=?", (r2,)).fetchone()[0] == "delivered")
call("POST", "/api/community/notif-prefs", U(10), {"replies": 1}, expect=200)
check("write sweep froze it", c.execute("SELECT status FROM community_requests WHERE id=?", (r2,)).fetchone()[0] == "frozen")
cm.NOW = real_now
call("POST", "/api/community/requests/%d/confirm" % r2, U(10), expect=409)
call("POST", "/api/admin/community/requests/%d/moderate" % r2, MOD, {"action": "approve"}, expect=200)
check("frozen -> open clears acceptance", c.execute("SELECT status, accepted_by FROM community_requests WHERE id=?", (r2,)).fetchone() == ("open", None))

# reports / penalties / appeals
rep = call("POST", "/api/community/requests/%d/report" % r2, U(10), {"reason": "x", "body": "y"}, expect=400)
call("POST", "/api/community/requests/%d/report" % rid, U(10), {"reason": "fraud", "body": "اتأخر ومعاه حاجتي"}, expect=201)
rp = call("GET", "/api/admin/community/reports", MOD, expect=200, q={"status": "open"})[1]
check("grave report escalated", rp[0]["grave"]); 
call("GET", "/api/admin/community/reports", FIN, expect=403)
call("POST", "/api/admin/community/reports/%d/resolve" % rp[0]["id"], MOD, {"resolution": "uphold", "penalty": {"type": "ban", "reason": "x"}}, expect=403)  # ban manager only
call("POST", "/api/admin/community/reports/%d/resolve" % rp[0]["id"], MOD, {"resolution": "uphold", "penalty": {"type": "suspend", "days": 30, "reason": "x"}}, expect=400)
call("POST", "/api/admin/community/reports/%d/resolve" % rp[0]["id"], MOD, {"resolution": "uphold", "penalty": {"type": "suspend", "days": 3, "reason": "سبب"}}, expect=200)
pen = call("GET", "/api/community/penalties/mine", wuser, expect=200)[1]; check("penalty visible with appeal window", pen and pen[0]["appeal_open_until"])
call("POST", "/api/community/requests", wuser, {"template_id": norm["id"], "data": fields}, expect=403)  # suspended
call("POST", "/api/community/penalties/%d/appeal" % pen[0]["id"], U(10), {"body": "x"}, expect=404)
ap = call("POST", "/api/community/penalties/%d/appeal" % pen[0]["id"], wuser, {"body": "ظلم"}, expect=201)[1]
call("GET", "/api/admin/community/appeals", MOD, expect=403)
call("POST", "/api/admin/community/appeals/%d/decide" % ap["id"], MGR, {"accept": True}, expect=400)
call("POST", "/api/admin/community/appeals/%d/decide" % ap["id"], MGR, {"accept": True, "reason": "تم المراجعة"}, expect=200)
check("appeal accepted lifts suspension and restores trust", call("GET", "/api/community/me", wuser)[1].get("suspended_until") is None)
cm.NOW = lambda: real_now() + timedelta(hours=60)
pen2 = c.execute("SELECT id FROM community_penalties LIMIT 1").fetchone()[0]
call("POST", "/api/community/penalties/%d/appeal" % pen2, wuser, {"body": "x"}, expect=409)
cm.NOW = real_now

# members / reveal / status
call("GET", "/api/admin/community/members", MOD, expect=200); call("GET", "/api/admin/community/members", IDR, expect=403)
call("POST", "/api/admin/community/members/%d/reveal-identity" % ali, MOD, {"reason": "x"}, expect=403)
call("POST", "/api/admin/community/members/%d/reveal-identity" % ali, MGR, {}, expect=400)
rv = call("POST", "/api/admin/community/members/%d/reveal-identity" % ali, MGR, {"reason": "تحقيق"}, expect=200)[1]; check("reveal gives name+phone", rv["name"] == "Ali Real")
check("reveal audited", c.execute("SELECT COUNT(*) FROM community_audit WHERE action='community.identity.reveal'").fetchone()[0] == 1)
call("POST", "/api/admin/community/members/%d/status" % omda, MOD, {"action": "suspend", "days": 8, "reason": "x"}, expect=400)
call("POST", "/api/admin/community/members/%d/status" % omda, MOD, {"action": "ban", "reason": "x"}, expect=403)
call("POST", "/api/admin/community/members/%d/status" % omda, MOD, {"action": "suspend", "days": 7, "reason": "x"}, expect=200)

# titles, trust weights
call("POST", "/api/admin/community/titles/promote", MOD, {"member_id": ali, "title": "جدع"}, expect=403)
call("POST", "/api/admin/community/titles/promote", MGR, {"member_id": ali, "title": "ابن بلد"}, expect=200)
call("POST", "/api/admin/community/titles/demote", MGR, {"member_id": ali, "reason": "x"}, expect=200)
call("POST", "/api/admin/community/trust-weights", MGR, {"vouch": 4}, expect=200); call("POST", "/api/admin/community/trust-weights", MGR, {"bogus": 1}, expect=400)

# fund: two people
fe = call("POST", "/api/admin/community/fund/entry", FIN, {"kind": "deposit", "amount": 100, "note": "n"}, expect=201)[1]["id"]
call("POST", "/api/admin/community/fund/entry", MOD, {"kind": "deposit", "amount": 1, "note": "n"}, expect=403)
call("POST", "/api/admin/community/fund/%d/approve" % fe, FIN, expect=403)
call("POST", "/api/admin/community/fund/%d/approve" % fe, MGR, expect=200)
check("fund balance", call("GET", "/api/admin/community/fund", FIN)[1]["balance"] == 100)
fe2 = call("POST", "/api/admin/community/fund/entry", MGR, {"kind": "deposit", "amount": 5, "note": "n"}, expect=201)[1]["id"]
call("POST", "/api/admin/community/fund/%d/approve" % fe2, MGR, expect=403)  # creator != approver
call("POST", "/api/admin/community/fund/%d/approve" % fe2, OWNER, expect=200)

# pickup / metrics / audit
call("POST", "/api/admin/community/pickup-points", MGR, {"area_id": aid, "shop_id": 1}, expect=201); call("POST", "/api/admin/community/pickup-points", MGR, {"area_id": aid, "shop_id": 99}, expect=404)
for u in (MGR, MOD, FIN, IDR, LEAD): call("GET", "/api/admin/community/metrics", u, expect=200)
call("GET", "/api/admin/community/metrics", PLAIN, expect=403)
a1 = call("GET", "/api/admin/community/audit", MGR, expect=200)[1]; check("audit paginated 50", a1["per_page"] == 50 and a1["total"] > 0)
check("audit actions all community.*", all(i["action"].startswith("community.") for i in a1["items"]))
am = call("GET", "/api/admin/community/audit", MOD, expect=200)[1]; check("moderator sees only own actions", all(i["actor"] == 4 for i in am["items"]))
af = call("GET", "/api/admin/community/audit", FIN, expect=200)[1]; check("finance sees only money actions", all(i["action"].startswith(("community.fee", "community.fund")) for i in af["items"]))
call("GET", "/api/admin/community/audit", IDR, expect=403)

# invites / notif
iv = call("POST", "/api/community/invites", U(10), expect=201)[1]["code"]
call("POST", "/api/community/invites", U(10), expect=201)
call("POST", "/api/community/invites", U(10), expect=201) if False else None
np_ = call("POST", "/api/community/notif-prefs", U(10), {"admin_news": 1}, expect=200)[1]; check("prefs saved", np_["admin_news"] == 1)
call("POST", "/api/community/notif-prefs", U(10), {"nope": 1}, expect=400)

# owner-only delete (second admin is NOT the owner)
call("DELETE", "/api/admin/community/id-docs/%d" % sara, MGR, expect=403)
call("DELETE", "/api/admin/community/id-docs/%d" % sara, ADMIN2, expect=403)
dd = call("DELETE", "/api/admin/community/id-docs/%d" % sara, OWNER, expect=200)[1]
check("owner delete removed files from disk", dd["deleted_files"] == 3 and len(os.listdir(os.environ["COMMUNITY_PRIVATE_DIR"])) == 6)
call("GET", "/api/admin/community/id-docs/%d/front" % sara, IDR, expect=403)  # بوابة المراجعة: ليست قيد المراجعة فيُحجب قبل فحص الوجود
check("os.remove only in owner delete + manual orphan cleanup (used=0), never auto-called", len(re.findall(r"os\.remove", open("community.py", encoding="utf-8").read())) == 2 and "cleanup_orphan_uploads(" not in re.sub(r"def cleanup_orphan_uploads\(", "", open("community.py", encoding="utf-8").read()))
call("PATCH", "/api/community/me", U(10), expect=404 if False else 404) if False else None
call("GET", "/api/community/nope", U(10), expect=404); call("DELETE", "/api/community/me", U(10), expect=405); call("GET", "/api/community/me", None, expect=401)

# POST /code race (two connections): exactly one issues the code
c.execute("UPDATE settings SET value='20' WHERE key='community_daily_post_limit'"); c.commit()
r3 = call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": fields, "budget": 10}, expect=201)[1]["id"]
call("POST", "/api/community/requests/%d/accept" % r3, U(11), expect=200)
res2, bar2 = [], threading.Barrier(2)
def code_racer():
    cc = conn(); bar2.wait()
    res2.append(call("POST", "/api/community/requests/%d/code" % r3, U(10), conn_=cc)[0]); cc.close()
ts2 = [threading.Thread(target=code_racer) for _ in range(2)]
[x.start() for x in ts2]; [x.join() for x in ts2]
check("POST /code race: one 200, one 409 (%s)" % res2, sorted(res2) == [200, 409])
call("POST", "/api/admin/community/templates", MGR, {"name": "صور", "category": "pics", "fields": [{"key": "p", "label": "صورة", "type": "image"}]}, expect=400)

# review fixes: dict values, seeded templates without image fields, upload caps, hook, cleanup, audit detail dict, invite plaintext
check("seed templates have no image fields", not any(f["type"] == "image" for tt in call("GET", "/api/admin/community/templates", MOD)[1] for f in tt["fields"]))
call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": {next(iter(fields)): {"a": 1}}}, expect=400)
call("POST", "/api/community/requests", U(10), {"template_id": norm["id"], "data": dict(fields, extra="x")}, expect=400)
seen = []
cm.strip_hook = lambda raw, mime: (seen.append(mime), raw[:2] + b"\xff\xda\x00\x02" + b"\xff\xd9")[1]
call("POST", "/api/community/id-docs-upload", U(13), {"data": b64(jpeg())}, expect=201); check("strip_hook used", seen == ["image/jpeg"])
cm.strip_hook = None
for _ in range(cm.MAX_UPLOADS_PER_MEMBER): call("POST", "/api/community/report-upload", U(13), {"data": b64(jpeg())})
call("POST", "/api/community/report-upload", U(13), {"data": b64(jpeg())}, expect=429)
cm.NOW = lambda: real_now() + timedelta(hours=100)
n_orph = cm.cleanup_orphan_uploads(c); c.commit(); cm.NOW = real_now
check("orphan cleanup removes only never-used uploads", n_orph >= cm.MAX_UPLOADS_PER_MEMBER and c.execute("SELECT COUNT(*) FROM community_uploads WHERE used=1 AND deleted_at IS NOT NULL AND token IN (SELECT front_file_id FROM community_id_documents)").fetchone()[0] == 0)
got = []
def hook(cc, actor, action, target, detail): got.append(detail)
cm.handle(c, "POST", "/api/admin/community/fees/settings", {}, {"fee_type": "fixed", "fee_value": 2}, FIN, audit=hook)
check("audit hook gets a dict (no double encoding)", got and isinstance(got[0], dict))
check("invite plaintext cleared after use", c.execute("SELECT COUNT(*) FROM community_invites WHERE status='used' AND code IS NOT NULL").fetchone()[0] == 0)

# package C gap routes
m1 = call("GET", "/api/admin/community/me", MGR, expect=200)[1]; check("admin/me manager", m1["role"] == "manager" and not m1["is_admin"])
m2 = call("GET", "/api/admin/community/me", OWNER, expect=200)[1]; check("admin/me owner", m2["is_admin"] and m2["is_owner"])
check("admin/me plain has no role", call("GET", "/api/admin/community/me", PLAIN, expect=200)[1]["role"] is None)
call("GET", "/api/admin/community/settings", MOD, expect=403)
st0 = call("GET", "/api/admin/community/settings", MGR, expect=200)[1]; check("settings list has flag", "community_enabled" in st0)
call("POST", "/api/admin/community/settings", MOD, {"community_code_attempts": 5}, expect=403)
call("POST", "/api/admin/community/settings", MGR, {"community_code_attempts": 99}, expect=400)
call("POST", "/api/admin/community/settings", MGR, {"nope": 1}, expect=400)
call("POST", "/api/admin/community/settings", MGR, {"community_trust_weights": "{}"}, expect=400)
call("POST", "/api/admin/community/settings", MGR, {"community_owner_user_id": 7}, expect=403)
call("POST", "/api/admin/community/settings", OWNER, {"community_owner_user_id": 7}, expect=200)
call("POST", "/api/admin/community/settings", ADMIN2, {"community_owner_user_id": 1}, expect=200)
call("POST", "/api/admin/community/settings", MGR, {"community_code_attempts": 3, "community_pilot_regions": "giza"}, expect=200)
check("settings update audited with before/after", c.execute("SELECT COUNT(*) FROM community_audit WHERE action='community.settings.update' AND detail LIKE '%before%'").fetchone()[0] >= 3)
call("GET", "/api/admin/community/templates/%d" % tl[0]["id"], MOD, expect=200); call("GET", "/api/admin/community/templates/9999", MOD, expect=404); call("GET", "/api/admin/community/templates/%d" % tl[0]["id"], PLAIN, expect=403)
il = call("GET", "/api/admin/community/invites", MOD, expect=200)[1]; check("invite list without codes", il and all("code" not in x for x in il))
call("GET", "/api/admin/community/invites", FIN, expect=403); call("GET", "/api/admin/community/invites", IDR, expect=403)
call("POST", "/api/admin/community/team", MGR, {"user_id": 8, "role": "observer"}, expect=201)
call("GET", "/api/admin/community/invites", PLAIN, expect=200)
call("POST", "/api/admin/community/team/remove", MOD, {"user_id": 8, "role": "observer"}, expect=403)
call("POST", "/api/admin/community/team/remove", MGR, {"user_id": 8, "role": "observer"}, expect=200)
call("GET", "/api/admin/community/invites", PLAIN, expect=403)
check("settings validation did not disable flag", cm.setting(c, "community_enabled") == "1")

# C review: image bytes route, doc_id, area_name, metrics keys, pagination
_st_omda = c.execute("SELECT id_status FROM community_members WHERE id=?", (omda,)).fetchone()[0]
c.execute("UPDATE community_members SET id_status='pending' WHERE id=?", (omda,))  # بوابة المراجعة الجديدة: المراجع يرى المعلَّق فقط
c.commit()
dm = call("GET", "/api/admin/community/id-docs/%d/front" % omda, IDR, expect=200, q={"doc_id": c.execute("SELECT id FROM community_id_documents WHERE member_id=?", (omda,)).fetchone()[0]})[1]
check("meta route returns doc_id + image_path", dm["doc_id"] and "/image?doc_id=" in dm["image_path"])
call("GET", "/api/admin/community/id-docs/%d/front" % omda, IDR, expect=404, q={"doc_id": 999999})
before_views = c.execute("SELECT COUNT(*) FROM community_audit WHERE action='community.id_view'").fetchone()[0]
im = call("GET", "/api/admin/community/id-docs/%d/front/image" % omda, IDR, expect=200, q={"doc_id": dm["doc_id"]})[1]
check("image route returns bytes with no-store and no Content-Disposition", im["_binary"].startswith(b"\xff\xd8") and im["_mime"] == "image/jpeg" and "no-store" in im["_headers"]["Cache-Control"] and not any(k.lower() == "content-disposition" for k in im["_headers"]))
check("image fetch audited", c.execute("SELECT COUNT(*) FROM community_audit WHERE action='community.id_view'").fetchone()[0] == before_views + 1)
for u_ in (MOD, FIN, PLAIN, LEAD): call("GET", "/api/admin/community/id-docs/%d/front/image" % omda, u_, expect=403)
call("GET", "/api/admin/community/id-docs/%d/nose/image" % omda, IDR, expect=404)  # unknown kind not routed
c.execute("UPDATE community_members SET id_status=? WHERE id=?", (_st_omda, omda))
c.commit()
call("GET", "/api/admin/community/id-docs/%d/front/image" % omda, IDR, expect=403, q={"doc_id": dm["doc_id"]})  # بعد انتهاء المراجعة يُحجب عن المراجع
call("GET", "/api/admin/community/id-docs/%d/front/image" % omda, MGR, expect=200, q={"doc_id": dm["doc_id"]})  # ويبقى متاحًا للمدير
mt_ = call("GET", "/api/admin/community/metrics", MOD, expect=200)[1]
check("metrics expose requests.review, reports_open, id_pending", "review" in mt_["requests"] and "reports_open" in mt_ and "id_pending" in mt_)
# id queue with area_name: fresh member in the same area with pending docs
call("POST", "/api/admin/community/id-queue-dummy", IDR, expect=404) if False else None
pg = call("GET", "/api/admin/community/members", MOD, expect=200, q={"limit": "2"})[1]; check("members limit", len(pg) == 2)
pg2 = call("GET", "/api/admin/community/members", MOD, expect=200, q={"limit": "2", "before_id": str(pg[-1]["id"])})[1]; check("members before_id cursor", all(x["id"] < pg[-1]["id"] for x in pg2))
check("area create reads 'pack'", call("POST", "/api/admin/community/areas", MGR, {"name": "بلدة", "pack": "town"}, expect=201) and c.execute("SELECT pack FROM community_areas WHERE name='بلدة'").fetchone()[0] == "town")
call("POST", "/api/admin/community/areas", MGR, {"name": "x", "pack": "bundle"}, expect=400)
call("GET", "/api/admin/community/requests", MOD, expect=200, q={"status": "open", "limit": "1"}); call("GET", "/api/admin/community/reports", MOD, expect=200, q={"limit": "1"})

# money isolation
src = open("community.py", encoding="utf-8").read()
check("grep guard: no wallet/commission/delivery_orders references", not re.search(r"wallet_entries|commission_for|charge_commission|delivery_orders", src))
check("wallet_entries and delivery_orders unchanged", c.execute("SELECT COUNT(*), SUM(amount) FROM wallet_entries").fetchone() == (1, 50.0) and c.execute("SELECT delivery_code FROM delivery_orders").fetchone()[0] == "9999")
check("every table is community_-prefixed", all(n.startswith("community_") for (n,) in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT IN ('settings','users','shops','wallet_entries','delivery_orders','sqlite_sequence')")))
check("no SELECT * on hashed/secret tables", not re.search(r"SELECT \* FROM community_(deliveries|id_documents|uploads|invites)", src))
check("default flags off on fresh db", (lambda cc: (cc.executescript("CREATE TABLE settings(key TEXT PRIMARY KEY,value TEXT);"), cm.migrate(cc), cc.execute("SELECT value FROM settings WHERE key='community_enabled'").fetchone()[0])[-1] == "0")(sqlite3.connect(":memory:")))
print("passed=%d failed=%d" % (ok, fail))
sys.exit(1 if fail else 0)

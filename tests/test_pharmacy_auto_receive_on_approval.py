import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قرار المالك (7 ديسمبر 2026): الصيدلية المعتمدة بتستقبل الروشتات تلقائيًا، من غير أي إعداد يدوي.
- الاعتماد (status=approved) بيفتح distribution_enabled=1 إلا لو الأدمن قافلها بنفسه.
- backfill إضافي بيفتح المعتمدين المقفولين القدام (بلا سجل أدمن)، وبيسيب اللي الأدمن قافلهم.
- حفظ إعدادات التوزيع ما بيقفلش صيدلية الأدمن مقالش عليها حاجة.
قاعدة مؤقتة حقيقية + سيرفر HTTP حقيقي (نفس المسارات اللي الموبايل واللوحة بيستخدموها)."""
import json, os, tempfile, threading, time, sqlite3, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(prefix="laqino-autojoin-", suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-autojoin-up-")
import server
from http.server import ThreadingHTTPServer
from imgutil import png
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8797), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8797"; DB = os.environ["LAQINO_DB"]


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def sql(q, a=()):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r


ok = lambda n, cond: print(("PASS " if cond else "FAIL ") + n) or (cond or exit(1))

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
rid = int(sql("SELECT id FROM regions WHERE level='markaz' ORDER BY id LIMIT 1")[0][0])
sql("INSERT OR REPLACE INTO region_fees(region_id,fee) VALUES(?,10)", (rid,))


def user(phone, name):
    call("POST", "/register", {"phone": phone, "name": name, "password": "password1"})
    return call("POST", "/login", {"phone": phone, "password": "password1"})[1]["token"]


def pharmacy(phone, name):
    t = user(phone, name)
    call("POST", "/providers/apply", {"name_ar": name, "region_id": rid, "address": "عنوان"}, t)
    return call("GET", "/me", None, t)[1]["id"], t


def flag(pid):
    return sql("SELECT distribution_enabled FROM providers WHERE user_id=?", (pid,))[0][0]


# ================= 1) صيدلية جديدة: اعتماد = استقبال تلقائي، بلا أي إعداد يدوي =================
p1, t1 = pharmacy("01055550001", "صيدلية اعتماد تلقائي")
ok("new pharmacy starts pending", sql("SELECT status FROM providers WHERE user_id=?", (p1,))[0][0] == "pending")
ok("a pending pharmacy is not eligible for distribution", call("GET", "/admin/rx/distribution-mode", None, at)[1]["eligible_pharmacies"] == 0)
call("POST", f"/admin/providers/{p1}/review", {"status": "approved"}, at)
ok("approval enrolls the pharmacy automatically (distribution_enabled=1, zero manual setup)", flag(p1) == 1)
ok("and it is eligible for distribution right away", call("GET", "/admin/rx/distribution-mode", None, at)[1]["eligible_pharmacies"] == 1)

call("POST", "/admin/rx/distribution-mode", {"mode": "auto"}, at)
cust = user("01055550009", "عميل")
fid = call("POST", "/files", {"data": png()}, cust)[1]["id"]
st, created = call("POST", "/medical/prescriptions", {"file_ids": [fid], "region_id": rid, "note": "", "kind": "rx"}, cust)
rxid = created.get("id")
ok("prescription created (%s)" % st, st == 201 and bool(rxid))
ok("the newly approved pharmacy receives the prescription with no manual setup",
   sql("SELECT COUNT(*) FROM prescription_access WHERE prescription_id=? AND provider_id=?", (rxid, p1))[0][0] == 1
   and sql("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND provider_id=? AND state='open'", (rxid, p1))[0][0] == 1)

# ================= 2) صيدلية الأدمن قافلها فعلاً: ما بتستقبلش، والاعتماد ما بيفتحهاش =================
p2, t2 = pharmacy("01055550002", "صيدلية قفلها الأدمن")
call("POST", f"/admin/providers/{p2}/review", {"status": "approved"}, at)
ok("second pharmacy enrolled on approval", flag(p2) == 1)
st, _ = call("POST", f"/admin/providers/{p2}/settings", {"distribution_enabled": 0}, at)
ok("admin can close a pharmacy explicitly (%s)" % st, st == 200 and flag(p2) == 0)
call("POST", f"/admin/providers/{p2}/review", {"status": "suspended"}, at)
call("POST", f"/admin/providers/{p2}/review", {"status": "approved"}, at)
ok("re-approval does NOT reopen a pharmacy the admin closed himself", flag(p2) == 0)
fid2 = call("POST", "/files", {"data": png()}, cust)[1]["id"]
st, created2 = call("POST", "/medical/prescriptions", {"file_ids": [fid2], "region_id": rid, "note": "", "kind": "rx"}, cust)
rx2 = created2.get("id")
ok("the admin-closed pharmacy receives nothing", st == 201 and sql("SELECT COUNT(*) FROM prescription_access WHERE prescription_id=? AND provider_id=?", (rx2, p2))[0][0] == 0)

# ================= 3) حفظ إعدادات التوزيع ما بيقفلش صيدلية الأدمن مقالش عليها حاجة =================
p3, t3 = pharmacy("01055550003", "صيدلية تالتة")
call("POST", f"/admin/providers/{p3}/review", {"status": "approved"}, at)
st, _ = call("POST", "/admin/rx/routing-settings", {"claim_mode": True, "routing_mode": "automatic", "claim_timeout_minutes": 10,
                                                    "total_timeout_minutes": 60, "distribution_regions": [rid],
                                                    "distribution_provider_ids": [p1]}, at)
ok("saving routing settings only opens the selected ones (%s)" % st, st == 200 and flag(p1) == 1)
ok("a pharmacy the admin did not mention in the save is left untouched", flag(p3) == 1)

# ================= 4) backfill للصيدليات القديمة المعتمدة والمقفولة =================
salt = "ab" * 8
legacy = sql("SELECT COALESCE(MAX(id),0)+1 FROM users")[0][0]
c = sqlite3.connect(DB)
c.execute("INSERT INTO users(id,phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,'medical_provider',?,?)",
          (legacy, "01055550004", "صيدلية قديمة", server.hp("password1", salt), salt, rid, int(time.time())))
c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,?,'approved',?,0)",
          (legacy, "صيدلية قديمة", rid, "عنوان", int(time.time())))
c.commit(); c.close()
ok("legacy approved+closed pharmacy starts closed", flag(legacy) == 0)
server.init("01000000000", "AdminPass123")  # إعادة تشغيل = تشغيل الـbackfill
ok("backfill opens the legacy approved+closed pharmacy", flag(legacy) == 1)
ok("backfill leaves the admin-closed pharmacy closed", flag(p2) == 0)

print("ALL AUTO-ENROLMENT TESTS PASSED")

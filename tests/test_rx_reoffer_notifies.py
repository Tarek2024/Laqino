import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""إعادة عرض الروشتة على نفس الصيدلية في جولة جديدة = إشعار + push جديدين (مش كتم أبدي)."""
import json, os, sys, tempfile, time
DB = tempfile.mktemp(prefix="laqino-reoffer-", suffix=".db")
os.environ["LAQINO_DB"] = DB; os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, fcm
rx = server.rx
server.init("01000000000", "AdminPass123")
now = int(time.time()); c = server.db()
def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n, flush=True)
    if not cond: sys.exit(1)
gsearch = server.gsearch
region = None
for _r in c.execute("SELECT id FROM regions ORDER BY id"):
    if gsearch._related(c, _r[0]): region = _r[0]; break
assert region, "no region with related pharmacies"
def add_user(phone, name, role):
    salt = "ab" * 8
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)", (phone, name, server.hp("password1", salt), salt, role, region, now)).lastrowid
cust = add_user("01090990001", "عميل", "customer")
ph = add_user("01090990002", "صيدلية", "medical_provider")
c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,?,'approved',?,1)", (ph, "صيدلية", region, "ع", now))
c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('rx_claim_mode','1')")
c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('rx_distribution_mode','auto')")
fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (cust, "f1.png", "image/png", 1, now)).lastrowid
rid = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,?,'','pending',?,'rx')", (cust, region, fid, now - 60)).lastrowid
c.execute("INSERT INTO fcm_tokens_user(user_id,token,platform,created_at,updated_at) VALUES(?,?,'android',?,?)", (ph, "F" * 152, now, now))
c.execute("INSERT INTO fcm_tokens(token,user_id,platform,created_at,updated_at) VALUES(?,?,'android',?,?)", ("F" * 152, ph, now, now))
c.commit()
pushes = []
orig = fcm.send
fcm.send = lambda cc, uids, ttl=300, kind="order", target=None, oid=None, oid_kind=None: (pushes.append((list(uids), kind, target, oid)) or len(uids))
def n_count():
    return c.execute("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='prescription' AND ref_id=? AND kind IN ('provider.prescription','rx.offer')", (ph, rid)).fetchone()[0]
try:
    rx._offer_all(c, rid, now); c.commit(); time.sleep(1.2)
    ok("أول عرض: إشعار واحد + push واحد (إشعارات %d، push %d)" % (n_count(), len(pushes)), n_count() == 1 and len(pushes) == 1)
    n_before, p_before = n_count(), len(pushes)
    rx._offer_all(c, rid, now + 1); c.commit(); time.sleep(1.2)
    ok("نفس الجولة مرة تانية: مفيش تكرار (%d إشعار)" % n_count(), n_count() == n_before and len(pushes) == p_before)
    c.execute("UPDATE rx_offers SET state='expired' WHERE prescription_id=? AND provider_id=?", (rid, ph)); c.commit()
    rx._offer_all(c, rid, now + 10); c.commit(); time.sleep(1.2)
    ok("جولة جديدة (بعد انتهاء العرض): إشعار وpush جديدين (%d إشعار، %d push)" % (n_count(), len(pushes)), n_count() == n_before + 1 and len(pushes) == p_before + 1)
finally:
    fcm.send = orig
ok("كل push بيحمل رقم الروشتة ونوعها والشاشة اللي بتفتحها", all(p[3] == rid and p[1] == "medical" and p[2] == "/pharmacy.html#rx=%d" % rid for p in pushes))  # قرار المالك 7 ديسمبر 2026: الهدف بيحدد الروشتة نفسها
print("كل اختبارات إعادة العرض نجحت", flush=True)

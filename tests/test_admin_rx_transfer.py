import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# م89: التحويل الإداري للروشتة = نقل (مش إضافة). المستهدف بس يفضل عنده صلاحية + عرض مفتوح يقدر يحجز ويسعّر منه،
# والباقي بتتسحب صلاحيته وتتقفل عروضه. ومفيش تحويل بعد ما صيدلية تستلم أو ترد (قرار المالك 7 ديسمبر 2026).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
DB = os.environ["LAQINO_DB"]
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r, timeout=15); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


fails = []
def ok(label, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else " :: " + str(extra)))
    if not cond: fails.append(label)


def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r


def sq1(q, *a):
    r = sql(q, *a); return r[0][0] if r else None


def ins(t, **kw):
    c = sqlite3.connect(DB)
    info = c.execute("PRAGMA table_info(%s)" % t).fetchall()
    row = {}
    for _cid, name, typ, notnull, dflt, _pk in info:
        if name in kw: row[name] = kw[name]
        elif name == "id": continue
        elif notnull and dflt is None: row[name] = 0 if "INT" in typ.upper() else ""
    cur = c.execute("INSERT INTO %s(%s) VALUES(%s)" % (t, ",".join(row), ",".join("?" * len(row))), list(row.values()))
    c.commit(); rid = cur.lastrowid; c.close(); return rid


admin = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
now = int(time.time())
c = sqlite3.connect(DB)
country = c.execute("SELECT id FROM regions WHERE level='country' ORDER BY id LIMIT 1").fetchone()[0]
G = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(?,?,?,?,1)", (country, "governorate", "t89-g", "محافظة 89")).lastrowid
R = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(?,?,?,?,1)", (G, "markaz", "t89-m", "مركز 89")).lastrowid
c.commit(); c.close()


def mk_user(phone, name, role="customer"):
    call("POST", "/register", {"phone": phone, "name": name, "password": "password1"})
    t = call("POST", "/login", {"phone": phone, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    if role != "customer": sql("UPDATE users SET role=? WHERE id=?", role, uid)
    return uid, t


def mk_pharm(phone, name):
    uid, t = mk_user(phone, name, "medical_provider")
    ins("providers", user_id=uid, name_ar=name, region_id=R, status="approved", created_at=now, distribution_enabled=1, is_open=1)
    return uid, t


def mk_rx():
    fid = ins("files", owner_id=cust, created_at=now, kind="rx")
    return ins("prescriptions", customer_id=cust, region_id=R, file_id=fid, note="", created_at=now, kind="rx", status="pending")


cust, ctok = mk_user("01130000001", "عميل 89")
A, Atok = mk_pharm("01130000002", "صيدلية أ 89")
B, Btok = mk_pharm("01130000003", "صيدلية ب 89")

ok("وضع الحجز مفعّل افتراضيًا (قرار المالك)", sq1("SELECT value FROM settings WHERE key='rx_claim_mode'") == "1",
   sq1("SELECT value FROM settings WHERE key='rx_claim_mode'"))

# ================= 1) تحويل لصيدلية واحدة في وضع الحجز: صلاحية + عرض مفتوح =================
r1 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r1, {"provider_id": A}, admin)
ok("تحويل إداري لصيدلية أ بيرجع 200", s == 200, (s, b))
ok("الرد فيه added=1", b.get("added") == 1, b)
ok("الرد فيه already=0", b.get("already") == 0, b)
ok("الرد فيه moved_from=[] (مفيش صيدلية قديمة)", b.get("moved_from") == [], b)
ok("الرد فيه offers_opened=1", b.get("offers_opened") == 1, b)
ok("DB: الصلاحية عند أ بس", [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r1)] == [A])
ok("DB: عرض مفتوح لأ (عشان تقدر تحجز وتسعّر)", sql("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", r1, A) == [("open",)])

s, l = call("GET", "/provider/prescriptions", None, Atok)
ok("أ شايفة الروشتة في قائمتها بعرض مفتوح", any(x["id"] == r1 and x["offer_state"] == "open" for x in l), l)
s, b = call("POST", "/provider/prescriptions/%d/accept" % r1, {}, Atok)
ok("أ قادرة تحجز (accept) في وضع الحجز", s == 200, (s, b))
s, b = call("POST", "/provider/prescriptions/%d/quote" % r1, {"items": [{"name": "بانادول", "qty": 1, "unit_price": 40}], "send_mode": "full", "confirm_all": True}, Atok)
ok("أ قادرة تسعّر بعد الحجز", s == 200, (s, b))
ok("DB: رد أ متسجل ومعتمد", sql("SELECT status,review FROM prescription_responses WHERE prescription_id=? AND provider_id=?", r1, A) == [("available", "approved")])

# ================= 2) ممنوع التحويل بعد الاستلام/الرد =================
s, b = call("POST", "/admin/prescriptions/%d/forward" % r1, {"provider_id": B}, admin)
ok("التحويل بعد الاستلام مرفوض 409", s == 409, (s, b))
ok("رسالة الرفض واضحة (بعد الرد/الاستلام)", "ردّت" in str(b.get("error", "")) or "استلمت" in str(b.get("error", "")), b)
ok("DB: مفيش تغيير بعد الرفض — الصلاحية لسه عند أ بس",
   [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r1)] == [A])
ok("DB: ب ملهاش صلاحية", not sql("SELECT 1 FROM prescription_access WHERE prescription_id=? AND provider_id=?", r1, B))

# ================= 3) التحويل = نقل: A → B =================
r2 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r2, {"provider_id": A}, admin)
ok("روشتة 2 اتحوّلت لأ", s == 200 and b.get("added") == 1, (s, b))
s, l = call("GET", "/provider/prescriptions", None, Atok)
ok("قبل النقل: أ شايفة روشتة 2", any(x["id"] == r2 for x in l))
s, b = call("POST", "/admin/prescriptions/%d/forward" % r2, {"provider_id": B}, admin)
ok("نقل التحويل لـ ب بيرجع 200", s == 200, (s, b))
ok("moved_from فيها أ", b.get("moved_from") == [A], b)
ok("added=1 (ب جديدة)", b.get("added") == 1, b)
ok("DB: الصلاحية عند ب بس", [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r2)] == [B])
ok("DB: عرض أ اتقفل (taken)", sql("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", r2, A) == [("taken",)])
ok("DB: عرض ب مفتوح", sql("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", r2, B) == [("open",)])
s, l = call("GET", "/provider/prescriptions", None, Atok)
ok("بعد النقل: أ مش شايفة روشتة 2 خالص", not any(x["id"] == r2 for x in l), l)
s, b = call("POST", "/provider/prescriptions/%d/quote" % r2, {"items": [{"name": "بند تجريبي", "qty": 1, "unit_price": 5}], "send_mode": "full", "confirm_all": True}, Atok)
ok("بعد النقل: أ مش قادرة ترد (403/404)", s in (403, 404), (s, b))
s, l = call("GET", "/provider/prescriptions", None, Btok)
ok("بعد النقل: ب شايفة روشتة 2 بعرض مفتوح", any(x["id"] == r2 and x["offer_state"] == "open" for x in l), l)
s, b = call("POST", "/provider/prescriptions/%d/accept" % r2, {}, Btok)
ok("بعد النقل: ب قادرة تحجز", s == 200, (s, b))
s, b = call("POST", "/provider/prescriptions/%d/quote" % r2, {"items": [{"name": "بند تجريبي", "qty": 1, "unit_price": 30}], "send_mode": "full", "confirm_all": True}, Btok)
ok("بعد النقل: ب قادرة تسعّر", s == 200, (s, b))

# ================= 4) تحويل متكرر لنفس الصيدلية = already =================
r3 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r3, {"provider_id": B}, admin)
ok("روشتة 3 اتحوّلت لـ ب", s == 200 and b.get("added") == 1, (s, b))
n_before = sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='prescription' AND ref_id=?", B, r3)
s, b = call("POST", "/admin/prescriptions/%d/forward" % r3, {"provider_id": B}, admin)
ok("تحويل تاني لنفس الصيدلية بيرجع 200", s == 200, (s, b))
ok("الرد بيقول already=1 و added=0", b.get("already") == 1 and b.get("added") == 0, b)
n_after = sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='prescription' AND ref_id=?", B, r3)
ok("مفيش إشعار مكرر للتحويل المتكرر", n_before == n_after, (n_before, n_after))

# ================= 5) إشعار الصيدلية الجديدة =================
notifs = sql("SELECT kind,title,link,ref_type,ref_id FROM notifications WHERE user_id=? AND ref_id=? AND ref_type='prescription'", B, r3)
ok("ب وصلها إشعار واحد على الروشتة", len(notifs) == 1, notifs)
ok("إشعار الصيدلية بنوع روشتة ولينكه pharmacy", notifs and notifs[0][0] in ("rx.offer", "provider.prescription") and notifs[0][2] == "pharmacy", notifs)
ok("مفيش إشعار لأ على الروشتة اللي اتنقلت منها", not sql("SELECT 1 FROM notifications WHERE user_id=? AND ref_type='prescription' AND ref_id=? AND kind='rx.offer'", A, r3))

# ================= 6) مسار الويب forward-many: صيدلية واحدة مسموحة، وأكتر من واحدة مرفوض في وضع الحجز =================
r4 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward-many" % r4, {"provider_ids": [A]}, admin)
ok("forward-many لصيدلية واحدة في وضع الحجز مسموح", s == 200 and b.get("added") == 1, (s, b))
ok("forward-many بيرجع نفس حقول النقل", "moved_from" in b and "already" in b, b)
r5 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward-many" % r5, {"provider_ids": [A, B]}, admin)
ok("forward-many لأكتر من صيدلية في وضع الحجز مرفوض", s == 409 and b.get("code") == "CLAIM_MODE_ACTIVE", (s, b))

# ================= 7) التحويل بعد إغلاق الروشتة =================
r6 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r6, {"provider_id": A}, admin)
call("POST", "/medical/prescriptions/%d/close" % r6, {}, ctok)
s, b = call("POST", "/admin/prescriptions/%d/forward" % r6, {"provider_id": B}, admin)
ok("التحويل بعد إغلاق العميل للروشتة مرفوض", s in (400, 409), (s, b))

print("\n%s" % ("كل الفحوص نجحت" if not fails else "فشل %d: %s" % (len(fails), fails)))
_s.exit(1 if fails else 0)

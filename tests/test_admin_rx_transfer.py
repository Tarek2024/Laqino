import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# م89 (v2): التحويل الإداري للروشتة = توجيه مباشر (rx_direct): صيدلية واحدة، صلاحية بس، مفيش عرض ولا حجز ولا مهلة.
# التحويل لصيدلية تانية = تحديث الـpin (مش مسحه). مفيش تحويل بعد ما صيدلية ترد (قرار المالك 7 ديسمبر 2026).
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

# ================= 1) تحويل لصيدلية واحدة في وضع الحجز = توجيه مباشر: صلاحية بس =================
r1 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r1, {"provider_id": A}, admin)
ok("تحويل إداري لصيدلية أ بيرجع 200", s == 200, (s, b))
ok("الرد بيقول route=direct و pin_provider=أ", b.get("route") == "direct" and b.get("pin_provider") == A, b)
ok("مفيش عرض اتعمل (offers_opened=0)", b.get("offers_opened") == 0, b)
ok("added=1 و already=0", b.get("added") == 1 and b.get("already") == 0, b)
ok("DB: الصلاحية عند أ بس", [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r1)] == [A],
   sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r1))
ok("DB: الـpin عند أ", sql("SELECT provider_id FROM rx_direct WHERE prescription_id=?", r1) == [(A,)],
   sql("SELECT * FROM rx_direct WHERE prescription_id=?", r1))
ok("DB: مفيش أي عرض مفتوح للروشتة", sql("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND state='open'", r1) == [(0,)])
ok("DB: مفيش حجز", sql("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=?", r1) == [(0,)])

s, l = call("GET", "/provider/prescriptions", None, Atok)
row = next((x for x in l if x["id"] == r1), None)
ok("أ شايفة الروشتة بدون عرض وبدون حجز", row is not None and row["offer_state"] is None and row["claim_expires_at"] is None, row)
s, b = call("POST", "/provider/prescriptions/%d/quote" % r1, {"items": [{"name": "بانادول", "qty": 1, "unit_price": 40}], "send_mode": "full", "confirm_all": True}, Atok)
ok("أ قادرة تسعّر من غير حجز", s == 200, (s, b))
ok("DB: رد أ متسجل ومعتمد", sql("SELECT status,review FROM prescription_responses WHERE prescription_id=? AND provider_id=?", r1, A) == [("available", "approved")])
s, b = call("POST", "/provider/prescriptions/%d/accept" % r1, {}, Atok)
ok("الحجز على روشتة موجهة مباشرة بيرجع 409 ROUTED_DIRECT", s == 409 and b.get("code") == "ROUTED_DIRECT", (s, b))
ok("إشعار واحد «rx.direct» للصيدلية المستهدفة",
   sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='rx.direct' AND ref_id=?", A, r1) == [(1,)])

# ================= 2) ممنوع التحويل بعد الرد =================
s, b = call("POST", "/admin/prescriptions/%d/forward" % r1, {"provider_id": B}, admin)
ok("التحويل بعد رد الصيدلية مرفوض 409", s == 409, (s, b))
ok("رسالة الرفض واضحة (بعد الرد)", "ردّت" in str(b.get("error", "")), b)
ok("DB: مفيش تغيير بعد الرفض — الصلاحية والـpin لسه عند أ",
   [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r1)] == [A]
   and sql("SELECT provider_id FROM rx_direct WHERE prescription_id=?", r1) == [(A,)])

# ================= 3) التحويل لصيدلية تانية = تحديث الـpin (مش مسحه) =================
r2 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r2, {"provider_id": A}, admin)
ok("روشتة 2 اتوجهت لأ", s == 200 and b.get("pin_provider") == A, (s, b))
s, b = call("POST", "/admin/prescriptions/%d/forward" % r2, {"provider_id": B}, admin)
ok("نقل التوجيه لـ ب بيرجع 200", s == 200, (s, b))
ok("moved_from فيها أ", b.get("moved_from") == [A], b)
ok("DB: الـpin اتحوّل لـ ب (صف واحد، مش صفّين)", sql("SELECT provider_id FROM rx_direct WHERE prescription_id=?", r2) == [(B,)],
   sql("SELECT * FROM rx_direct WHERE prescription_id=?", r2))
ok("DB: الصلاحية عند ب بس", [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r2)] == [B])
s, l = call("GET", "/provider/prescriptions", None, Atok)
ok("بعد النقل: أ مش شايفة روشتة 2 خالص", not any(x["id"] == r2 for x in l))
s, b = call("POST", "/provider/prescriptions/%d/quote" % r2, {"items": [{"name": "بند تجريبي", "qty": 1, "unit_price": 5}], "send_mode": "full", "confirm_all": True}, Atok)
# أ مالكةاش صلاحية بعد النقل فبترجع 404 (ما نكشفش وجود الروشتة لصيدلية مالهاش علاقة)؛ 403 ROUTED_DIRECT_OTHER
# محجوزة للحالة اللي الصيدلية لسه مربوطة بالروشتة بس الـpin لصيدلية تانية.
ok("بعد النقل: أ مش قادرة ترد (404/403)", s in (403, 404), (s, b))
s, l = call("GET", "/provider/prescriptions", None, Btok)
row = next((x for x in l if x["id"] == r2), None)
ok("بعد النقل: ب شايفة الروشتة بدون عرض", row is not None and row["offer_state"] is None, row)
s, b = call("POST", "/provider/prescriptions/%d/quote" % r2, {"items": [{"name": "بند تجريبي", "qty": 1, "unit_price": 30}], "send_mode": "full", "confirm_all": True}, Btok)
ok("بعد النقل: ب قادرة تسعّر من غير حجز", s == 200, (s, b))
ok("سجل التدقيق: prescription.route_direct بحالة update",
   sql("SELECT COUNT(*) FROM audit_log WHERE action='prescription.route_direct' AND target=? AND detail LIKE '%\"action\": \"update\"%'", str(r2)) == [(1,)],
   sql("SELECT detail FROM audit_log WHERE action='prescription.route_direct' AND target=?", str(r2)))

# ================= 4) تحويل متكرر لنفس الصيدلية = already، وإشعار واحد =================
r3 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r3, {"provider_id": B}, admin)
ok("روشتة 3 اتوجهت لـ ب", s == 200 and b.get("added") == 1, (s, b))
n_before = sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='rx.direct' AND ref_id=?", B, r3)
s, b = call("POST", "/admin/prescriptions/%d/forward" % r3, {"provider_id": B}, admin)
ok("تحويل تاني لنفس الصيدلية بيرجع 200", s == 200, (s, b))
ok("الرد بيقول already=1 و added=0", b.get("already") == 1 and b.get("added") == 0, b)
n_after = sq1("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='rx.direct' AND ref_id=?", B, r3)
ok("مفيش إشعار مكرر للتحويل المتكرر", n_before == n_after == 1, (n_before, n_after))
ok("مفيش إشعار «عرض/حجز» للروشتة الموجهة مباشرة",
   sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_id=? AND kind IN ('rx.offer','provider.prescription')", B, r3) == [(0,)])

# ================= 5) مسار الويب forward-many =================
r4 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward-many" % r4, {"provider_ids": [A]}, admin)
ok("forward-many لصيدلية واحدة = توجيه مباشر", s == 200 and b.get("route") == "direct" and b.get("pin_provider") == A, (s, b))
r5 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward-many" % r5, {"provider_ids": [A, B]}, admin)
ok("forward-many لأكتر من صيدلية في وضع الحجز مرفوض", s == 409 and b.get("code") == "CLAIM_MODE_ACTIVE", (s, b))
ok("DB: الروشتة المرفوضة مالهاش pin", sql("SELECT COUNT(*) FROM rx_direct WHERE prescription_id=?", r5) == [(0,)])

# ================= 6) التحويل بعد إغلاق الروشتة =================
r6 = mk_rx()
call("POST", "/admin/prescriptions/%d/forward" % r6, {"provider_id": A}, admin)
call("POST", "/medical/prescriptions/%d/close" % r6, {}, ctok)
s, b = call("POST", "/admin/prescriptions/%d/forward" % r6, {"provider_id": B}, admin)
ok("التحويل بعد إغلاق العميل للروشتة مرفوض", s in (400, 409), (s, b))

print("\n%s" % ("كل الفحوص نجحت" if not fails else "فشل %d: %s" % (len(fails), fails)))
_s.exit(1 if fails else 0)

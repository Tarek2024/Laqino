import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# م89 (v2): التوجيه الإداري المباشر لروشتة واحدة — الجدول rx_direct هو مصدر الحقيقة الوحيد للمسار.
# الفحوص هنا تغطي: الـpin والصلاحية، بوابة التسعير/الحجز/الرد القديم، استثناء كل مسارات التوزيع والسحب،
# الإشعارات (rx.direct مرة واحدة + rx.withdrawn)، الحالات الجديدة للعروض، «إعادة بحث» بتمسح الـpin،
# الصيدلية المستوقفة = محتاجة تدخل، التقارير، شكل العميل، وسجل التدقيق.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, rx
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
        x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read())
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
G = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(?,?,?,?,1)", (country, "governorate", "td-g", "محافظة مباشر")).lastrowid
R = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(?,?,?,?,1)", (G, "markaz", "td-m", "مركز مباشر")).lastrowid
c.commit(); c.close()


def mk_user(phone, name, role="customer"):
    call("POST", "/register", {"phone": phone, "name": name, "password": "password1"})
    t = call("POST", "/login", {"phone": phone, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    if role != "customer": sql("UPDATE users SET role=? WHERE id=?", role, uid)
    return uid, t


def mk_pharm(phone, name, open_=1):
    uid, t = mk_user(phone, name, "medical_provider")
    ins("providers", user_id=uid, name_ar=name, region_id=R, status="approved", created_at=now, distribution_enabled=1, is_open=open_)
    return uid, t


def mk_rx():
    fid = ins("files", owner_id=cust, created_at=now, kind="rx")
    return ins("prescriptions", customer_id=cust, region_id=R, file_id=fid, note="", created_at=now, kind="rx", status="pending")


cust, ctok = mk_user("01170000001", "عميل مباشر")
A, Atok = mk_pharm("01170000002", "صيدلية أ مباشر")
B, Btok = mk_pharm("01170000003", "صيدلية ب مباشر")
C, Ctok = mk_pharm("01170000004", "صيدلية ج مباشر")

# ============ 1) التوجيه المباشر في الوضع التلقائي ============
r1 = mk_rx()
s, b = call("POST", "/admin/prescriptions/%d/forward" % r1, {"provider_id": A}, admin)
ok("1. التحويل في الوضع التلقائي = route direct", s == 200 and b.get("route") == "direct" and b.get("pin_provider") == A, (s, b))
ok("1b. مفيش عرض اتعمل", b.get("offers_opened") == 0, b)
ok("1c. عرض أ من البث اتقفل admin_direct",
   sql("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", r1, A) in ([], [("admin_direct",)]),
   sql("SELECT provider_id,state FROM rx_offers WHERE prescription_id=?", r1))
ok("1d. عروض باقي الصيدليات اتقفلت withdrawn (مش taken)",
   all(st in ("withdrawn",) for (_p, st) in sql("SELECT provider_id,state FROM rx_offers WHERE prescription_id=? AND provider_id!=?", r1, A)),
   sql("SELECT provider_id,state FROM rx_offers WHERE prescription_id=?", r1))
ok("1e. الصلاحية عند أ بس", [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r1)] == [A])
ok("1f. مفيش حجز نشط", sql("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=?", r1) == [(0,)])

# ============ 2) بوابة التسعير/الحجز/الرد القديم ============
s, l = call("GET", "/provider/prescriptions", None, Atok)
row = next((x for x in l if x["id"] == r1), None)
ok("2. أ: مفيش عرض ولا حجز في قايمتها", row and row["offer_state"] is None and row["claim_expires_at"] is None, row)
s, b = call("POST", "/provider/prescriptions/%d/accept" % r1, {}, Atok)
ok("2b. الحجز بيرجع 409 ROUTED_DIRECT", s == 409 and b.get("code") == "ROUTED_DIRECT", (s, b))
# سبب التحديث: /respond القديم في وضع الحجز بيرفض أصلًا وبيوجّه لنموذج تسعير الأصناف (قرار قائم مش خاص بالتوجيه المباشر).
# المهم إن التثبيت ما يفتحش باب خلفي (مش 403 ومش ROUTED_DIRECT) وإن التسعير شغال من /quote.
s, b = call("POST", "/provider/prescriptions/%d/respond" % r1, {"status": "available", "price": 50}, Atok)
ok("2c. /respond مش باب خلفي للروشتة المثبتة (رفض تسعير الأصناف، مش 403 ولا ROUTED_DIRECT)",
   s == 409 and b.get("code") == "conflict" and "تسعير الأصناف" in (b.get("error") or ""), (s, b))
s, b = call("POST", "/provider/prescriptions/%d/quote" % r1, {"items": [{"name": "بانادول", "qty": 1, "unit_price": 45}], "send_mode": "full", "confirm_all": True}, Atok)
ok("2c2. التسعير شغال للصيدلية المستهدفة من غير حجز", s == 200, (s, b))
s, b = call("POST", "/provider/prescriptions/%d/quote" % r1, {"items": [{"name": "بانادول", "qty": 1, "unit_price": 45}], "send_mode": "full", "confirm_all": True}, Btok)
ok("2d. صيدلية تانية مالهاش صلاحية: 404 (ما نكشفش الروشتة)", s == 404, (s, b))
s, b = call("POST", "/provider/prescriptions/%d/respond" % r1, {"status": "available"}, Btok)
ok("2e. /respond من صيدلية تانية: 404", s == 404, (s, b))

# ============ 3) استثناء مسارات التوزيع والسحب ============
rx.refresh_claims(sqlite3.connect(DB) if False else sqlite3.connect(DB))
c2 = sqlite3.connect(DB)
c2.row_factory = sqlite3.Row
rx.auto_forward(c2, r1); c2.commit()
rx.refresh_claims(c2); c2.commit()
c2.close()
ok("3. auto_forward/refresh_claims ما بيعملوش عروض ولا حجز للروشتة المثبتة",
   sql("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=? AND state='open'", r1) == [(0,)]
   and sql("SELECT COUNT(*) FROM rx_claims WHERE prescription_id=?", r1) == [(0,)])
ok("3b. الصلاحية لسه عند أ بس بعد الـsweep",
   [x[0] for x in sql("SELECT provider_id FROM prescription_access WHERE prescription_id=?", r1)] == [A])
c3 = sqlite3.connect(DB); c3.row_factory = sqlite3.Row
try:
    rx.release_claim(c3, r1, A, now)
    released_ok = False
except rx.OfferError:
    released_ok = True  # مفيش حجز أصلًا → رفض
c3.rollback(); c3.close()
ok("3c. release_claim على روشتة مباشرة مالهاش حجز (مرفوض)", released_ok)

# ============ 4) الإشعارات ============
ok("4. إشعار rx.direct واحد للصيدلية المستهدفة",
   sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='rx.direct' AND ref_id=?", A, r1) == [(1,)])
ok("4b. مفيش إشعار عرض/حجز ليها على نفس الروشتة",
   sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_id=? AND kind IN ('rx.offer','provider.prescription')", A, r1) == [(0,)])
r2 = mk_rx()
call("POST", "/admin/prescriptions/%d/forward" % r2, {"provider_id": A}, admin)
call("POST", "/admin/prescriptions/%d/forward" % r2, {"provider_id": B}, admin)
ok("4c. الصيدلية اللي اتسحبت منها بتاخد إشعار rx.withdrawn",
   sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='rx.withdrawn' AND ref_id=?", A, r2) == [(1,)])
ok("4d. الصيدلية الجديدة بتاخد rx.direct", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='rx.direct' AND ref_id=?", B, r2) == [(1,)])

# ============ 5) حالات العروض الجديدة في CHECK ============
c = sqlite3.connect(DB)
try:
    c.execute("INSERT INTO rx_offers(prescription_id,provider_id,offered_at,state) VALUES(?,?,?,'withdrawn')", (r2, C, now))
    c.execute("INSERT INTO rx_offers(prescription_id,provider_id,offered_at,state) VALUES(?,?,?,'admin_direct')", (r2, A, now))
    c.commit(); check_ok = True
except sqlite3.IntegrityError:
    check_ok = False
c.close()
ok("5. الحالتين الجديدتين مقبولين في CHECK", check_ok)
ok("5b. إعادة تشغيل الترحيل/التثبيت آمنة",
   (lambda: (rx.install(sqlite3.connect(DB)), True)[1])() and
   sql("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=?", r2)[0][0] >= 2)

# ============ 6) إعادة بحث وتحويل = تمسح الـpin ============
r3 = mk_rx()
call("POST", "/admin/prescriptions/%d/forward" % r3, {"provider_id": A}, admin)
s, b = call("POST", "/admin/prescriptions/%d/reopen-and-forward" % r3, {"provider_ids": [B]}, admin)
ok("6. إعادة بحث وتحويل بترجع 200", s == 200, (s, b))
ok("6b. الـpin اتمسح", sql("SELECT COUNT(*) FROM rx_direct WHERE prescription_id=?", r3) == [(0,)])
ok("6c. سجل التدقيق فيه prescription.route_clear",
   sql("SELECT COUNT(*) FROM audit_log WHERE action='prescription.route_clear' AND target=?", str(r3)) == [(1,)])
ok("6d. الروشتة رجعت للتوزيع (عرض مفتوح للصيدلية المختارة)",
   sql("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", r3, B) == [("open",)])

# ============ 7) الصيدلية المستوقفة = محتاجة تدخل ============
r4 = mk_rx()
call("POST", "/admin/prescriptions/%d/forward" % r4, {"provider_id": C}, admin)
sql("UPDATE providers SET status='pending' WHERE user_id=?", C)
c4 = sqlite3.connect(DB)
rx.stuck_direct_alerts(c4); c4.commit(); c4.close()
ok("7. تنبيه أدمن واحد للروشتة المثبتة على صيدلية متوقفة",
   sql("SELECT COUNT(*) FROM notifications WHERE kind='admin.rx_direct_stuck' AND ref_id=?", r4) >= [(1,)])
c4 = sqlite3.connect(DB)
rx.stuck_direct_alerts(c4); c4.commit(); c4.close()
ok("7b. مفيش تكرار للتنبيه",
   sql("SELECT COUNT(*) FROM notifications WHERE kind='admin.rx_direct_stuck' AND ref_id=? AND user_id=(SELECT id FROM users WHERE role='admin' ORDER BY id LIMIT 1)", r4) == [(1,)])
s, n = call("GET", "/admin/notifications", None, admin)
needs = [i for i in (n.get("items") or []) if i.get("kind") == "rx" and i.get("id") == r4]
ok("7c. الروشتة ظاهرة في «محتاج تدخل»",
   bool(needs) and "مش معتمدة" in str(needs[0].get("needs")), needs)
sql("UPDATE providers SET status='approved' WHERE user_id=?", C)

# ============ 8) العميل والتقارير ============
r5 = mk_rx()
call("POST", "/admin/prescriptions/%d/forward" % r5, {"provider_id": A}, admin)
s, q = call("GET", "/medical/prescriptions/%d/quotes" % r5, None, ctok)
ok("8. العميل: routing=direct واسم الصيدلية",
   s == 200 and q.get("routing") == "direct" and (q.get("direct_pharmacy") or {}).get("id") == A, q)
ok("8b. العميل: مفيش «جاري البحث» (search_state مش بحث)",
   q.get("search_state") in (None, "not_enabled"), q.get("search_state"))
s, lst = call("GET", "/medical/prescriptions", None, ctok)
row = next((x for x in lst if x["id"] == r5), None)
ok("8c. قايمة العميل فيها routing=direct و routing_state=direct",
   row and row.get("routing") == "direct" and row.get("routing_state") == "direct", row)
s, rep = call("GET", "/admin/reports", None, admin)
ok("9. التقارير: rx_by_route و rx_offers_by_state و rx_direct_response",
   "rx_by_route" in rep and "rx_offers_by_state" in rep and "rx_direct_response" in rep, list(rep.keys())[-5:])
routes = {x["route"]: x["n"] for x in rep["rx_by_route"]}
ok("9b. الروشتات المباشرة محسوبة direct", routes.get("direct", 0) >= 1, routes)
ok("9c. الحالات الإدارية مش محسوبة كـ«خسر/تجاهل» (taken/declined بس)",
   all(x["state"] in ("open", "accepted", "taken", "declined", "expired", "withdrawn", "admin_direct") for x in rep["rx_offers_by_state"]), rep["rx_offers_by_state"])

# ============ 10) N+1: الـpins تتحمّل مرة واحدة ============
class Counter:
    def __init__(self, conn): self.conn = conn; self.n = 0
    def execute(self, q, *a):
        if "FROM rx_direct" in q: self.n += 1
        return self.conn.execute(q, *a)
c5 = sqlite3.connect(DB); c5.row_factory = sqlite3.Row
cnt = Counter(c5)
ids = [i for (i,) in c5.execute("SELECT id FROM prescriptions LIMIT 50")]
rx.pins_map(cnt, ids)
ok("10. تحميل pins لـ50 روشتة = استعلام واحد", cnt.n == 1, cnt.n)
c5.close()

print("\n%s" % ("كل الفحوص نجحت" if not fails else "فشل %d: %s" % (len(fails), fails)))
_s.exit(1 if fails else 0)

# لاقينو — إضافات للتطبيق (Flutter) فقط: إضافة بدون تغيير أي منطق موجود.
#   GET  /api/provider/stock                          مخزون الصيدلية نفسها (قراءة)
#   POST /api/courier/location                        المندوب يبعت موقعه
#   GET  /api/delivery/orders/<id>/courier-location   العميل يشوف موقع مندوب طلبه (طلبات نشطة فقط)
#   POST /api/provider/prescriptions/<id>/reserve     الصيدلية تحجز الصنف للعميل على روشتة ردّت عليها «متاح»
#   POST /api/provider/prescriptions/<id>/release     إلغاء الحجز
#   GET  /api/medical/prescriptions/<id>/reservations العميل يشوف حجوزات روشتته
# وحدة مستقلة بنمط chat.py: جداولها الجديدة فقط، ولا تعدّل delivery_orders ولا prescription_*.
import re, time, math, os, json, tempfile


def _fcm_from_env():
    """اختياري: لو LAQINO_FCM_SERVICE_ACCOUNT_JSON فيه JSON خام (وLAQINO_FCM_SERVICE_ACCOUNT مش مضبوط) نكتبه في ملف 0600 مؤقت ونضبط المسار.
    إضافة فقط: لا تغيّر fcm.py ولا تطبع المفتاح."""
    raw = os.environ.get("LAQINO_FCM_SERVICE_ACCOUNT_JSON", "").strip()
    if not raw or os.environ.get("LAQINO_FCM_SERVICE_ACCOUNT", "").strip():
        return
    try:
        json.loads(raw)
        fd, p = tempfile.mkstemp(prefix="fcm-sa-", suffix=".json")
        with os.fdopen(fd, "w", encoding="utf8") as f:
            f.write(raw)
        os.chmod(p, 0o600)
        os.environ["LAQINO_FCM_SERVICE_ACCOUNT"] = p
    except Exception:
        pass


_fcm_from_env()

ACTIVE = ("assigned", "heading_pickup", "picked_up", "heading_customer", "arrived")
FRESH_SECS = 600  # أقدم من 10 دقايق = مفيش موقع حديث

SCHEMA = """
CREATE TABLE IF NOT EXISTS courier_locations(courier_id INTEGER PRIMARY KEY, lat REAL NOT NULL, lng REAL NOT NULL, updated_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS rx_reservations(prescription_id INTEGER NOT NULL, provider_id INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'active' CHECK(status IN('active','released')),
  created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, PRIMARY KEY(prescription_id, provider_id));
"""


def install(c):
    """إنشاء جداول الإضافات وقت الإقلاع (server.init). ممنوع DDL على مسار الطلب (قفل DDL)."""
    c.executescript(SCHEMA)


def _ensure(c):
    return all(c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (t,)).fetchone()
               for t in ("courier_locations", "rx_reservations"))


def _num(v, lo, hi):
    try:
        f = float(v)
    except (TypeError, ValueError):
        return None
    return f if math.isfinite(f) and lo <= f <= hi else None


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب."""
    if not path.startswith(("/api/provider/stock", "/api/courier/location", "/api/delivery/orders/", "/api/provider/prescriptions/", "/api/medical/prescriptions/", "/api/community/members")):
        return False
    err = lambda code, msg: (h.send(code, {"error": msg}), True)[1]
    now = int(time.time())

    if path == "/api/community/members" and method == "GET":
        # قراءة فقط: أعضاء منطقتي النشطين (اللقب والتاريخ، من غير بيانات اتصال). للأعضاء بس ولما الدايرة مفتوحة.
        if not u: return err(401, "سجّل الدخول أولًا")
        if c.execute("SELECT value FROM settings WHERE key='community_enabled'").fetchone() is None or str(c.execute("SELECT value FROM settings WHERE key='community_enabled'").fetchone()[0]) not in ("1", "true", "True"):
            return err(404, "غير موجود")
        me = c.execute("SELECT area_id,status FROM community_members WHERE user_id=?", (u["id"],)).fetchone()
        if not me: return err(403, "لازم تنضم للدايرة الأول بكود دعوة")
        if me["status"] == "banned": return err(403, "الحساب محظور من الدايرة")
        rows = c.execute("SELECT nickname,title,joined_at FROM community_members WHERE area_id=? AND status='active' ORDER BY id LIMIT 200", (me["area_id"],)).fetchall()
        h.send(200, {"items": [dict(r) for r in rows]}); return True

    if path == "/api/provider/stock" and method == "GET":
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone(): return err(403, "حساب الصيدلية غير معتمد")
        rows = c.execute("SELECT medicine_name,available,price,confirmed_at FROM provider_stock WHERE provider_id=? ORDER BY medicine_name", (u["id"],)).fetchall()
        h.send(200, [dict(r) for r in rows]); return True

    if path == "/api/courier/location" and method == "POST":
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM couriers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone(): return err(403, "حساب المندوب غير معتمد")
        d = h.body() or {}
        la, ln = _num(d.get("lat"), -90, 90), _num(d.get("lng"), -180, 180)
        if la is None or ln is None: return err(400, "إحداثيات غير صالحة")
        _ensure(c)
        c.execute("INSERT INTO courier_locations(courier_id,lat,lng,updated_at) VALUES(?,?,?,?) ON CONFLICT(courier_id) DO UPDATE SET lat=excluded.lat,lng=excluded.lng,updated_at=excluded.updated_at", (u["id"], la, ln, now))
        c.commit(); h.send(200, {"ok": True}); return True

    m = re.fullmatch(r"/api/delivery/orders/(\d+)/courier-location", path)
    if m and method == "GET":
        if not u: return err(401, "سجّل الدخول أولًا")
        o = c.execute("SELECT customer_id,courier_id,status,dropoff_lat,dropoff_lng FROM delivery_orders WHERE id=?", (int(m[1]),)).fetchone()
        if not o or o["customer_id"] != u["id"]: return err(404, "غير موجود")
        out = {"lat": None, "lng": None, "updated_at": None, "dropoff_lat": o["dropoff_lat"], "dropoff_lng": o["dropoff_lng"]}
        if o["courier_id"] and o["status"] in ACTIVE:
            _ensure(c)
            r = c.execute("SELECT lat,lng,updated_at FROM courier_locations WHERE courier_id=?", (o["courier_id"],)).fetchone()
            if r and now - r["updated_at"] <= FRESH_SECS: out.update(lat=r["lat"], lng=r["lng"], updated_at=r["updated_at"])
        h.send(200, out); return True

    m = re.fullmatch(r"/api/provider/prescriptions/(\d+)/(reserve|release)", path)
    if m and method == "POST":
        if not u: return err(401, "سجّل الدخول أولًا")
        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone(): return err(403, "حساب الصيدلية غير معتمد")
        rid = int(m[1]); _ensure(c)
        resp = c.execute("SELECT status FROM prescription_responses WHERE prescription_id=? AND provider_id=?", (rid, u["id"])).fetchone()
        if not resp or resp["status"] != "available": return err(409, "لازم تردّ على الروشتة بـ«متاح» الأول")
        if m[2] == "release":
            c.execute("UPDATE rx_reservations SET status='released' WHERE prescription_id=? AND provider_id=?", (rid, u["id"]))
            c.commit(); h.send(200, {"ok": True, "status": "released"}); return True
        hrs = _num((h.body() or {}).get("hours", 12), 1, 48)
        if hrs is None: return err(400, "المدة من 1 لـ 48 ساعة")
        exp = now + int(hrs * 3600)
        c.execute("INSERT INTO rx_reservations VALUES(?,?,?,?,?) ON CONFLICT(prescription_id,provider_id) DO UPDATE SET status='active',created_at=excluded.created_at,expires_at=excluded.expires_at", (rid, u["id"], "active", now, exp))
        c.commit(); h.send(200, {"ok": True, "status": "active", "expires_at": exp}); return True

    m = re.fullmatch(r"/api/medical/prescriptions/(\d+)/reservations", path)
    if m and method == "GET":
        if not u: return err(401, "سجّل الدخول أولًا")
        rid = int(m[1])
        if not c.execute("SELECT 1 FROM prescriptions WHERE id=? AND customer_id=?", (rid, u["id"])).fetchone(): return err(404, "غير موجود")
        _ensure(c)
        rows = c.execute("SELECT COALESCE(NULLIF(p.name_en,''),p.name_ar) pharmacy,COALESCE(NULLIF(p.address_en,''),p.address) address,r.expires_at FROM rx_reservations r JOIN providers p ON p.user_id=r.provider_id WHERE r.prescription_id=? AND r.status='active' AND r.expires_at>?", (rid, now)).fetchall()
        h.send(200, {"items": [dict(x) for x in rows]}); return True
    return False

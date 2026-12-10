"""صلاحيات الموظفين لكل موظف على حدة (إضافة فقط).
الافتراضي = السلوك الحالي بالظبط: بدون صف في staff_grants لا يتغير شيء. صف (موظف، تبويب، read|write) يفتح (1) أو يقفل (0) مسارات ذلك التبويب لذلك الموظف فقط.
الفتح = اعتبار الطلب الواحد (لمسارات التبويب فقط) بدور admin. لا يمسّ: staffperms نفسها، تغيير الأدوار، وتبويبات الدايرة (لها نظامها)."""
import json, re, time

KEYS = {  # تبويب لوحة الإدارة -> بادئات /api/admin/... (أول جزء بعد /api/admin/)
    "overview": ("overview",), "couriers": ("couriers", "vehicle-types"), "topups": ("topups", "topup-settings"),
    "listings": ("listings", "featured", "listing-reports"), "chats": ("chats",), "products": ("products",), "exchange": ("exchange",),
    "orders": ("orders", "cart-orders", "cart-couriers"), "users": ("users",), "providers": ("providers",), "rx": ("prescriptions", "rx"), "reports": ("reports",),  # cart-orders/cart-couriers = طلبات السلة تحت منح تبويب «الطلبات» (مراجعة 7 ديسمبر)
    "audit": ("audit",), "regions": ("regions", "region-neighbors"), "cats": ("categories",), "settings": ("settings", "region-fees"),
    "dispatch": ("delivery-settings", "provider-delivery"), "doctors": ("doctors", "specialties"), "labs": ("labs",),
    "wa": ("verifications",), "homeui": ("features",), "homecampaigns": ("home-campaigns", "home-campaign-targets"),
    "broadcast": ("push",), "shops": ("shops", "shop-types"), "fcm": ("fcm",),
    # تُقفل افتراضيًا للموظف وتُفتح بمنح صريح فقط (قرار المالك 6 ديسمبر 2026، عبر Main): السلة، إعدادات دليفري المحلات، تهيئة تصنيفات المنتجات
    "cart": ("cart",), "shopsdelivery": ("shop-delivery", "shops-settings"), "seedcats": (),
    "enmissing": ("en-missing",), "errlog": ("errors",),
}
LABELS = {"overview": "نظرة عامة", "couriers": "المندوبون", "topups": "الشحن", "listings": "الإعلانات", "chats": "بلاغات المحادثات", "products": "منتجات الصيدليات",
    "exchange": "سوق الصيدليات", "orders": "الطلبات", "users": "المستخدمون", "providers": "الصيدليات", "rx": "الروشتات", "reports": "التقارير", "audit": "السجل",
    "regions": "المناطق", "cats": "التصنيفات", "settings": "العمولة والرسوم", "dispatch": "التوزيع والاتصال", "doctors": "الأطباء والتخصصات", "labs": "المعامل",
    "wa": "تأكيد واتساب", "homeui": "الأقسام والواجهة", "homecampaigns": "إعلانات الرئيسية", "broadcast": "إشعار عرض", "shops": "المحلات", "fcm": "حالة Firebase",
    "enmissing": "ناقص إنجليزي", "errlog": "سجل الأخطاء",
    "cart": "السلة والتجميع", "shopsdelivery": "إعدادات دليفري المحلات", "seedcats": "تهيئة تصنيفات المنتجات"}
DEFAULT_DENY = {"couriers", "topups", "dispatch", "users", "homecampaigns", "broadcast", "settings", "reports", "audit", "enmissing",
                "wa", "cart", "shopsdelivery", "seedcats"}  # wa/cart/shopsdelivery/seedcats: قرار المالك 6 ديسمبر (تأكيد واتساب، تصنيفات المنتجات، السلة، إعدادات دليفري المحلات) — نفس STAFF_DENY في admin.js
_BY_PREFIX = {p: k for k, ps in KEYS.items() for p in ps}
_SECRET = re.compile(r"pass|pw|token|secret|otp|code|cvv", re.I)

_DDL = """CREATE TABLE IF NOT EXISTS staff_grants(user_id INTEGER NOT NULL, key TEXT NOT NULL, mode TEXT NOT NULL CHECK(mode IN('read','write')),
 allowed INTEGER NOT NULL CHECK(allowed IN(0,1)), updated_by INTEGER, updated_at INTEGER NOT NULL, PRIMARY KEY(user_id,key,mode));
CREATE INDEX IF NOT EXISTS ix_audit_actor ON audit_log(actor_id,at);"""
def install(c): c.executescript(_DDL)

_EXACT = {  # مسارات تُنسب لتبويب غير بادئتها: إعدادات الروشتات في تبويب «التوزيع والاتصال»، وتهيئة تصنيفات المنتجات مفتاح مستقل
    "/api/admin/products/seed-categories": "seedcats",
    "/api/admin/rx/distribution-mode": "dispatch", "/api/admin/rx/auto-forward": "dispatch", "/api/admin/rx/manual-review": "dispatch",
}
def key_for(path):
    if path in _EXACT: return _EXACT[path]
    m = re.match(r"/api/admin/([^/]+)", path or "")
    if not m: return None
    if re.fullmatch(r"/api/admin/users/\d+/role", path): return None  # تغيير الدور لا يُمنح أبدًا
    return _BY_PREFIX.get(m[1])

_ADMIN_ONLY = re.compile(  # عمليات هوية أو فلوس: لا تُفتح بمنح تبويب أبدًا — أدمن حقيقي فقط
    r"^/api/admin/(?:users/(?:\d+/reset-code|\d+/(?:suspend|activate)|activate)"  # كود استعادة كلمة المرور / إيقاف وتفعيل حساب / إنشاء حساب جديد
    r"|files/\d+/delete"                                         # حذف إداري لملف مستخدم آخر
    r"|topups/\d+/review"                                        # اعتماد شحن → رصيد في محفظة المندوب
    r"|couriers/\d+/wallet-adjust"                               # تعديل رصيد يدوي
    r"|(?:cart/)?orders/\d+/reverse-commission"                  # عكس عمولة (خصم/رد فلوس)
    r"|cart/orders/\d+/(?:complete|assign)"                      # إغلاق «تم التسليم يدوي» (بيخصم عمولة) وتعيين مندوب يدوي (بيحرّك أجرة/عمولة): أدمن فقط (مراجعة 7 ديسمبر)
    r"|orders/\d+/dispute-resolve"                                # حسم اعتراض العميل: بيقرر مصير العمولة (قرار المالك 6 ديسمبر 2026)
    r"|errors/purge)$"                                            # تفضية سجل الأخطاء = حذف بيانات: أدمن فقط حتى لو الموظف عنده منح errlog (10 ديسمبر 2026)
)

def _err(E, code, msg): return E(code, msg)

def apply(c, u, method, path, E):
    """يُستدعى بعد معرفة المستخدم: للستاف فقط ولمسارات /api/admin/ المعروفة. يرجّع u (أو نسخة بدور admin لهذا الطلب) أو يرفع 403."""
    if not u or u["role"] != "staff": return u
    if _ADMIN_ONLY.match(path or ""): raise E(403, "ليس لديك صلاحية")  # حتى مع منح التبويب: عمليات الهوية والفلوس للمدير فقط
    k = key_for(path)
    if not k: return u
    mode = "read" if method in ("GET", "HEAD") else "write"
    rows = {r["mode"]: r["allowed"] for r in c.execute("SELECT mode,allowed FROM staff_grants WHERE user_id=? AND key=?", (u["id"], k))}
    a = rows.get(mode)
    if mode == "read" and a is None and rows.get("write") == 1: a = 1  # الكتابة تفترض القراءة
    if a is None:
        # بلا منح صريح: الافتراضي هو الحاكم — DEFAULT_DENY مقفول للموظف، وما عداه مفتوح كما كان.
        # الرفع لدور admin لهذا الطلب يحدث بالمنح الصريح فقط (كي لا تُفتح مسارات need(admin) بالخطأ).
        rd, wr = rows.get("read"), rows.get("write")
        dflt = k not in DEFAULT_DENY
        read = bool(rd) if rd is not None else (True if wr == 1 else dflt)
        write = bool(wr) if wr is not None else dflt
        if not read: write = False
        if not (write if mode == "write" else read): raise E(403, "ليس لديك صلاحية")
        return u
    if a == 0: raise E(403, "ليس لديك صلاحية")
    # الفتح = اعتبار الطلب الواحد بدور admin، لكن مع علم admin_via_perm عشان مسارات حساسة (تغيير الأدوار) ترفضه.
    d = dict(u); d["role"] = "admin"; d["admin_via_perm"] = True; return d

def effective(c, uid):
    g = {}
    for r in c.execute("SELECT key,mode,allowed FROM staff_grants WHERE user_id=?", (uid,)): g.setdefault(r["key"], {})[r["mode"]] = r["allowed"]
    out = {}
    for k in KEYS:
        d = k not in DEFAULT_DENY; row = g.get(k, {})
        rd, wr = row.get("read"), row.get("write")
        read = bool(rd) if rd is not None else (True if wr == 1 else d)
        write = bool(wr) if wr is not None else d
        if not read: write = False
        out[k] = {"read": read, "write": write, "read_src": "granted" if rd is not None else "default", "write_src": "granted" if wr is not None else "default", "default": d}
    return out

def redact(d, depth=0):
    if isinstance(d, dict): return {k: ("***" if _SECRET.search(str(k)) else redact(v, depth + 1)) for k, v in list(d.items())[:40]}
    if isinstance(d, list): return [redact(v, depth + 1) for v in d[:20]]
    if isinstance(d, str): return d[:200]
    return d

def log_action(c, u, method, path, status, body):
    """سجل عام لكل تعديل ناجح من أدمن/ستاف على /api/admin/ (إضافة للتسجيل المتخصص الموجود، ولا يستبدله)."""
    if not u or u["role"] not in ("admin", "staff") or method in ("GET", "HEAD") or not path.startswith("/api/admin/") or status >= 400: return
    if path.startswith("/api/admin/staff-perms"): return  # لها تسجيلها المتخصص
    det = {"method": method, "status": status, "after": redact(body) if isinstance(body, dict) else None, "role": u["role"]}
    c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (u["id"], "admin.http", path[:200], json.dumps(det, ensure_ascii=False)[:2000], int(time.time())))
    c.commit()

def handle(h, c, u, method, path, q, E, audit):
    if method == "GET" and path == "/api/me/perms":
        h.need(u)
        if u["role"] == "admin": return h.send(200, {"role": "admin", "perms": None})
        return h.send(200, {"role": u["role"], "perms": effective(c, u["id"]) if u["role"] == "staff" else None})
    if not path.startswith("/api/admin/staff-perms"): return False
    h.need(u, "admin")  # أدمن حقيقي فقط (لا يُرفع الستاف لهذا المسار)
    if method == "GET" and path == "/api/admin/staff-perms":
        rows = []
        for r in c.execute("SELECT id,name,phone,role,created_at FROM users WHERE role IN('admin','staff') ORDER BY role,id").fetchall():
            e = {"id": r["id"], "name": r["name"], "phone": r["phone"], "role": r["role"], "created_at": r["created_at"]}
            if r["role"] == "staff":
                e["perms"] = effective(c, r["id"])
                e["granted_count"] = sum(1 for v in e["perms"].values() if v["read_src"] == "granted" or v["write_src"] == "granted")
                rc = c.execute("SELECT a.at,a.detail,u.name actor FROM audit_log a LEFT JOIN users u ON u.id=a.actor_id WHERE a.action='user.role' AND a.target=? ORDER BY a.id DESC LIMIT 1", (str(r["id"]),)).fetchone()
                e["role_set"] = ({"at": rc["at"], "by": rc["actor"]} if rc else None)
                e["grants_log"] = [dict(x) for x in c.execute("SELECT a.at,a.detail,u.name actor FROM audit_log a LEFT JOIN users u ON u.id=a.actor_id WHERE a.action='staff.perm' AND a.target=? ORDER BY a.id DESC LIMIT 20", (str(r["id"]),))]
                e["last_action_at"] = (c.execute("SELECT MAX(at) FROM audit_log WHERE actor_id=?", (r["id"],)).fetchone()[0])
            else:
                e["last_action_at"] = c.execute("SELECT MAX(at) FROM audit_log WHERE actor_id=?", (r["id"],)).fetchone()[0]
            rows.append(e)
        return h.send(200, {"labels": LABELS, "keys": list(KEYS), "admins": rows})
    m = re.fullmatch(r"/api/admin/staff-perms/(\d+)", path)
    if method == "POST" and m:
        uid = int(m[1]); t = c.execute("SELECT role FROM users WHERE id=?", (uid,)).fetchone()
        if not t or t["role"] != "staff": raise E(409, "الحساب مش موظف")
        d = h.body(); k = d.get("key"); mode = d.get("mode"); val = d.get("allowed")
        if k not in KEYS: raise E(400, "تبويب غير معروف")
        if mode not in ("read", "write"): raise E(400, "النوع read أو write")
        if val not in (True, False, None, 0, 1): raise E(400, "القيمة true/false/null")
        old = c.execute("SELECT allowed FROM staff_grants WHERE user_id=? AND key=? AND mode=?", (uid, k, mode)).fetchone()
        old = None if not old else bool(old["allowed"]); now = int(time.time())
        if val is None: c.execute("DELETE FROM staff_grants WHERE user_id=? AND key=? AND mode=?", (uid, k, mode)); new = None
        else:
            new = bool(val)
            c.execute("INSERT INTO staff_grants(user_id,key,mode,allowed,updated_by,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(user_id,key,mode) DO UPDATE SET allowed=excluded.allowed,updated_by=excluded.updated_by,updated_at=excluded.updated_at", (uid, k, mode, int(new), u["id"], now))
            if mode == "write" and new: c.execute("INSERT INTO staff_grants(user_id,key,mode,allowed,updated_by,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(user_id,key,mode) DO UPDATE SET allowed=1,updated_by=excluded.updated_by,updated_at=excluded.updated_at", (uid, k, "read", 1, u["id"], now))
            if mode == "read" and not new: c.execute("INSERT INTO staff_grants(user_id,key,mode,allowed,updated_by,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(user_id,key,mode) DO UPDATE SET allowed=0,updated_by=excluded.updated_by,updated_at=excluded.updated_at", (uid, k, "write", 0, u["id"], now))
        audit(c, u["id"], "staff.perm", str(uid), {"key": k, "mode": mode, "from": old, "to": new}); c.commit()
        return h.send(200, {"ok": True, "perms": effective(c, uid)})
    m = re.fullmatch(r"/api/admin/staff-perms/(\d+)/activity", path)
    if method == "GET" and m:
        uid = int(m[1]); w = ["a.actor_id=?"]; a = [uid]
        act = (q.get("action", [""])[0] or "").strip()
        if act: w.append("a.action=?"); a.append(act)
        for nm, op in (("from", ">="), ("to", "<=")):
            v = (q.get(nm, [""])[0] or "").strip()
            if v.isdigit(): w.append("a.at%s?" % op); a.append(int(v))
        try: lim = max(1, min(200, int(q.get("limit", [50])[0])))
        except Exception: lim = 50
        try: off = max(0, int(q.get("offset", [0])[0]))
        except Exception: off = 0
        W = " AND ".join(w)
        tot = c.execute("SELECT COUNT(*) FROM audit_log a WHERE " + W, a).fetchone()[0]
        items = [dict(r) for r in c.execute("SELECT a.id,a.action,a.target,a.detail,a.at FROM audit_log a WHERE " + W + " ORDER BY a.id DESC LIMIT ? OFFSET ?", (*a, lim, off))]
        acts = [r[0] for r in c.execute("SELECT DISTINCT action FROM audit_log WHERE actor_id=? ORDER BY action", (uid,))]
        return h.send(200, {"items": items, "total": tot, "actions": acts})
    raise E(404, "غير موجود")

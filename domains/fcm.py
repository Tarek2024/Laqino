# لاقينو — إشعارات تطبيق أندرويد عبر FCM (المرحلة 8، الدفعة الأولى: جهة السيرفر).
# وحدة مستقلة بنمط notif.py/chat.py/svc.py: لا تستورد server.py، وتُربط به بأسطر قليلة. مقفولة افتراضيًا.
#   مستخدم مسجّل:  POST /api/fcm/register   {token, platform?}   (يحفظ توكن الجهاز؛ 503 إن كان FCM غير مفعّل على السيرفر)
#                  POST /api/fcm/unregister {token}                (يحذف توكن الجهاز إن كان له)
#   إدارة/موظف:   GET  /api/admin/fcm/status                      (enabled + عدد الأجهزة المسجلة؛ أرقام فقط)
# التفعيل: ضع مسار ملف حساب الخدمة (Service Account JSON من Firebase) في LAQINO_FCM_SERVICE_ACCOUNT. بدونه لا شيء يُرسل ولا شبكة تُلمس.
# الرسالة عامة بلا بيانات (مثل Web Push الحالي): عنوان ثابت ونص عام حسب النوع (order/chat) فقط، لا أسماء ولا أرقام ولا عناوين.
# إضافة فقط: جدول fcm_tokens. مفتاح التوقيع RS256 عبر مكتبة cryptography (نفسها المستخدمة لمفاتيح VAPID).
import base64, json, os, re, sqlite3, sys, threading, time, urllib.error, urllib.parse, urllib.request

SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
MAX_PER_USER = 5
TOKEN_RE = re.compile(r"^[A-Za-z0-9_:\-\.]{20,4096}$")
# نصوص الإشعارات لكل نوع. «order» نصّ المندوب فقط — أي نوع تاني لازم يكون له نصّه الخاص،
# وممنوع أي نوع غير معروف يقع على نص المندوب (كان بيخلي العميل/المحل/الصيدلية يستلموا «طلب توصيل جديد في منطقتك»).
TEXTS = {"order": "طلب توصيل جديد في منطقتك", "chat": "عندك رسالة جديدة", "medical": "عندك تحديث بخصوص طلبك الطبي", "product": "عندك طلب منتجات جديد من عميل", "shop": "عندك طلب جديد من عميل", "inquiry": "استفسار دواء جديد في منطقتك", "product_update": "عندك تحديث بخصوص طلب منتجاتك", "shop_update": "عندك تحديث بخصوص طلبك من المحل", "order_update": "عندك تحديث بخصوص طلب التوصيل", "courier_order": "عندك تحديث في طلب توصيل", "market": "عندك تحديث بخصوص إعلانك في سوق لاقينو",
         "cart_update": "عندك تحديث جديد في طلبك", "delivery": "عندك طلب توصيل جديد من عميل", "community": "عندك تحديث في الدايرة", "generic": "عندك تحديث جديد في لاقينو",
         # إشعارات لوحة الإدارة (أبلكيشن الإدارة المستقل) — نصوص عامة بلا أسماء أو أرقام، زي باقي الأنواع
         "admin_delivery": "طلب دليفري جديد", "admin_rx": "روشتة جديدة"}
COURIER_ONLY = {"order"}  # النصوص دي للمناديب بس
TITLE = "لاقينو"
CHANNEL = "laqino_alerts"   # يجب أن تنشئه نسخة الأندرويد (native.js يفعل ذلك)

SCHEMA = """
CREATE TABLE IF NOT EXISTS fcm_tokens(token TEXT PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 platform TEXT NOT NULL DEFAULT 'android', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_fcm_tokens_user ON fcm_tokens(user_id);
"""

_lock = threading.Lock()
_cache = {"sa_path": None, "sa": None, "tok": None, "exp": 0}


def install(c):
    c.executescript(SCHEMA)
    # موديل متعدد الحسابات (additive): نفس الجهاز بيخدم أكتر من حساب، فالتوكن مش ملك حساب واحد.
    # الجدول القديم fcm_tokens بيفضل شغال زي ما هو (توكن واحد ↔ حساب واحد) لحد ما الجديد يتأكد في الاستخدام.
    c.executescript("""
CREATE TABLE IF NOT EXISTS fcm_tokens_user(user_id INTEGER NOT NULL, token TEXT NOT NULL,
 platform TEXT NOT NULL DEFAULT 'android', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
 PRIMARY KEY(user_id, token));
CREATE INDEX IF NOT EXISTS ix_fcm_tokens_user_user ON fcm_tokens_user(user_id);
CREATE INDEX IF NOT EXISTS ix_fcm_tokens_user_token ON fcm_tokens_user(token);
""")
    # تعبئة أولية مرة واحدة من الجدول القديم (idempotent، بلا حذف)
    try:
        c.execute("INSERT OR IGNORE INTO fcm_tokens_user(user_id,token,platform,created_at,updated_at) "
                  "SELECT user_id,token,platform,created_at,updated_at FROM fcm_tokens")
        c.commit()
    except sqlite3.Error:
        try: c.rollback()
        except Exception: pass


def tokens_of(c, uid):
    """كل توكنات المستخدم من الموديلين (union بلا تكرار): القديم (توكن واحد لحساب واحد) + الجديد (توكن لكل حساب)."""
    out = []
    try:
        for r in c.execute("SELECT token FROM fcm_tokens_user WHERE user_id=?", (uid,)).fetchall():
            if r[0] not in out: out.append(r[0])
    except sqlite3.Error:
        pass
    for r in c.execute("SELECT token FROM fcm_tokens WHERE user_id=?", (uid,)).fetchall():
        if r[0] not in out: out.append(r[0])
    return out


from core.helpers import _b64u  # identical copy removed (restructure D1, verified byte-equal behavior)


def _allow_any():
    return os.environ.get("LAQINO_FCM_ALLOW_ANY") == "1"   # للاختبارات فقط: يسمح بخادم وهمي محلي


def _host_ok(url, suffix):
    try:
        p = urllib.parse.urlparse(url)
        return p.scheme == "https" and (p.hostname == suffix or (p.hostname or "").endswith("." + suffix))
    except Exception:
        return False


def service_account():
    """يقرأ ملف حساب الخدمة (مع تخزين مؤقت). None إن لم يُضبط أو كان غير صالح."""
    path = os.environ.get("LAQINO_FCM_SERVICE_ACCOUNT", "").strip()
    if not path:
        return None
    try:
        mt = os.path.getmtime(path)
        if _cache["sa_path"] == (path, mt):
            return _cache["sa"]
        with open(path, encoding="utf8") as f:
            sa = json.load(f)
        if not all(isinstance(sa.get(k), str) and sa.get(k) for k in ("client_email", "private_key", "project_id")):
            raise ValueError("missing fields")
        sa.setdefault("token_uri", "https://oauth2.googleapis.com/token")
        if not _allow_any() and not _host_ok(sa["token_uri"], "googleapis.com"):
            raise ValueError("token_uri not allowed")
        _cache.update(sa_path=(path, mt), sa=sa, tok=None, exp=0)
        return sa
    except Exception as e:
        sys.stderr.write("fcm: service account unusable: %r\n" % (e,))
        return None


def enabled():
    return service_account() is not None


def make_jwt(sa, now=None):
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding
    now = int(now or time.time())
    head = _b64u(json.dumps({"alg": "RS256", "typ": "JWT"}, separators=(",", ":")).encode())
    body = _b64u(json.dumps({"iss": sa["client_email"], "scope": SCOPE, "aud": sa["token_uri"], "iat": now, "exp": now + 3600}, separators=(",", ":")).encode())
    key = serialization.load_pem_private_key(sa["private_key"].encode(), password=None)
    sig = key.sign((head + "." + body).encode(), padding.PKCS1v15(), hashes.SHA256())
    return head + "." + body + "." + _b64u(sig)


def access_token(sa):
    with _lock:
        if _cache["tok"] and _cache["exp"] > time.time() + 120:
            return _cache["tok"]
    data = urllib.parse.urlencode({"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": make_jwt(sa)}).encode()
    rq = urllib.request.Request(sa["token_uri"], data, {"Content-Type": "application/x-www-form-urlencoded"}, method="POST")
    with urllib.request.urlopen(rq, timeout=10) as r:
        j = json.loads(r.read())
    with _lock:
        _cache["tok"] = j["access_token"]; _cache["exp"] = time.time() + int(j.get("expires_in", 3600))
    return j["access_token"]


def _base():
    b = os.environ.get("LAQINO_FCM_BASE", "") if _allow_any() else ""
    return b.rstrip("/") or "https://fcm.googleapis.com"


def build_message(token, kind, ttl, target=None, oid=None, oid_kind=None):
    # النص من TEXTS؛ أي نوع غير معروف ياخد نص عام محايد — ممنوع يقع على نص المندوب.
    # الـkind نفسه بيفضل زي ما هو في data عشان التطبيق يوجّه الإشعار لشاشته الصح.
    txt = TEXTS[kind] if kind in TEXTS else TEXTS["generic"]
    data = {"kind": kind}
    # "/provider" هو المسار اللي بيبعته server.py للصيدلية؛ التطبيق بيعرف "/pharmacy.html" — لازم يتحوّل مش يتشال.
    if target == "/provider": target = "/pharmacy.html"
    if target in ("/", "/pharmacy.html", "/shop.html", "/shop.html#o", "/courier.html", "/market.html", "/market.html#/chats", "/community.html"):
        data["url"] = target
    # إضافة فقط: رقم الطلب/الروشتة (أرقام فقط) عشان التطبيق يفتح صفحة الطلب نفسها.
    if oid is not None and str(oid).isdigit():
        data["oid"] = str(oid)
        # نوع الـoid: 'cart' (سلة متعددة المحلات) أو 'delivery' (طلب توصيل عادي) أو 'prescription' (روشتة طبية)
        # أو 'inquiry' (استفسار دواء — رد صيدلية على استفسار العميل) عشان التطبيق يفتح شاشة التتبع/الروشتة/
        # الاستفسار الصح لنفس الطلب من أي مدخل. 'inquiry' كان ناقص من القايمة (11 ديسمبر 2026، مراجعة عمرو):
        # server.py كان بيبعته والتطبيق بيشترطه (push.dart: medicalInquiryId) والقايمة دي كانت بترميه،
        # فالبوش كان بيفتح شاشة الإشعارات بدل الاستفسار.
        if oid_kind in ("cart", "delivery", "prescription", "inquiry"):
            data["oid_kind"] = oid_kind
    # الـtag/collapse_key = النوع + رقم الطلب، عشان إشعار طلب ما يستبدلش إشعار طلب تاني في الشريط/الأوفلاين.
    _tag = kind + (str(oid) if (oid is not None and str(oid).isdigit()) else "")
    return {"message": {"token": token, "notification": {"title": TITLE, "body": txt}, "data": data,
                        "android": {"priority": "HIGH", "ttl": "%ds" % max(30, min(int(ttl), 3600)), "collapse_key": _tag,
                                    "notification": {"tag": _tag, "channel_id": CHANNEL}}}}


def send_one(sa, token, kind, ttl, target=None, oid=None, oid_kind=None, timeout=10):
    """يرجع (status, dead): dead=True إن كان التوكن لم يعد صالحًا (يُحذف). لا يرمي."""
    try:
        at = access_token(sa)
        rq = urllib.request.Request("%s/v1/projects/%s/messages:send" % (_base(), urllib.parse.quote(sa["project_id"], safe="")),
                                    json.dumps(build_message(token, kind, ttl, target, oid, oid_kind)).encode(),
                                    {"Authorization": "Bearer " + at, "Content-Type": "application/json"}, method="POST")
        with urllib.request.urlopen(rq, timeout=timeout) as r:
            return r.status, False
    except urllib.error.HTTPError as e:
        dead = e.code == 404
        try:
            _body = e.read().decode("utf8", "ignore")
            if "UNREGISTERED" in _body: dead = True
            # توكن مشروع Firebase تاني: يتحذف من الجدول بدل ما يفضل يترفض كل مرة
            if e.code == 403 and "SENDER_ID_MISMATCH" in _body: dead = True
        except Exception:
            pass
        if e.code == 401:
            with _lock:
                _cache["tok"] = None   # توكن الوصول انتهى/رُفض: يُجدَّد في المرة القادمة
        return e.code, dead
    except Exception as e:
        sys.stderr.write("fcm send error: %r\n" % (e,))
        return 0, False


def has_tokens(c, uid):
    return bool(tokens_of(c, uid))


db_factory = None   # يضبطه server.py بـdb: الإرسال الإداري غير المتزامن بيفتح اتصاله الخاص
ADMIN_TIMEOUT = 5   # مهلة قصيرة لإرسال إشعارات الإدارة (ثريد مستقل، مش مسار المستخدم)


def admin_uids(c):
    """أرقام حسابات الإدارة (role='admin') — وجهة الإشعارات الإدارية فقط. لا يرمي."""
    try:
        return [r[0] for r in c.execute("SELECT id FROM users WHERE role='admin'").fetchall()]
    except Exception:
        return []


def _send_admin_pushes(uids, kind, ttl, oid, oid_kind):
    """الإرسال الفعلي في ثريد مستقل: بيفتح اتصال قاعدة بيانات خاص بيه (مش اتصال الطلب الأصلي)."""
    try:
        if db_factory is None:
            return
        c = db_factory()
        try:
            send(c, uids, ttl, kind=kind, oid=oid, oid_kind=oid_kind, timeout=ADMIN_TIMEOUT)
        finally:
            c.close()
    except Exception as e:
        sys.stderr.write("fcm admin send failed: %r\n" % (e,))


def notify_admins(c, kind, oid=None, oid_kind=None, ttl=900):
    """إشعار أجهزة الإدارة عند حدث جديد (طلب دليفري/روشتة).
    fire-and-forget: بيقرأ أرقام الإدارة من الاتصال الحالي بسرعة، والإرسال الشبكي في ثريد مستقل —
    فمسار إنشاء الطلب/الروشتة ما يستناش FCM أبدًا. لا يرمي، ولا يعمل إن كان FCM مطفّي."""
    try:
        if not enabled():
            return 0
        uids = admin_uids(c)
        if not uids:
            return 0
        threading.Thread(target=_send_admin_pushes, args=(uids, kind, ttl, oid, oid_kind),
                         name="fcm-admin-push", daemon=True).start()
        return len(uids)
    except Exception as e:
        sys.stderr.write("fcm admin notify failed: %r\n" % (e,))
        return 0


def send(c, uids, ttl=300, kind="order", target=None, oid=None, oid_kind=None, timeout=10):
    """يوقظ أجهزة أندرويد المستخدمين. يرجع عدد الرسائل المقبولة. لا يرمي أبدًا، ولا يفعل شيئًا إن كان FCM غير مفعّل."""
    try:
        sa = service_account()
        if not sa:
            return 0
        n = 0
        for uid in uids:
            for _tok in tokens_of(c, uid):
                r = {"token": _tok}
                # الاستدعاء القديم يفضل بنفس الشكل بالظبط لما مفيش رقم طلب (توافق خلفي).
                if oid is not None:
                    st, dead = send_one(sa, r["token"], kind, ttl, target, oid, oid_kind, timeout=timeout) if target else send_one(sa, r["token"], kind, ttl, oid=oid, oid_kind=oid_kind, timeout=timeout)
                else:
                    st, dead = send_one(sa, r["token"], kind, ttl, target, timeout=timeout) if target else send_one(sa, r["token"], kind, ttl, timeout=timeout)
                if dead:  # توكن ميت: يتحذف للحساب ده في الجدولين — من غير ما يمسح حساب تاني على نفس الجهاز
                    c.execute("DELETE FROM fcm_tokens_user WHERE token=? AND user_id=?", (r["token"], uid))
                    c.execute("DELETE FROM fcm_tokens WHERE token=? AND user_id=?", (r["token"], uid)); c.commit()
                elif 200 <= st < 300:
                    n += 1
        return n
    except Exception as e:
        sys.stderr.write("fcm send failed: %r\n" % (e,))
        return 0


def build_broadcast(token, title, body, image_url=None, url=None, bid=None, ttl=86400):
    """إشعار «عرض» إداري: العنوان والنص والصورة من إدخال الأدمن بعد التحقق في push_broadcast.py — مش من TEXTS."""
    data = {"kind": "broadcast"}
    if bid is not None:
        data["broadcast_id"] = str(bid)
    if url:
        data["url"] = url
    notif = {"title": title, "body": body}
    if image_url:
        notif["image"] = image_url
    tag = "broadcast_%s" % (bid if bid is not None else "")
    return {"message": {"token": token, "notification": notif, "data": data,
                        "android": {"priority": "HIGH", "ttl": "%ds" % max(30, min(int(ttl), 86400)), "collapse_key": tag,
                                    "notification": {"tag": tag, "channel_id": CHANNEL}}}}


def _deliver(sa, payload):
    """يبعت رسالة واحدة لـFCM ويرجع (status, dead). لا يرمي. منفصل عشان الاختبار يستبدله بلا شبكة."""
    try:
        at = access_token(sa)
        rq = urllib.request.Request("%s/v1/projects/%s/messages:send" % (_base(), urllib.parse.quote(sa["project_id"], safe="")),
                                    json.dumps(payload).encode(),
                                    {"Authorization": "Bearer " + at, "Content-Type": "application/json"}, method="POST")
        with urllib.request.urlopen(rq, timeout=10) as r:
            return r.status, False
    except urllib.error.HTTPError as e:
        dead = e.code == 404
        try:
            _b = e.read().decode("utf8", "ignore")
            if "UNREGISTERED" in _b or (e.code == 403 and "SENDER_ID_MISMATCH" in _b):
                dead = True
        except Exception:
            pass
        return e.code, dead
    except Exception:
        return 0, False


def send_custom(c, uids, ttl, title, body, image_url=None, url=None, bid=None):
    """بث إشعار بعنوان/نص/صورة للعُدد دي من المستخدمين. يرجع (sent, failed) على مستوى التوكن. لا يرمي أبدًا."""
    sent = failed = 0
    try:
        sa = service_account()
        if not sa:
            return 0, 0
        for uid in uids:
            for tok in tokens_of(c, uid):
                st, dead = _deliver(sa, build_broadcast(tok, title, body, image_url, url, bid, ttl))
                if dead:  # توكن ميت: يتحذف للحساب ده في الجدولين
                    c.execute("DELETE FROM fcm_tokens_user WHERE token=? AND user_id=?", (tok, uid))
                    c.execute("DELETE FROM fcm_tokens WHERE token=? AND user_id=?", (tok, uid)); c.commit()
                    failed += 1
                elif 200 <= st < 300:
                    sent += 1
                else:
                    failed += 1
        return sent, failed
    except Exception as e:
        sys.stderr.write("fcm broadcast failed: %r\n" % (e,))
        return sent, failed


def handle(h, c, u, method, path, q):
    """True إن عالج الطلب."""
    if path not in ("/api/fcm/register", "/api/fcm/unregister", "/api/admin/fcm/status"):
        return False
    err = lambda code, msg: (h.send(code, {"error": msg}), True)[1]
    if not u:
        return err(401, "سجّل الدخول أولًا")
    now = int(time.time())
    if path == "/api/admin/fcm/status":
        if u["role"] not in ("admin", "staff"):
            return err(403, "غير مسموح")
        if method != "GET":
            return err(404, "غير موجود")
        h.send(200, {"enabled": enabled(), "devices": c.execute("SELECT COUNT(*) FROM fcm_tokens").fetchone()[0]}); return True
    if method != "POST":
        return err(404, "غير موجود")
    b = h.body()
    tok = str(b.get("token", "")).strip()
    if not TOKEN_RE.match(tok):
        return err(400, "توكن الجهاز غير صالح")
    if path == "/api/fcm/unregister":
        # logout: يشيل توكن الحساب ده بس — حساب تاني على نفس الجهاز يفضل مستلم إشعاراته
        c.execute("DELETE FROM fcm_tokens_user WHERE token=? AND user_id=?", (tok, u["id"]))
        c.execute("DELETE FROM fcm_tokens WHERE token=? AND user_id=?", (tok, u["id"])); c.commit()
        h.send(200, {"ok": True}); return True
    if not enabled():
        return err(503, "إشعارات التطبيق غير مفعّلة على السيرفر")
    prev = c.execute("SELECT user_id FROM fcm_tokens WHERE token=?", (tok,)).fetchone()
    if prev and prev["user_id"] != u["id"]:
        # P0: a device token moving between accounts is expected on shared/reinstalled devices, but it was
        # previously invisible. Record the transfer (actor = new owner, target = previous owner) so support
        # can trace push hijack/denial reports. Behavior is unchanged: the token follows the signed-in user.
        c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)",
                  (u["id"], "fcm.token.transfer", str(prev["user_id"]), json.dumps({"note": "device token reassigned to a new owner"}, ensure_ascii=False), now))
    # الجديد: التوكن يتسجل للحساب ده من غير ما يتشال من حساب تاني على نفس الجهاز.
    c.execute("INSERT INTO fcm_tokens_user(user_id,token,platform,created_at,updated_at) VALUES(?,?,'android',?,?) "
              "ON CONFLICT(user_id,token) DO UPDATE SET updated_at=excluded.updated_at", (u["id"], tok, now, now))
    c.execute("INSERT INTO fcm_tokens(token,user_id,platform,created_at,updated_at) VALUES(?,?,'android',?,?) "
              "ON CONFLICT(token) DO UPDATE SET user_id=excluded.user_id, updated_at=excluded.updated_at", (tok, u["id"], now, now))
    # لا نرفض التسجيل عند تجاوز الحد (إعادة تثبيت التطبيق تولّد توكنات جديدة): نُبقي الأحدث 5 فقط
    c.execute("DELETE FROM fcm_tokens WHERE user_id=? AND token NOT IN (SELECT token FROM fcm_tokens WHERE user_id=? ORDER BY updated_at DESC, rowid DESC LIMIT ?)",
              (u["id"], u["id"], MAX_PER_USER))
    c.commit()
    h.send(200, {"ok": True}); return True

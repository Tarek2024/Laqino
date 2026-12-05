# -*- coding: utf-8 -*-
"""Laqino community backend (Package A). New file, additive only.

Integration (see report for assumptions):
    import community
    community.E = E                      # optional: server's error class, E(status, arabic_message)
    community.migrate(c)                 # at startup, idempotent
    r = community.handle(c, method, path, query, body, user,
                         audit=audit, notify=None, delete_file=None)
    # r is None when path is not a community route, else (status, json_obj).
    # `user` = {"id": int, "role": str}  (None => 401).
Never touches any wallet, commission or delivery-order table. All tables start with community_.
"""
import base64
import hashlib
import hmac
import json
import math
import os
import re
import secrets
from datetime import datetime, timedelta

# ---------------------------------------------------------------- errors


class CommunityError(Exception):
    def __init__(self, code, msg):
        Exception.__init__(self, msg)
        self.code = code
        self.msg = msg
        self.status = code


E = CommunityError  # integrator may override: community.E = server.E

# ---------------------------------------------------------------- constants

DEFAULT_SETTINGS = {
    "community_enabled": "0",
    "community_owner_user_id": "",
    "community_code_regen_max": "3",
    "community_pilot_regions": "",
    "community_daily_post_limit": "1",
    "community_id_grace_days": "7",
    "community_fee_type": "fixed",
    "community_fee_value": "0",
    "community_limit_stage1": "300",
    "community_limit_stage2": "700",
    "community_appeal_hours": "48",
    "community_code_attempts": "3",
    "community_confirm_hours": "72",
    "community_accept_hours": "72",
    "community_trust_weights": json.dumps({
        "new_person_op": 6, "repeat_op": 1, "repeat_op_max_per_pair": 3,
        "vouch": 3, "id_approved": 10, "clean_week": 1,
        "report_upheld": -15, "vouch_violation": -8, "false_report": -5,
        "idle_week": -1, "auto_promote_gad3_min": 30,
    }),
}

TITLES = ["جار", "جدع", "ابن بلد", "سَنَد"]
INVITE_LIMITS = {"جار": 2, "جدع": 5, "ابن بلد": 10, "سَنَد": 10}
TEAM_ROLES = ["manager", "id_reviewer", "moderator", "area_lead", "finance", "observer"]
AREA_STATUSES = ["collecting", "active", "frozen", "locked"]
AREA_PACKS = {"village": 20, "town": 50, "city": 100}  # min members to activate
FIELD_TYPES = ["text", "textarea", "number", "select"]  # no "image": no request-image upload exists in the pilot
REPORT_REASONS = ["fraud", "harassment", "fake_request", "off_app_deal", "unsafe", "medical", "other"]
GRAVE_REASONS = ["harassment", "unsafe", "fraud"]
NOTIF_DEFAULTS = {"replies": 1, "accepts": 1, "code": 1, "id_result": 1,
                  "area_new": 1, "appeals": 1, "admin_news": 0,
                  "joins": 1, "req_status": 1, "moderation": 1}
FORBIDDEN_WORDS = ["دواء", "ادوية", "أدوية", "روشتة", "روشتات", "علاج", "حقنة", "مضاد حيوي",
                   "تحليل طبي", "دكتور", "عملية جراحية", "medicine", "prescription", "pharmacy",
                   "drug", "antibiotic", "injection", "surgery"]
MEDICAL_CATEGORIES = ["medical", "health", "pharmacy", "medicine", "doctor", "طبي", "صحة", "صيدلية", "دواء"]
FUND_KINDS = ["deposit", "payout", "refund", "adjust"]
SEED_TEMPLATES = [
    ("في السكة", "road", "all", 0, [("where", "من فين لفين", "text", 1), ("note", "تفاصيل", "textarea", 0)]),
    ("هات من السوق", "market", "all", 0, [("items", "الحاجات", "textarea", 1), ("place", "السوق", "text", 0)]),
    ("حاجة ضاعت", "lost", "all", 0, [("what", "إيه اللي ضاع", "text", 1), ("where", "فين", "text", 0)]),
    ("دورا صغيرة", "small_errand", "all", 1, [("what", "المطلوب", "textarea", 1)]),
    ("تصليح بيت", "home_repair", "all", 0, [("what", "العطل", "textarea", 1), ("where", "العنوان التقريبي", "text", 0)]),
]

TRANSITIONS = {
    "open": {"accepted", "cancelled", "review", "rejected"},
    "accepted": {"delivered", "frozen", "review"},   # accepted->review = 3 wrong codes (contract A)
    "delivered": {"confirmed", "frozen"},
    "review": {"open", "rejected", "accepted"},      # review->accepted only to undo a code lock
    "frozen": {"open", "rejected"},
}
MAX_UPLOAD = 4 * 1024 * 1024
MAX_UPLOADS_PER_MEMBER = 12          # unused (never submitted) uploads per member
MAX_UPLOAD_BYTES_PER_MEMBER = 30 * 1024 * 1024
# Integrator hook: community.strip_hook = lambda raw_bytes, mime: clean_bytes  (wrap the server's strip_image_metadata).
# When unset, the built-in stripper below is used; it drops EXIF/XMP/GPS but does NOT rotate by EXIF orientation.
strip_hook = None


def transition(c, rid, frm, to, **sets):
    """Conditional UPDATE ... WHERE status=? ; returns True only if this call moved the row."""
    if to not in TRANSITIONS.get(frm, ()):
        raise E(500, "انتقال حالة غير مسموح")
    cols = "".join(", %s=?" % k for k in sets)
    cur = c.execute("UPDATE community_requests SET status=?%s WHERE id=? AND status=?" % cols,
                    (to,) + tuple(sets.values()) + (rid, frm))
    return cur.rowcount == 1


def page_args(q, default=50, maxn=200):
    try:
        n = min(max(int(q.get("limit", default)), 1), maxn)
    except (TypeError, ValueError):
        n = default
    try:
        b = int(q.get("before_id")) if q.get("before_id") not in (None, "") else None
    except (TypeError, ValueError):
        b = None
    return n, b


# ---------------------------------------------------------------- helpers


def _now():
    return datetime.utcnow().replace(microsecond=0)


def _iso(dt):
    return dt.strftime("%Y-%m-%d %H:%M:%S")


def _parse(s):
    return datetime.strptime(s, "%Y-%m-%d %H:%M:%S")


NOW = _now  # tests may monkeypatch community.NOW


def _ts():
    return _iso(NOW())


def rows(c, sql, args=()):
    cur = c.execute(sql, args)
    if cur.description is None:
        return []
    names = [d[0] for d in cur.description]
    return [dict(zip(names, r)) for r in cur.fetchall()]


def row(c, sql, args=()):
    r = rows(c, sql, args)
    return r[0] if r else None


def scalar(c, sql, args=()):
    r = c.execute(sql, args).fetchone()
    return r[0] if r else None


def setting(c, key):
    r = scalar(c, "SELECT value FROM settings WHERE key=?", (key,))
    if r is None:
        return DEFAULT_SETTINGS.get(key)
    return r


def setting_int(c, key):
    try:
        return int(float(setting(c, key)))
    except (TypeError, ValueError):
        return int(DEFAULT_SETTINGS[key])


def weights(c):
    w = dict(json.loads(DEFAULT_SETTINGS["community_trust_weights"]))
    try:
        w.update(json.loads(setting(c, "community_trust_weights") or "{}"))
    except ValueError:
        pass
    return w


_AR_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789")


def norm_digits(s):
    return str(s).translate(_AR_DIGITS)


def has_phone(s):
    t = re.sub(r"[\s\-\.\(\)\+/\\_,،٫|:*~]", "", norm_digits(s))
    return re.search(r"\d{7,}", t) is not None


def has_forbidden(s):
    low = str(s).lower()
    return any(w.lower() in low for w in FORBIDDEN_WORDS)


def clean_text(v, label, maxlen=1000, required=True):
    v = ("" if v is None else str(v)).strip()
    if required and not v:
        raise E(400, "%s مطلوب" % label)
    if len(v) > maxlen:
        raise E(400, "%s أطول من المسموح" % label)
    return v


CONTACT_WORDS = ["whatsapp", "واتساب", "واتس اب", "واتس", "telegram", "تليجرام", "تيليجرام", "تلجرام", "@"]


def no_contact(v, label):
    if has_phone(v):
        raise E(400, "ممنوع كتابة أرقام تليفون في %s" % label)
    low = str(v).lower()
    if any(w in low for w in CONTACT_WORDS):
        raise E(400, "ممنوع حسابات واتساب أو تليجرام أو إيميل في %s" % label)


def hash_code(code):
    return hashlib.sha256(("community-invite:" + code).encode()).hexdigest()


def _secret(c):
    env = os.environ.get("COMMUNITY_SECRET")
    if env:
        return env.encode()
    s = scalar(c, "SELECT v FROM community_meta WHERE k='code_secret'")
    if not s:
        s = secrets.token_hex(32)
        c.execute("INSERT OR IGNORE INTO community_meta(k,v) VALUES('code_secret',?)", (s,))
        s = scalar(c, "SELECT v FROM community_meta WHERE k='code_secret'")
    return s.encode()


def _code_hash(c, request_id, salt, code):
    return hmac.new(_secret(c), ("h|%s|%s|%s" % (request_id, salt, code)).encode(), hashlib.sha256).hexdigest()


# ---------------------------------------------------------------- private uploads (ID photos, report images)
# Stored OUTSIDE /api/files, in a 0700 dir, random names, no FK to files.
# Encryption at rest: NOT implemented (stdlib has no AES). Relies on dir perms + volume encryption.


def upload_dir():
    d = os.environ.get("COMMUNITY_PRIVATE_DIR")
    if not d:  # الافتراضي: شقيق LAQINO_UPLOADS (على وحدة تخزين /data في الإنتاج) وإلا data/community_private داخل المستودع
        up = os.environ.get("LAQINO_UPLOADS")
        d = os.path.join(os.path.dirname(os.path.abspath(up)), "community_private") if up else os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "community_private")
    os.makedirs(d, mode=0o700, exist_ok=True)
    try:
        os.chmod(d, 0o700)
    except OSError:
        pass
    return d


def strip_exif(raw):
    """Returns (clean_bytes, mime) for JPEG/PNG, else raises. Drops JPEG APPn/COM and PNG ancillary text/exif chunks."""
    if raw[:3] == b"\xff\xd8\xff":
        out, i = bytearray(b"\xff\xd8"), 2
        while i + 4 <= len(raw):
            if raw[i] != 0xFF:
                raise E(400, "ملف JPG تالف")
            mk = raw[i + 1]
            if mk == 0xDA:  # start of scan: copy the rest as is
                out += raw[i:]
                return bytes(out), "image/jpeg"
            ln = int.from_bytes(raw[i + 2:i + 4], "big")
            seg = raw[i:i + 2 + ln]
            if not (0xE1 <= mk <= 0xEF or mk == 0xFE):  # drop APP1..APP15 and comments (EXIF/XMP/GPS)
                out += seg
            i += 2 + ln
        raise E(400, "ملف JPG تالف")
    if raw[:8] == b"\x89PNG\r\n\x1a\n":
        out, i = bytearray(raw[:8]), 8
        keep = {b"IHDR", b"PLTE", b"IDAT", b"IEND", b"tRNS", b"gAMA", b"sRGB", b"cHRM"}
        while i + 8 <= len(raw):
            ln = int.from_bytes(raw[i:i + 4], "big")
            typ = raw[i + 4:i + 8]
            if typ in keep:
                out += raw[i:i + 12 + ln]
            i += 12 + ln
        return bytes(out), "image/png"
    raise E(400, "الصور JPG أو PNG بس")


def cleanup_orphan_uploads(c, hours=48):
    """NOT called automatically. Deletes only uploads never attached to a submission (used=0) older than `hours`.
    Submitted ID photos are never touched here; they are deleted only by the owner route."""
    cut = _iso(NOW() - timedelta(hours=hours))
    n = 0
    for u in rows(c, "SELECT token,stored_name FROM community_uploads WHERE used=0 AND deleted_at IS NULL AND created_at<?", (cut,)):
        try:
            os.remove(os.path.join(upload_dir(), u["stored_name"]))
        except OSError:
            pass
        c.execute("UPDATE community_uploads SET deleted_at=?, stored_name=NULL WHERE token=?", (_ts(), u["token"]))
        n += 1
    return n


def save_upload(c, member_id, purpose, b64):
    try:
        raw = base64.b64decode(re.sub(r"^data:[^,]*,", "", str(b64 or "")), validate=False)
    except Exception:
        raise E(400, "الصورة غير صالحة")
    if not raw:
        raise E(400, "الصورة مطلوبة")
    if len(raw) > MAX_UPLOAD:
        raise E(413, "الصورة أكبر من 4 ميجا")
    mime = "image/jpeg" if raw[:3] == b"\xff\xd8\xff" else ("image/png" if raw[:8] == b"\x89PNG\r\n\x1a\n" else None)
    if not mime:
        raise E(400, "الصور JPG أو PNG بس")
    st = row(c, "SELECT COUNT(*) n, COALESCE(SUM(size),0) b FROM community_uploads WHERE member_id=? AND used=0 AND deleted_at IS NULL", (member_id,))
    if st["n"] >= MAX_UPLOADS_PER_MEMBER or st["b"] + len(raw) > MAX_UPLOAD_BYTES_PER_MEMBER:
        raise E(429, "رفعت صور كتير من غير استخدام")
    if strip_hook:
        clean = strip_hook(raw, mime)
        if not isinstance(clean, (bytes, bytearray)) or not clean:
            raise E(400, "الصورة غير صالحة")
        clean = bytes(clean)
    else:
        clean, mime = strip_exif(raw)
    name = secrets.token_hex(24)
    path = os.path.join(upload_dir(), name)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(clean)
    token = secrets.token_urlsafe(24)
    c.execute("INSERT INTO community_uploads(token,member_id,purpose,stored_name,mime,size,created_at) VALUES(?,?,?,?,?,?,?)",
              (token, member_id, purpose, name, mime, len(clean), _ts()))
    return token


def take_token(c, member_id, token, purpose):
    u = row(c, "SELECT token,stored_name,used,deleted_at FROM community_uploads WHERE token=? AND member_id=? AND purpose=?", (token, member_id, purpose))
    if not u or u["used"] or u["deleted_at"]:
        raise E(400, "رمز الرفع غير صالح أو مستخدم")
    c.execute("UPDATE community_uploads SET used=1 WHERE token=?", (token,))
    return token


def read_private(c, token):
    """For the integrator's streaming route: returns (bytes, mime). Callers must have passed role + audit."""
    u = row(c, "SELECT stored_name,mime,deleted_at FROM community_uploads WHERE token=?", (token,))
    if not u or u["deleted_at"]:
        raise E(404, "الملف مش موجود")
    with open(os.path.join(upload_dir(), u["stored_name"]), "rb") as f:
        return f.read(), u["mime"]


# ---------------------------------------------------------------- schema

SCHEMA = """
CREATE TABLE IF NOT EXISTS community_meta(k TEXT PRIMARY KEY, v TEXT);
CREATE TABLE IF NOT EXISTS community_areas(
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, region TEXT DEFAULT '',
  pack TEXT DEFAULT 'village', status TEXT NOT NULL DEFAULT 'locked',
  lead_member_id INTEGER, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_members(
  id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL UNIQUE,
  nickname TEXT NOT NULL UNIQUE, gender TEXT, area_id INTEGER NOT NULL,
  stage TEXT NOT NULL DEFAULT 'basic', title TEXT NOT NULL DEFAULT 'جار',
  id_status TEXT NOT NULL DEFAULT 'none', status TEXT NOT NULL DEFAULT 'active',
  suspended_until TEXT, invited_by INTEGER, invite_bonus INTEGER NOT NULL DEFAULT 0,
  invite_credited INTEGER NOT NULL DEFAULT 0, joined_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_invites(
  id INTEGER PRIMARY KEY AUTOINCREMENT, code_hash TEXT NOT NULL UNIQUE, code TEXT,
  area_id INTEGER NOT NULL, inviter_member_id INTEGER, created_by_user INTEGER,
  status TEXT NOT NULL DEFAULT 'unused', used_by_member_id INTEGER, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_uploads(
  token TEXT PRIMARY KEY, member_id INTEGER NOT NULL, purpose TEXT NOT NULL,
  stored_name TEXT, mime TEXT, size INTEGER, used INTEGER NOT NULL DEFAULT 0, deleted_at TEXT, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_id_documents(
  id INTEGER PRIMARY KEY AUTOINCREMENT, member_id INTEGER NOT NULL,
  front_file_id TEXT, back_file_id TEXT, selfie_file_id TEXT,
  status TEXT NOT NULL DEFAULT 'pending', reviewer_user INTEGER, reason TEXT,
  created_at TEXT NOT NULL, reviewed_at TEXT, deleted_at TEXT, deleted_by INTEGER);
CREATE TABLE IF NOT EXISTS community_templates(
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category TEXT NOT NULL,
  audience TEXT NOT NULL DEFAULT 'all', women_only INTEGER NOT NULL DEFAULT 0,
  active INTEGER NOT NULL DEFAULT 1, current_version_id INTEGER, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_template_versions(
  id INTEGER PRIMARY KEY AUTOINCREMENT, template_id INTEGER NOT NULL, version INTEGER NOT NULL,
  fields TEXT NOT NULL, created_by INTEGER, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_template_areas(
  template_id INTEGER NOT NULL, area_id INTEGER NOT NULL, active INTEGER NOT NULL DEFAULT 1,
  PRIMARY KEY(template_id, area_id));
CREATE TABLE IF NOT EXISTS community_requests(
  id INTEGER PRIMARY KEY AUTOINCREMENT, member_id INTEGER NOT NULL, template_id INTEGER NOT NULL,
  template_version_id INTEGER NOT NULL, area_id INTEGER NOT NULL, category TEXT NOT NULL,
  title TEXT NOT NULL, data TEXT NOT NULL, budget REAL, women_only INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'open', review_reason TEXT, hidden INTEGER NOT NULL DEFAULT 0,
  accepted_by INTEGER, accepted_at TEXT, delivered_at TEXT, confirmed_at TEXT,
  created_at TEXT NOT NULL, request_key TEXT);
CREATE UNIQUE INDEX IF NOT EXISTS community_requests_key ON community_requests(member_id, request_key) WHERE request_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS community_requests_area ON community_requests(area_id, status);
CREATE TABLE IF NOT EXISTS community_request_messages(
  id INTEGER PRIMARY KEY AUTOINCREMENT, request_id INTEGER NOT NULL, member_id INTEGER NOT NULL,
  kind TEXT NOT NULL, body TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_acceptances(
  id INTEGER PRIMARY KEY AUTOINCREMENT, request_id INTEGER NOT NULL UNIQUE,
  member_id INTEGER NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_deliveries(
  request_id INTEGER PRIMARY KEY, salt TEXT, code_hash TEXT, shown INTEGER NOT NULL DEFAULT 0, regen_count INTEGER NOT NULL DEFAULT 0,
  attempts INTEGER NOT NULL DEFAULT 0, locked INTEGER NOT NULL DEFAULT 0,
  delivered_at TEXT, warned_at TEXT, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_trust_events(
  id INTEGER PRIMARY KEY AUTOINCREMENT, member_id INTEGER NOT NULL, delta INTEGER NOT NULL,
  reason TEXT NOT NULL, ref TEXT, created_at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS community_trust_member ON community_trust_events(member_id);
CREATE TABLE IF NOT EXISTS community_reports(
  id INTEGER PRIMARY KEY AUTOINCREMENT, request_id INTEGER NOT NULL, reporter_member_id INTEGER NOT NULL,
  reported_member_id INTEGER NOT NULL, reason TEXT NOT NULL, body TEXT NOT NULL, image_file_id TEXT,
  grave INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'open', resolution TEXT,
  resolved_by INTEGER, created_at TEXT NOT NULL, resolved_at TEXT);
CREATE TABLE IF NOT EXISTS community_penalties(
  id INTEGER PRIMARY KEY AUTOINCREMENT, member_id INTEGER NOT NULL, report_id INTEGER,
  kind TEXT NOT NULL, days INTEGER, reason TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active',
  created_by INTEGER, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_appeals(
  id INTEGER PRIMARY KEY AUTOINCREMENT, penalty_id INTEGER NOT NULL UNIQUE, member_id INTEGER NOT NULL,
  body TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'open', decision_reason TEXT,
  decided_by INTEGER, created_at TEXT NOT NULL, decided_at TEXT);
CREATE TABLE IF NOT EXISTS community_fees_shadow(
  id INTEGER PRIMARY KEY AUTOINCREMENT, request_id INTEGER NOT NULL UNIQUE, category TEXT,
  budget REAL, fee_type TEXT, fee_value REAL, fee_amount REAL NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_fund_ledger(
  id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, amount REAL NOT NULL, note TEXT,
  ref_id TEXT, status TEXT NOT NULL DEFAULT 'pending', created_by INTEGER NOT NULL,
  approved_by INTEGER, created_at TEXT NOT NULL, approved_at TEXT);
CREATE TABLE IF NOT EXISTS community_pickup_points(
  id INTEGER PRIMARY KEY AUTOINCREMENT, area_id INTEGER NOT NULL, shop_id INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'active', created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS community_team_roles(
  user_id INTEGER NOT NULL, role TEXT NOT NULL, PRIMARY KEY(user_id, role));
CREATE TABLE IF NOT EXISTS community_notification_prefs(
  member_id INTEGER NOT NULL, key TEXT NOT NULL, value INTEGER NOT NULL, PRIMARY KEY(member_id, key));
CREATE TABLE IF NOT EXISTS community_audit(
  id INTEGER PRIMARY KEY AUTOINCREMENT, actor INTEGER, action TEXT NOT NULL, target TEXT,
  detail TEXT, created_at TEXT NOT NULL);
CREATE INDEX IF NOT EXISTS community_audit_actor ON community_audit(actor, action);
"""


def migrate(c):
    """Idempotent. Creates only community_* tables; inserts missing settings (flag OFF)."""
    for stmt in SCHEMA.split(";"):
        if stmt.strip():
            c.execute(stmt)
    for k, v in DEFAULT_SETTINGS.items():
        c.execute("INSERT OR IGNORE INTO settings(key,value) VALUES(?,?)", (k, v))
    if scalar(c, "SELECT COUNT(*) FROM community_templates") == 0:
        for name, cat, aud, wo, fields in SEED_TEMPLATES:
            fl = [{"key": k, "label": l, "type": t, "required": bool(r)} for k, l, t, r in fields]
            _create_template(c, name, cat, aud, wo, fl, None)
    # One-time backfill: areas created before templates were auto-linked would show "no templates".
    # INSERT OR IGNORE keeps any row an admin already set (including active=0).
    if not scalar(c, "SELECT 1 FROM community_meta WHERE k='tpl_area_backfill_v1'"):
        c.execute("""INSERT OR IGNORE INTO community_template_areas(template_id,area_id,active)
                     SELECT t.id,a.id,1 FROM community_templates t CROSS JOIN community_areas a WHERE t.active=1""")
        c.execute("INSERT OR IGNORE INTO community_meta(k,v) VALUES('tpl_area_backfill_v1','1')")
    c.commit()


# ---------------------------------------------------------------- auth / roles


def _roles(c, user):
    if user.get("role") == "admin":
        return {"admin"}
    return {r["role"] for r in rows(c, "SELECT role FROM community_team_roles WHERE user_id=?", (user["id"],))}


# who may use an endpoint ("X+" in the contract): manager always, admin always.
GROUPS = {
    "any": set(TEAM_ROLES),
    "area_lead": {"manager", "area_lead"},
    "id_reviewer": {"manager", "id_reviewer"},
    "moderator": {"manager", "moderator"},
    "finance": {"manager", "finance"},
    "manager": {"manager"},
}


def my_area_ids(c, user):
    """Areas this user leads (via their community member). None = unrestricted (manager/admin)."""
    rs = _roles(c, user)
    if {"admin", "manager"} & rs:
        return None
    return [a["id"] for a in rows(c, "SELECT a.id FROM community_areas a JOIN community_members m ON m.id=a.lead_member_id WHERE m.user_id=?", (user["id"],))]


def need(c, user, group):
    rs = _roles(c, user)
    if "admin" in rs or rs & GROUPS[group]:
        return rs
    raise E(403, "مالكش صلاحية لده")


def owner_user_id(c):
    v = setting(c, "community_owner_user_id")
    if v not in (None, ""):
        try:
            return int(v)
        except ValueError:
            pass
    return scalar(c, "SELECT MIN(id) FROM users WHERE role='admin'")


def is_owner(c, user):
    return user.get("role") == "admin" and user["id"] == owner_user_id(c)


def audit_log(c, hook, user, action, target, detail=None):
    """community_audit is the source of truth for community.* actions (GET /audit reads it).
    The existing audit hook gets a best-effort mirror: (c, actor_id, action, target, detail_dict). Detail never holds a code."""
    assert action.startswith("community.")
    d = detail if isinstance(detail, dict) else ({"note": detail} if detail is not None else {})
    c.execute("INSERT INTO community_audit(actor,action,target,detail,created_at) VALUES(?,?,?,?,?)",
              (user["id"], action, str(target), json.dumps(d, ensure_ascii=False), _ts()))
    if hook:
        hook(c, user["id"], action, str(target), d)


def member_of(c, user, allow_banned=False):
    m = row(c, "SELECT * FROM community_members WHERE user_id=?", (user["id"],))
    if not m:
        raise E(403, "لازم تنضم للدايرة الأول بكود دعوة")
    if m["status"] == "banned" and not allow_banned:
        raise E(403, "الحساب محظور من الدايرة")
    if m["status"] == "suspended" and m["suspended_until"] and _parse(m["suspended_until"]) <= NOW():
        c.execute("UPDATE community_members SET status='active', suspended_until=NULL WHERE id=?", (m["id"],))
        m["status"] = "active"
        m["suspended_until"] = None
    return m


def writable(m):
    if m["status"] == "suspended":
        raise E(403, "حسابك موقوف مؤقتًا")
    if m["status"] == "banned":
        raise E(403, "الحساب محظور من الدايرة")


def trust_total(c, mid):
    return scalar(c, "SELECT COALESCE(SUM(delta),0) FROM community_trust_events WHERE member_id=?", (mid,))


def add_trust(c, mid, delta, reason, ref=None):
    c.execute("INSERT INTO community_trust_events(member_id,delta,reason,ref,created_at) VALUES(?,?,?,?,?)",
              (mid, int(delta), reason, ref, _ts()))
    m = row(c, "SELECT * FROM community_members WHERE id=?", (mid,))
    if m and m["title"] == "جار" and m["status"] != "banned":
        if trust_total(c, mid) >= weights(c).get("auto_promote_gad3_min", 30) and m["id_status"] == "approved":
            c.execute("UPDATE community_members SET title='جدع' WHERE id=?", (mid,))


def notify_member(c, notify, member_id, pref_key, payload, kind=None):
    """Respects community_notification_prefs, then calls the integrator hook (user_id, kind, payload).
    kind: optional more specific notification kind (text) under the same preference key."""
    if not notify:
        return
    m = row(c, "SELECT user_id FROM community_members WHERE id=?", (member_id,))
    if not m:
        return
    p = row(c, "SELECT value FROM community_notification_prefs WHERE member_id=? AND key=?", (member_id, pref_key))
    val = p["value"] if p else NOTIF_DEFAULTS.get(pref_key, 1)
    if val:
        try:  # payload carries only the type and the request id, nothing else
            rid = (payload or {}).get("request_id")
            notify(m["user_id"], "community." + (kind or pref_key), {"request_id": rid} if rid else {})
        except Exception:
            pass


def notify_area_new(c, notify, rid):
    """طلب جديد مفتوح: إشعار لأعضاء المنطقة النشطين ما عدا صاحبه، بنفس قواعد رؤية الطلب (نسائي/موثق). عام بلا تفاصيل."""
    if not notify:
        return
    r = row(c, "SELECT r.id,r.member_id,r.area_id,r.women_only,t.audience FROM community_requests r JOIN community_templates t ON t.id=r.template_id WHERE r.id=?", (rid,))
    if not r:
        return
    for m in rows(c, "SELECT id,gender,id_status FROM community_members WHERE area_id=? AND status='active' AND id<>? LIMIT 500", (r["area_id"], r["member_id"])):
        if _viewer_ok_for(m, r["women_only"], r["audience"]):
            notify_member(c, notify, m["id"], "area_new", {"request_id": r["id"]})


def notify_id_reviewers(c, notify):
    """طلب توثيق جديد: إشعار لمراجعي الهوية والمديرين والأدمن (مستخدمون، فمفيش تفضيلات أعضاء)."""
    if not notify:
        return
    ids = {x["user_id"] for x in rows(c, "SELECT user_id FROM community_team_roles WHERE role IN ('id_reviewer','manager')")}
    ids |= {x["id"] for x in rows(c, "SELECT id FROM users WHERE role='admin'")}
    for uid in sorted(ids):
        try:
            notify(uid, "community.id_queue", {})
        except Exception:
            pass


# ---------------------------------------------------------------- templates


def _check_fields(fields):
    if not isinstance(fields, list) or not fields or len(fields) > 6:
        raise E(400, "الحقول من 1 إلى 6")
    out, seen = [], set()
    for f in fields:
        if not isinstance(f, dict):
            raise E(400, "حقل غير صالح")
        key = clean_text(f.get("key"), "مفتاح الحقل", 40)
        if not re.match(r"^[a-z0-9_]+$", key) or key in seen:
            raise E(400, "مفتاح الحقل غير صالح أو مكرر")
        seen.add(key)
        typ = f.get("type")
        if typ not in FIELD_TYPES:
            raise E(400, "نوع الحقل غير مدعوم")
        label = clean_text(f.get("label"), "اسم الحقل", 60)
        if has_forbidden(label):
            raise E(400, "الفئات الطبية ممنوعة في التجربة")
        item = {"key": key, "label": label, "type": typ, "required": bool(f.get("required"))}
        if typ == "select":
            opts = f.get("options")
            if not isinstance(opts, list) or not opts:
                raise E(400, "الاختيار محتاج options")
            item["options"] = [clean_text(o, "خيار", 40) for o in opts]
        out.append(item)
    return out


def _create_template(c, name, category, audience, women_only, fields, user_id):
    fields = _check_fields(fields)
    if audience not in ("all", "basic", "id"):
        raise E(400, "الجمهور غير صالح")
    low = (name + " " + category).lower()
    if any(w in low for w in MEDICAL_CATEGORIES) or has_forbidden(name):
        raise E(400, "الفئات الطبية ممنوعة في التجربة")
    cur = c.execute("INSERT INTO community_templates(name,category,audience,women_only,active,created_at) VALUES(?,?,?,?,1,?)",
                    (name, category, audience, 1 if women_only else 0, _ts()))
    tid = cur.lastrowid
    _new_version(c, tid, fields, user_id)
    c.execute("INSERT OR IGNORE INTO community_template_areas(template_id,area_id,active) SELECT ?,id,1 FROM community_areas", (tid,))
    return tid


def _new_version(c, tid, fields, user_id):
    v = (scalar(c, "SELECT MAX(version) FROM community_template_versions WHERE template_id=?", (tid,)) or 0) + 1
    cur = c.execute("INSERT INTO community_template_versions(template_id,version,fields,created_by,created_at) VALUES(?,?,?,?,?)",
                    (tid, v, json.dumps(fields, ensure_ascii=False), user_id, _ts()))
    c.execute("UPDATE community_templates SET current_version_id=? WHERE id=?", (cur.lastrowid, tid))
    return cur.lastrowid, v


def _tmpl_out(c, t):
    ver = row(c, "SELECT fields,version FROM community_template_versions WHERE id=?", (t["current_version_id"],))
    return {"id": t["id"], "name": t["name"], "category": t["category"], "audience": t["audience"],
            "women_only": bool(t["women_only"]), "active": bool(t["active"]),
            "fields": json.loads(ver["fields"]), "version": ver["version"]}


def _viewer_ok_for(m, women_only, audience):
    if women_only and not (m["gender"] == "f" and m["id_status"] == "approved"):
        return False
    if audience == "id" and m["id_status"] != "approved":
        return False
    return True


# ---------------------------------------------------------------- requests core


def _lock_due(c, r):
    """Pure read: warned_at (both parties asked) + deadline passed => the request counts as locked."""
    if r["status"] != "delivered" or not r["delivered_at"]:
        return False
    w = scalar(c, "SELECT warned_at FROM community_deliveries WHERE request_id=?", (r["id"],))
    if not w:
        return False
    deadline = _parse(r["delivered_at"]) + timedelta(hours=setting_int(c, "community_confirm_hours"))
    return NOW() >= max(deadline, _parse(w) + timedelta(hours=12))


def _lazy_lock(c, notify, r):
    """Used by GET paths: NO writes. Reports 'frozen' virtually; the real transition is done by sweep()."""
    if _lock_due(c, r):
        r["status"] = "frozen"
        r["review_reason"] = "confirm_timeout"
    return r


def sweep(c, notify=None):
    """Write-side maintenance, run by handle() at the start of every write route (inside BEGIN IMMEDIATE).
    1) ask both parties once (sets deliveries.warned_at) when the confirm window is within 24h or past;
    2) freeze delivered requests whose window passed after both were asked."""
    ahrs = setting_int(c, "community_accept_hours")
    cutoff = _iso(NOW() - timedelta(hours=ahrs))
    for r in rows(c, "SELECT id, member_id, accepted_by FROM community_requests WHERE status='accepted' AND accepted_at IS NOT NULL AND accepted_at<?", (cutoff,)):
        if transition(c, r["id"], "accepted", "frozen", review_reason="accept_timeout"):
            for mid in (r["member_id"], r["accepted_by"]):
                notify_member(c, notify, mid, "accepts", {"request_id": r["id"]})
    hrs = setting_int(c, "community_confirm_hours")
    for r in rows(c, "SELECT r.id, r.member_id, r.accepted_by, r.delivered_at, r.status FROM community_requests r WHERE r.status='delivered'"):
        deadline = _parse(r["delivered_at"]) + timedelta(hours=hrs)
        w = scalar(c, "SELECT warned_at FROM community_deliveries WHERE request_id=?", (r["id"],))
        if w is None and NOW() >= deadline - timedelta(hours=min(24, max(hrs - 1, 1))):
            c.execute("UPDATE community_deliveries SET warned_at=? WHERE request_id=? AND warned_at IS NULL", (_ts(), r["id"]))
            for mid in (r["member_id"], r["accepted_by"]):
                notify_member(c, notify, mid, "accepts", {"request_id": r["id"]})
        elif w is not None and _lock_due(c, r):
            transition(c, r["id"], "delivered", "frozen", review_reason="confirm_timeout")


def _get_request(c, notify, rid, m=None, lock=True):
    r = row(c, "SELECT * FROM community_requests WHERE id=?", (rid,))
    if not r:
        raise E(404, "الطلب مش موجود")
    if m is not None:
        if r["area_id"] != m["area_id"] and m["id"] not in (r["member_id"], r["accepted_by"]):
            raise E(404, "الطلب مش موجود")
        if r["women_only"] and m["id"] not in (r["member_id"], r["accepted_by"]) and not _viewer_ok_for(m, True, "all"):
            raise E(404, "الطلب مش موجود")
        if r["hidden"] and m["id"] != r["member_id"]:
            raise E(404, "الطلب مش موجود")
        if r["status"] != "open" and m["id"] not in (r["member_id"], r["accepted_by"]):
            raise E(404, "الطلب مش موجود")
    if lock:
        _lazy_lock(c, notify, r)
    return r


def _nick(c, mid):
    return scalar(c, "SELECT nickname FROM community_members WHERE id=?", (mid,))


def _validate_data(fields, data):
    if not isinstance(data, dict):
        raise E(400, "بيانات الطلب غير صالحة")
    out = {}
    if set(data) - {f["key"] for f in fields}:
        raise E(400, "حقول غير معروفة في الطلب")
    for f in fields:
        v = data.get(f["key"])
        if isinstance(v, (dict, list, tuple, set)) or isinstance(v, bool):
            raise E(400, "قيمة غير صالحة في «%s»" % f["label"])
        empty = v is None or str(v).strip() == ""
        if empty:
            if f["required"]:
                raise E(400, "الحقل «%s» مطلوب" % f["label"])
            continue
        if f["type"] == "number":
            try:
                float(norm_digits(v))
            except ValueError:
                raise E(400, "الحقل «%s» لازم يكون رقم" % f["label"])
            no_contact(norm_digits(v), "الطلب")
            out[f["key"]] = norm_digits(v).strip()
        elif f["type"] == "select":
            if v not in f.get("options", []):
                raise E(400, "اختيار غير صالح في «%s»" % f["label"])
            out[f["key"]] = v
        elif f["type"] == "image":
            out[f["key"]] = str(v)[:80]
        else:
            s = clean_text(v, f["label"], 1000)
            no_contact(s, "الطلب")
            out[f["key"]] = s
    return out


def _limit_for(c, m):
    return setting_int(c, "community_limit_stage1" if m["title"] == "جار" else "community_limit_stage2")


# ---------------------------------------------------------------- member routes


def r_join(c, ctx, user, body, q):
    code = clean_text(body.get("code"), "الكود", 64).replace(" ", "")
    nick = clean_text(body.get("nickname"), "الكنية", 20)
    if len(nick) < 2:
        raise E(400, "الكنية قصيرة")
    no_contact(nick, "الكنية")
    gender = body.get("gender")
    if gender not in (None, "", "m", "f"):
        raise E(400, "الجنس غير صالح")
    gender = gender or None
    if row(c, "SELECT id FROM community_members WHERE user_id=?", (user["id"],)):
        raise E(409, "إنت عضو بالفعل")
    inv = row(c, "SELECT id,status,area_id,inviter_member_id FROM community_invites WHERE code_hash=?", (hash_code(code.upper()),))
    if not inv:
        raise E(404, "كود الدعوة غلط")
    if inv["status"] != "unused":
        raise E(403, "كود الدعوة اتستخدم قبل كده")
    area = row(c, "SELECT * FROM community_areas WHERE id=?", (inv["area_id"],))
    if not area or area["status"] not in ("collecting", "active"):
        raise E(403, "المنطقة مش مفتوحة للانضمام دلوقتي")
    pilot = [x.strip() for x in str(setting(c, "community_pilot_regions") or "").split(",") if x.strip()]
    if pilot and area["region"] not in pilot and str(area["id"]) not in pilot:
        raise E(403, "المنطقة مش ضمن التجربة")
    if inv["inviter_member_id"]:
        inviter = row(c, "SELECT status FROM community_members WHERE id=?", (inv["inviter_member_id"],))
        if inviter and inviter["status"] == "banned":
            raise E(403, "كود الدعوة غير صالح")
    if row(c, "SELECT id FROM community_members WHERE lower(nickname)=lower(?)", (nick,)):
        raise E(409, "الكنية مستخدمة")
    # race-safe: only one joiner consumes an invite
    cur = c.execute("UPDATE community_invites SET status='used' WHERE id=? AND status='unused'", (inv["id"],))
    if cur.rowcount != 1:
        raise E(403, "كود الدعوة اتستخدم قبل كده")
    cur = c.execute("""INSERT INTO community_members(user_id,nickname,gender,area_id,stage,title,id_status,status,invited_by,joined_at)
                       VALUES(?,?,?,?,?,?,?,?,?,?)""",
                    (user["id"], nick, gender, area["id"], "basic", "جار", "none", "active", inv["inviter_member_id"], _ts()))
    c.execute("UPDATE community_invites SET used_by_member_id=?, code=NULL WHERE id=?", (cur.lastrowid, inv["id"]))
    audit_log(c, ctx["audit"], user, "community.member.join", cur.lastrowid, {"area_id": area["id"], "invite_id": inv["id"]})
    # إشعار فقط (مفيش موافقة): صاحب الدعوة وقائد المنطقة؛ بدون اسم العضو الجديد
    for tgt in {x for x in (inv["inviter_member_id"], area["lead_member_id"]) if x and x != cur.lastrowid}:
        notify_member(c, ctx["notify"], tgt, "joins", {}, kind="member_joined")
    return 201, {"member": {"nickname": nick, "title": "جار", "stage": "basic", "area_id": area["id"], "gender": gender}}


def _invites_used_this_month(c, mid):
    start = _now().strftime("%Y-%m-01 00:00:00")
    return scalar(c, "SELECT COUNT(*) FROM community_invites WHERE inviter_member_id=? AND created_at>=?", (mid, start))


def _invites_left(c, m):
    return max(INVITE_LIMITS.get(m["title"], 2) + m["invite_bonus"] - _invites_used_this_month(c, m["id"]), 0)


def r_me(c, ctx, user, body, q):
    m = member_of(c, user, allow_banned=True)
    w = row(c, "SELECT COUNT(*) n FROM community_requests WHERE (member_id=? OR accepted_by=?) AND status='confirmed'", (m["id"], m["id"]))["n"]
    vouches = scalar(c, "SELECT COUNT(*) FROM community_members WHERE invited_by=? AND id_status='approved'", (m["id"],))
    reps = scalar(c, "SELECT COUNT(*) FROM community_reports WHERE reported_member_id=? AND resolution='uphold'", (m["id"],))
    badges = []
    if m["id_status"] == "approved":
        badges.append("id")
    if m["gender"] == "f" and m["id_status"] == "approved":
        badges.append("women")
    if scalar(c, "SELECT 1 FROM community_areas WHERE lead_member_id=?", (m["id"],)):
        badges.append("area_lead")
    out = {"nickname": m["nickname"], "title": m["title"], "trust": trust_total(c, m["id"]), "stage": m["stage"],
           "id_status": m["id_status"], "gender": m["gender"], "area_id": m["area_id"],
           "area_status": scalar(c, "SELECT status FROM community_areas WHERE id=?", (m["area_id"],)),
           "invites_left": _invites_left(c, m), "badges": badges,
           "stats": {"ops": w, "vouches": vouches, "reports": reps}}
    if m["status"] == "suspended" and m["suspended_until"]:
        out["suspended_until"] = m["suspended_until"]
    if m["status"] == "banned":
        out["banned"] = True
    return 200, out


def r_upload(c, ctx, user, body, q, purpose):
    m = member_of(c, user)
    writable(m)
    if purpose == "id" and m["id_status"] in ("pending", "approved"):
        raise E(409, "التوثيق %s بالفعل" % ("قيد المراجعة" if m["id_status"] == "pending" else "مقبول"))
    tok = save_upload(c, m["id"], purpose, body.get("data") or body.get("image_base64"))
    return 201, {"token": tok}


def r_upload_id(c, ctx, user, body, q):
    return r_upload(c, ctx, user, body, q, "id")


def r_upload_report(c, ctx, user, body, q):
    return r_upload(c, ctx, user, body, q, "report")


def r_id_docs(c, ctx, user, body, q, rid=None):
    """Takes three upload tokens (from /id-docs-upload). Also serves POST /requests/{id}/id-docs (resubmit after retry)."""
    m = member_of(c, user)
    writable(m)
    toks = [clean_text(body.get(k), k, 80) for k in ("id_front_token", "id_back_token", "selfie_token")]
    if len(set(toks)) != 3:
        raise E(400, "لازم 3 صور مختلفة")
    if m["id_status"] in ("pending", "approved"):
        raise E(409, "التوثيق %s بالفعل" % ("قيد المراجعة" if m["id_status"] == "pending" else "مقبول"))
    for t in toks:
        take_token(c, m["id"], t, "id")
    c.execute("UPDATE community_id_documents SET status='superseded' WHERE member_id=? AND status IN('rejected','retry')", (m["id"],))
    cur = c.execute("INSERT INTO community_id_documents(member_id,front_file_id,back_file_id,selfie_file_id,status,created_at) VALUES(?,?,?,?,'pending',?)",
                    (m["id"], toks[0], toks[1], toks[2], _ts()))
    c.execute("UPDATE community_members SET id_status='pending' WHERE id=?", (m["id"],))
    notify_id_reviewers(c, ctx["notify"])
    return 201, {"id": cur.lastrowid, "id_status": "pending"}


def r_invite_create(c, ctx, user, body, q):
    m = member_of(c, user)
    writable(m)
    if _invites_left(c, m) <= 0:
        raise E(403, "خلصت دعواتك للشهر ده")
    code = secrets.token_hex(4).upper()
    c.execute("INSERT INTO community_invites(code_hash,code,area_id,inviter_member_id,status,created_at) VALUES(?,?,?,?, 'unused',?)",
              (hash_code(code), code, m["area_id"], m["id"], _ts()))
    return 201, {"code": code}


def r_invite_list(c, ctx, user, body, q):
    m = member_of(c, user)
    out = []
    for i in rows(c, "SELECT code,status,used_by_member_id FROM community_invites WHERE inviter_member_id=? ORDER BY id DESC", (m["id"],)):
        o = {"code": i["code"], "status": i["status"]}
        if i["used_by_member_id"]:
            o["used_by_nickname"] = _nick(c, i["used_by_member_id"])
        out.append(o)
    return 200, out


def r_templates(c, ctx, user, body, q):
    m = member_of(c, user)
    out = []
    for t in rows(c, """SELECT t.* FROM community_templates t JOIN community_template_areas a ON a.template_id=t.id
                        WHERE t.active=1 AND a.active=1 AND a.area_id=? ORDER BY t.id""", (m["area_id"],)):
        if _viewer_ok_for(m, t["women_only"], t["audience"]):
            o = _tmpl_out(c, t)
            o.pop("active"), o.pop("version")
            out.append(o)
    return 200, out


def r_request_create(c, ctx, user, body, q):
    m = member_of(c, user)
    writable(m)
    try:
        tid = int(body.get("template_id"))
    except (TypeError, ValueError):
        raise E(400, "القالب مطلوب")
    t = row(c, """SELECT t.* FROM community_templates t JOIN community_template_areas a ON a.template_id=t.id
                  WHERE t.id=? AND t.active=1 AND a.active=1 AND a.area_id=?""", (tid, m["area_id"]))
    if not t or not _viewer_ok_for(m, t["women_only"], t["audience"]):
        raise E(404, "القالب مش متاح")
    ver = row(c, "SELECT * FROM community_template_versions WHERE id=?", (t["current_version_id"],))
    fields = json.loads(ver["fields"])
    data = _validate_data(fields, body.get("data") or {})
    budget = body.get("budget")
    if budget not in (None, ""):
        try:
            budget = float(norm_digits(budget))
        except ValueError:
            raise E(400, "الميزانية لازم تكون رقم")
        if budget < 0:
            raise E(400, "الميزانية غير صالحة")
        if budget > _limit_for(c, m):
            raise E(400, "الميزانية فوق الحد المسموح للقبك (%d)" % _limit_for(c, m))
    else:
        budget = None
    # daily limit, enforced server side (stage basic = community_daily_post_limit; id stage: 3x, assumption)
    rkey = body.get("request_key")
    if rkey in (None, ""):
        # هيدر Idempotency-Key الموحد (اختياري): نفس المفتاح = نفس الطلب، والحماية الأصلية بالـunique index على (member_id,request_key)
        rkey = str((ctx.get("headers") or {}).get("Idempotency-Key") or "").strip() or None
        if rkey and len(rkey) < 8:
            raise E(400, "Idempotency-Key لازم 8 حروف على الأقل")
    if rkey not in (None, ""):
        rkey = clean_text(rkey, "request_key", 64)
        ex = row(c, "SELECT id,status FROM community_requests WHERE member_id=? AND request_key=?", (m["id"], rkey))
        if ex:
            return 200, {"id": ex["id"], "status": ex["status"], "duplicate": True}
    else:
        rkey = None
    base = setting_int(c, "community_daily_post_limit")
    limit = base if m["id_status"] != "approved" else base * 3
    today = _now().strftime("%Y-%m-%d 00:00:00")
    if scalar(c, "SELECT COUNT(*) FROM community_requests WHERE member_id=? AND created_at>=? AND status NOT IN('cancelled','rejected')",
              (m["id"], today)) >= limit:
        raise E(429, "وصلت حد النشر اليومي")
    review = None
    if has_forbidden(json.dumps(data, ensure_ascii=False)):
        review = "forbidden_words"
    else:
        grace = timedelta(days=setting_int(c, "community_id_grace_days"))
        if m["id_status"] != "approved" and NOW() > _parse(m["joined_at"]) + grace:
            review = "no_id_after_grace"
    first_text = next((v for f in fields if f["type"] in ("text", "textarea") for v in [data.get(f["key"])] if v), None)
    title = (first_text or t["name"])[:80]
    status = "review" if review else "open"
    cur = c.execute("""INSERT INTO community_requests(member_id,template_id,template_version_id,area_id,category,title,data,budget,
                       women_only,status,review_reason,created_at,request_key) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                    (m["id"], t["id"], ver["id"], m["area_id"], t["category"], title, json.dumps(data, ensure_ascii=False),
                     budget, t["women_only"], status, review, _ts(), rkey))
    if status == "open":
        notify_area_new(c, ctx["notify"], cur.lastrowid)
    return 201, {"id": cur.lastrowid, "status": status}


def _req_list_item(c, r):
    mem = row(c, "SELECT nickname,title FROM community_members WHERE id=?", (r["member_id"],))
    return {"id": r["id"], "title": r["title"], "category": r["category"], "nickname": mem["nickname"],
            "title_rank": mem["title"], "budget": r["budget"], "status": r["status"], "created_at": r["created_at"],
            "asks_count": scalar(c, "SELECT COUNT(*) FROM community_request_messages WHERE request_id=? AND kind='ask'", (r["id"],))}


def r_request_list(c, ctx, user, body, q):
    m = member_of(c, user)
    sql, args = "SELECT * FROM community_requests WHERE hidden=0", []
    if q.get("mine") in ("1", 1, True):
        sql += " AND (member_id=? OR accepted_by=?)"
        args += [m["id"], m["id"]]
    else:
        sql += " AND area_id=? AND status='open'"
        args += [m["area_id"]]
    if q.get("category"):
        sql += " AND category=?"
        args.append(q["category"])
    n, before = page_args(q)
    if before:
        sql += " AND id<?"
        args.append(before)
    sql += " ORDER BY id DESC LIMIT %d" % n
    out = []
    for r in rows(c, sql, args):
        if r["women_only"] and not _viewer_ok_for(m, True, "all") and m["id"] not in (r["member_id"], r["accepted_by"]):
            continue
        _lazy_lock(c, ctx["notify"], r)
        it = _req_list_item(c, r)
        it["is_mine"] = r["member_id"] == m["id"]
        out.append(it)
    return 200, out


def r_request_get(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    r = _get_request(c, ctx["notify"], int(rid), m)
    mem = row(c, "SELECT nickname,title FROM community_members WHERE id=?", (r["member_id"],))
    msgs = [{"kind": x["kind"], "nickname": _nick(c, x["member_id"]), "body": x["body"], "created_at": x["created_at"]}
            for x in rows(c, "SELECT * FROM community_request_messages WHERE request_id=? ORDER BY id", (r["id"],))]
    out = {"id": r["id"], "title": r["title"], "category": r["category"], "data": json.loads(r["data"]),
           "budget": r["budget"], "status": r["status"], "created_at": r["created_at"], "women_only": bool(r["women_only"]),
           "nickname": mem["nickname"], "title_rank": mem["title"], "trust": trust_total(c, r["member_id"]),
           "is_mine": r["member_id"] == m["id"], "accepted_by_me": r["accepted_by"] == m["id"], "messages": msgs}
    if r["accepted_by"]:
        out["accepted_by_nickname"] = _nick(c, r["accepted_by"])
    return 200, out


def r_ask(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    writable(m)
    r = _get_request(c, ctx["notify"], int(rid), m)
    if r["status"] != "open":
        raise E(409, "الطلب مش مفتوح")
    if r["member_id"] == m["id"]:
        raise E(403, "مينفعش تسأل على طلبك، رد على الأسئلة")
    text = clean_text(body.get("body"), "السؤال", 500)
    no_contact(text, "السؤال")
    c.execute("INSERT INTO community_request_messages(request_id,member_id,kind,body,created_at) VALUES(?,?,?,?,?)",
              (r["id"], m["id"], "ask", text, _ts()))
    notify_member(c, ctx["notify"], r["member_id"], "replies", {"request_id": r["id"], "kind": "ask"})
    return 201, {"ok": True}


def r_reply(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    writable(m)
    r = _get_request(c, ctx["notify"], int(rid), m)
    if r["member_id"] != m["id"]:
        raise E(403, "الرد لصاحب الطلب بس")
    if r["status"] not in ("open", "accepted"):
        raise E(409, "الطلب مش مفتوح")
    text = clean_text(body.get("body"), "الرد", 500)
    no_contact(text, "الرد")
    c.execute("INSERT INTO community_request_messages(request_id,member_id,kind,body,created_at) VALUES(?,?,?,?,?)",
              (r["id"], m["id"], "reply", text, _ts()))
    for a in rows(c, "SELECT DISTINCT member_id FROM community_request_messages WHERE request_id=? AND kind='ask'", (r["id"],)):
        notify_member(c, ctx["notify"], a["member_id"], "replies", {"request_id": r["id"], "kind": "reply"})
    return 201, {"ok": True}


def r_accept(c, ctx, user, body, q, rid):
    # handle() already holds BEGIN IMMEDIATE, so eligibility checks and the UPDATE are one critical section.
    m = member_of(c, user)
    writable(m)
    try:
        r = _get_request(c, ctx["notify"], int(rid), m)
    except E as e:
        if e.code == 404 and scalar(c, "SELECT 1 FROM community_requests WHERE id=? AND area_id=? AND status<>'open'", (int(rid), m["area_id"])):
            raise E(409, "الطلب ده اتقبل قبل كده")
        raise
    area = row(c, "SELECT status FROM community_areas WHERE id=?", (m["area_id"],))
    if not area or area["status"] != "active":
        raise E(403, "المنطقة مش مفعّلة")
    if m["id_status"] != "approved":
        raise E(403, "القبول للموثقين بالبطاقة بس (المرحلة 2)")
    if r["member_id"] == m["id"]:
        raise E(403, "مينفعش تقبل طلبك")
    if r["area_id"] != m["area_id"]:
        raise E(403, "الطلب خارج منطقتك")
    if r["women_only"] and not _viewer_ok_for(m, True, "all"):
        raise E(403, "الطلب ده حريمي بس")
    if not transition(c, r["id"], "open", "accepted", accepted_by=m["id"], accepted_at=_ts()):
        raise E(409, "الطلب اتقبل قبل كده")
    c.execute("INSERT INTO community_acceptances(request_id,member_id,created_at) VALUES(?,?,?)", (r["id"], m["id"], _ts()))  # UNIQUE(request_id) = DB guard
    c.execute("INSERT INTO community_deliveries(request_id,created_at) VALUES(?,?)", (r["id"], _ts()))
    notify_member(c, ctx["notify"], r["member_id"], "accepts", {"request_id": r["id"]})
    notify_member(c, ctx["notify"], r["member_id"], "code", {"request_id": r["id"]})
    return 200, {"ok": True, "status": "accepted"}


def _issue_code(c, rid, first):
    """New random 4-digit code; only a salted HMAC is stored. first=True requires shown=0 (rowcount-checked)."""
    salt = secrets.token_hex(8)
    code = "%04d" % secrets.randbelow(10000)
    cond = " AND shown=0" if first else ""
    cur = c.execute("UPDATE community_deliveries SET salt=?, code_hash=?, shown=1 WHERE request_id=?%s" % cond,
                    (salt, _code_hash(c, rid, salt, code), rid))
    if cur.rowcount != 1:
        raise E(409, "الكود اتعرض قبل كده، اطلب كود جديد")
    return code


def r_code(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    r = _get_request(c, ctx["notify"], int(rid), m)
    if r["member_id"] != m["id"]:
        raise E(403, "الكود لصاحب الطلب بس")
    d = row(c, "SELECT shown,locked FROM community_deliveries WHERE request_id=?", (r["id"],))
    if not d or r["status"] != "accepted":
        raise E(409, "الطلب لسه ما اتقبلش أو اتسلم")
    if d["shown"]:
        raise E(409, "الكود اتعرض قبل كده، اطلب كود جديد")
    return 200, {"code": _issue_code(c, r["id"], True)}


def r_code_regen(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    writable(m)
    r = _get_request(c, ctx["notify"], int(rid), m)
    if r["member_id"] != m["id"]:
        raise E(403, "لصاحب الطلب بس")
    d = row(c, "SELECT regen_count,locked FROM community_deliveries WHERE request_id=?", (r["id"],))
    if not d or r["status"] != "accepted" or d["locked"]:
        raise E(409, "مينفعش تجديد الكود دلوقتي")
    if d["regen_count"] >= setting_int(c, "community_code_regen_max"):
        raise E(429, "وصلت أقصى عدد لتجديد الكود")
    code = _issue_code(c, r["id"], False)
    c.execute("UPDATE community_deliveries SET regen_count=regen_count+1, attempts=0 WHERE request_id=?", (r["id"],))
    audit_log(c, ctx["audit"], user, "community.delivery.code_regen", r["id"], {"regen": d["regen_count"] + 1})  # never the code
    return 200, {"code": code}


def r_deliver(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    writable(m)
    r = _get_request(c, ctx["notify"], int(rid), m)
    if r["accepted_by"] != m["id"]:
        raise E(403, "التسليم للمقبول بس")
    if r["status"] != "accepted":
        raise E(409, "الطلب مش في حالة تسمح بالتسليم")
    d = row(c, "SELECT salt,code_hash,attempts,locked FROM community_deliveries WHERE request_id=?", (r["id"],))
    if not d or d["locked"]:
        raise E(409, "التسليم متجمد")
    if not d["code_hash"]:
        raise E(409, "صاحب الطلب لسه ما طلعش الكود")
    code = norm_digits(clean_text(body.get("code"), "الكود", 8))
    maxa = setting_int(c, "community_code_attempts")
    if hmac.compare_digest(_code_hash(c, r["id"], d["salt"], code), d["code_hash"]):
        if not transition(c, r["id"], "accepted", "delivered", delivered_at=_ts()):
            raise E(409, "الطلب اتغير")
        c.execute("UPDATE community_deliveries SET delivered_at=? WHERE request_id=?", (_ts(), r["id"]))
        notify_member(c, ctx["notify"], r["member_id"], "req_status", {"request_id": r["id"]}, kind="req_delivered")
        return 200, {"ok": True, "status": "delivered"}
    # atomic inside the IMMEDIATE transaction: bump counter; third wrong try freezes in the same transaction; COMMIT, then raise
    c.execute("UPDATE community_deliveries SET attempts=attempts+1 WHERE request_id=?", (r["id"],))
    attempts = scalar(c, "SELECT attempts FROM community_deliveries WHERE request_id=?", (r["id"],))
    if attempts >= maxa:
        c.execute("UPDATE community_deliveries SET locked=1 WHERE request_id=?", (r["id"],))
        transition(c, r["id"], "accepted", "review", review_reason="code_attempts")
        audit_log(c, ctx["audit"], user, "community.delivery.frozen", r["id"], {"attempts": attempts})
        c.commit()
        raise E(423, "المحاولات خلصت، الطلب اتجمد للمراجعة")
    c.commit()
    raise E(403, "الكود غلط، باقي %d محاولة" % (maxa - attempts))


def _fee_shadow(c, r):
    ftype = setting(c, "community_fee_type")
    try:
        fval = float(setting(c, "community_fee_value"))
    except (TypeError, ValueError):
        fval = 0.0
    b = r["budget"] or 0.0
    amount = round(b * fval / 100.0, 2) if ftype == "percent" else (fval if ftype == "fixed" else 0.0)
    c.execute("INSERT OR IGNORE INTO community_fees_shadow(request_id,category,budget,fee_type,fee_value,fee_amount,created_at) VALUES(?,?,?,?,?,?,?)",
              (r["id"], r["category"], r["budget"], ftype, fval, amount, _ts()))


def _op_trust(c, a, b, rid):
    w = weights(c)
    prev = scalar(c, """SELECT COUNT(*) FROM community_requests WHERE status='confirmed' AND id<>? AND
                        ((member_id=? AND accepted_by=?) OR (member_id=? AND accepted_by=?))""", (rid, a, b, b, a))
    for me in (a, b):
        if prev == 0:
            add_trust(c, me, w["new_person_op"], "op_new_person", "request:%s" % rid)
        elif prev <= w["repeat_op_max_per_pair"]:
            add_trust(c, me, w["repeat_op"], "op_repeat", "request:%s" % rid)
        mm = row(c, "SELECT * FROM community_members WHERE id=?", (me,))
        # invite credit returns on the invitee's first confirmed op
        if mm["invited_by"] and not mm["invite_credited"]:
            c.execute("UPDATE community_members SET invite_credited=1 WHERE id=?", (me,))
            c.execute("UPDATE community_members SET invite_bonus=invite_bonus+1 WHERE id=?", (mm["invited_by"],))


def r_confirm(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    writable(m)
    r = _get_request(c, ctx["notify"], int(rid), m)
    if r["member_id"] != m["id"]:
        raise E(403, "التأكيد لصاحب الطلب بس")
    if r["status"] == "frozen":
        raise E(409, "الطلب اتقفل بعد المهلة، اتواصل مع المشرف")
    if r["status"] != "delivered":
        raise E(409, "الطلب لسه ما اتسلمش أو اتأكد قبل كده")
    if not transition(c, r["id"], "delivered", "confirmed", confirmed_at=_ts()):
        raise E(409, "الطلب اتأكد قبل كده")
    _op_trust(c, r["member_id"], r["accepted_by"], r["id"])
    _fee_shadow(c, r)
    if r["accepted_by"]:
        notify_member(c, ctx["notify"], r["accepted_by"], "req_status", {"request_id": r["id"]}, kind="req_confirmed")
    return 200, {"ok": True, "status": "confirmed"}


def r_cancel(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    writable(m)
    r = _get_request(c, ctx["notify"], int(rid), m)
    if r["member_id"] != m["id"]:
        raise E(403, "الإلغاء لصاحب الطلب بس")
    if r["accepted_by"] is not None or r["status"] not in ("open", "review") or not transition(c, r["id"], r["status"], "cancelled"):
        raise E(409, "مينفعش تلغي بعد القبول")
    # الطرف التاني: اللي سأل على الطلب قبل الإلغاء (مفيش مقبول قبل القبول)
    for a in rows(c, "SELECT DISTINCT member_id FROM community_request_messages WHERE request_id=? AND kind='ask' AND member_id<>?", (r["id"], m["id"])):
        notify_member(c, ctx["notify"], a["member_id"], "req_status", {"request_id": r["id"]}, kind="req_cancelled")
    return 200, {"ok": True, "status": "cancelled"}


def r_report(c, ctx, user, body, q, rid):
    m = member_of(c, user)
    writable(m)
    r = _get_request(c, ctx["notify"], int(rid), m)
    reason = body.get("reason")
    if reason not in REPORT_REASONS:
        raise E(400, "سبب البلاغ غير صالح")
    text = clean_text(body.get("body"), "وصف البلاغ", 1000)
    if r["member_id"] == m["id"]:
        if not r["accepted_by"]:
            raise E(400, "مفيش طرف تانٍ تبلغ عليه")
        target = r["accepted_by"]
    elif r["accepted_by"] == m["id"] or r["status"] == "open":
        target = r["member_id"]
    else:
        raise E(403, "مش طرف في الطلب ده")
    if scalar(c, "SELECT 1 FROM community_reports WHERE request_id=? AND reporter_member_id=?", (r["id"], m["id"])):
        raise E(409, "بلّغت عن الطلب ده قبل كده")
    grave = 1 if reason in GRAVE_REASONS else 0
    img = body.get("image_token")
    if img:
        take_token(c, m["id"], img, "report")
    cur = c.execute("""INSERT INTO community_reports(request_id,reporter_member_id,reported_member_id,reason,body,image_file_id,grave,created_at)
                       VALUES(?,?,?,?,?,?,?,?)""",
                    (r["id"], m["id"], target, reason, text, img, grave, _ts()))
    return 201, {"id": cur.lastrowid, "status": "open", "escalated": bool(grave)}


def r_reports_mine(c, ctx, user, body, q):
    m = member_of(c, user)
    return 200, [{"id": x["id"], "request_id": x["request_id"], "reason": x["reason"], "status": x["status"],
                  "created_at": x["created_at"]}
                 for x in rows(c, "SELECT * FROM community_reports WHERE reporter_member_id=? ORDER BY id DESC", (m["id"],))]


def r_appeal(c, ctx, user, body, q, pid):
    m = member_of(c, user, allow_banned=True)
    p = row(c, "SELECT * FROM community_penalties WHERE id=? AND member_id=?", (int(pid), m["id"]))
    if not p:
        raise E(404, "العقوبة مش موجودة")
    if p["status"] != "active":
        raise E(409, "العقوبة مش سارية")
    if NOW() > _parse(p["created_at"]) + timedelta(hours=setting_int(c, "community_appeal_hours")):
        raise E(403, "فات ميعاد التظلم")
    text = clean_text(body.get("body"), "نص التظلم", 1000)
    if scalar(c, "SELECT 1 FROM community_appeals WHERE penalty_id=?", (p["id"],)):
        raise E(409, "قدمت تظلم قبل كده")
    cur = c.execute("INSERT INTO community_appeals(penalty_id,member_id,body,created_at) VALUES(?,?,?,?)", (p["id"], m["id"], text, _ts()))
    return 201, {"id": cur.lastrowid, "status": "open"}


def r_penalties_mine(c, ctx, user, body, q):
    m = member_of(c, user, allow_banned=True)
    hrs = setting_int(c, "community_appeal_hours")
    out = []
    for p in rows(c, "SELECT id,kind,days,reason,status,created_at FROM community_penalties WHERE member_id=? ORDER BY id DESC", (m["id"],)):
        end = _parse(p["created_at"]) + timedelta(hours=hrs)
        p["appeal_open_until"] = _iso(end)
        p["appealed"] = bool(scalar(c, "SELECT 1 FROM community_appeals WHERE penalty_id=?", (p["id"],)))
        p["appealable"] = bool(p["status"] == "active" and NOW() <= end and not p["appealed"])
        out.append(p)
    return 200, out


def r_areas_member(c, ctx, user, body, q):
    member_of(c, user)
    return 200, rows(c, "SELECT id,name,status FROM community_areas WHERE status IN('collecting','active') ORDER BY id")


def r_appeals_mine(c, ctx, user, body, q):
    m = member_of(c, user, allow_banned=True)
    return 200, [{"id": a["id"], "penalty_id": a["penalty_id"], "status": a["status"],
                  "decision_reason": a["decision_reason"], "created_at": a["created_at"]}
                 for a in rows(c, "SELECT * FROM community_appeals WHERE member_id=? ORDER BY id DESC", (m["id"],))]


def r_trust(c, ctx, user, body, q):
    m = member_of(c, user, allow_banned=True)
    ev = rows(c, "SELECT delta,reason,created_at FROM community_trust_events WHERE member_id=? ORDER BY id DESC LIMIT 200", (m["id"],))
    return 200, {"total": trust_total(c, m["id"]), "events": ev}


def r_notif(c, ctx, user, body, q):
    m = member_of(c, user)
    if ctx["method"] == "POST":
        for k, v in (body or {}).items():
            if k not in NOTIF_DEFAULTS:
                raise E(400, "مفتاح إشعار غير معروف: %s" % k)
            if v not in (0, 1, True, False):
                raise E(400, "القيمة 0 أو 1")
            c.execute("INSERT OR REPLACE INTO community_notification_prefs(member_id,key,value) VALUES(?,?,?)", (m["id"], k, int(v)))
    prefs = dict(NOTIF_DEFAULTS)
    for p in rows(c, "SELECT key,value FROM community_notification_prefs WHERE member_id=?", (m["id"],)):
        prefs[p["key"]] = p["value"]
    return 200, prefs


# ---------------------------------------------------------------- admin routes


def a_metrics(c, ctx, user, body, q):
    need(c, user, "any")
    wk = _iso(NOW() - timedelta(days=7))
    by = lambda sql: {r["k"]: r["n"] for r in rows(c, sql)}
    confirmed_week = scalar(c, "SELECT COUNT(*) FROM community_requests WHERE status='confirmed' AND confirmed_at>=?", (wk,))
    grave_open = scalar(c, "SELECT COUNT(*) FROM community_reports WHERE grave=1 AND status='open'")
    return 200, {
        "members": by("SELECT status k, COUNT(*) n FROM community_members GROUP BY status"),
        "members_by_stage": by("SELECT stage k, COUNT(*) n FROM community_members GROUP BY stage"),
        "requests": dict({k: 0 for k in ("open", "accepted", "delivered", "confirmed", "cancelled", "review", "rejected", "frozen")},
                         **by("SELECT status k, COUNT(*) n FROM community_requests GROUP BY status")),
        "areas": by("SELECT status k, COUNT(*) n FROM community_areas GROUP BY status"),
        "id_pending": scalar(c, "SELECT COUNT(*) FROM community_members WHERE id_status='pending'"),
        "reports_open": scalar(c, "SELECT COUNT(*) FROM community_reports WHERE status='open'"),
        "appeals_open": scalar(c, "SELECT COUNT(*) FROM community_appeals WHERE status='open'"),
        "confirmed_last_7d": confirmed_week,
        "stop_rules": {"weekly_confirmed_below_5": confirmed_week < 5, "unresolved_trust_issue": grave_open > 0,
                       "freeze_recommended": confirmed_week < 5 or grave_open > 0},
    }


def a_areas(c, ctx, user, body, q):
    need(c, user, "area_lead")
    mine = my_area_ids(c, user)
    if ctx["method"] == "POST":
        if mine is not None:
            raise E(403, "إنشاء منطقة للمدير فقط")
        name = clean_text(body.get("name"), "اسم المنطقة", 60)
        pack = body.get("pack", "village")
        if pack not in AREA_PACKS:
            raise E(400, "حزمة غير صالحة")
        cur = c.execute("INSERT INTO community_areas(name,region,pack,status,created_at) VALUES(?,?,?,?,?)",
                        (name, str(body.get("region", ""))[:60], pack, "locked", _ts()))
        c.execute("""INSERT OR IGNORE INTO community_template_areas(template_id,area_id,active)
                     SELECT id,?,1 FROM community_templates WHERE active=1""", (cur.lastrowid,))
        audit_log(c, ctx["audit"], user, "community.area.create", cur.lastrowid, {"after": {"name": name, "pack": pack}})
        return 201, {"id": cur.lastrowid, "status": "locked"}
    out = rows(c, "SELECT id,name,region,pack,status,lead_member_id,created_at FROM community_areas ORDER BY id")
    if mine is not None:
        out = [a for a in out if a["id"] in mine]
    for a in out:
        a["members"] = scalar(c, "SELECT COUNT(*) FROM community_members WHERE area_id=?", (a["id"],))
        a["ops_week"] = scalar(c, "SELECT COUNT(*) FROM community_requests WHERE area_id=? AND status='confirmed' AND confirmed_at>=?",
                               (a["id"], _iso(NOW() - timedelta(days=7))))
    return 200, out


def a_area_status(c, ctx, user, body, q, aid):
    need(c, user, "manager")
    st = body.get("status")
    if st not in AREA_STATUSES:
        raise E(400, "حالة غير صالحة")
    a = row(c, "SELECT * FROM community_areas WHERE id=?", (int(aid),))
    if not a:
        raise E(404, "المنطقة مش موجودة")
    if st == "active":
        n = scalar(c, "SELECT COUNT(*) FROM community_members WHERE area_id=? AND status<>'banned'", (a["id"],))
        if n < AREA_PACKS.get(a["pack"], 20) or not a["lead_member_id"]:
            raise E(409, "شرط التفعيل: عدد أعضاء %d على الأقل + كبير حتة" % AREA_PACKS.get(a["pack"], 20))
        if scalar(c, "SELECT id_status FROM community_members WHERE id=?", (a["lead_member_id"],)) != "approved":
            raise E(409, "كبير الحتة لازم بطاقته تكون موثقة الأول")
    c.execute("UPDATE community_areas SET status=? WHERE id=?", (st, a["id"]))
    audit_log(c, ctx["audit"], user, "community.area.status", a["id"], {"from": a["status"], "to": st})
    return 200, {"ok": True, "status": st}


def a_invites_generate(c, ctx, user, body, q):
    need(c, user, "area_lead")
    try:
        aid, n = int(body.get("area_id")), int(body.get("count", 1))
    except (TypeError, ValueError):
        raise E(400, "بيانات غير صالحة")
    if not 1 <= n <= 50:
        raise E(400, "العدد من 1 إلى 50")
    if not row(c, "SELECT 1 FROM community_areas WHERE id=?", (aid,)):
        raise E(404, "المنطقة مش موجودة")
    mine = my_area_ids(c, user)
    if mine is not None and aid not in mine:
        raise E(403, "منطقتك بس")
    codes = []
    for _ in range(n):
        code = secrets.token_hex(4).upper()
        c.execute("INSERT INTO community_invites(code_hash,code,area_id,created_by_user,status,created_at) VALUES(?,NULL,?,?, 'unused',?)",
                  (hash_code(code), aid, user["id"], _ts()))
        codes.append(code)  # plaintext shown once, only the hash is stored
    audit_log(c, ctx["audit"], user, "community.invites.generate", aid, {"count": n})
    return 201, {"codes": codes}


def a_id_queue(c, ctx, user, body, q):
    need(c, user, "id_reviewer")
    n, before = page_args(q)
    out = rows(c, """SELECT m.id member_id, m.nickname, m.area_id, a.name area_name, d.created_at submitted_at, d.id doc_id FROM community_members m
                     LEFT JOIN community_areas a ON a.id=m.area_id
                     JOIN community_id_documents d ON d.member_id=m.id AND d.status='pending' AND d.deleted_at IS NULL
                     WHERE m.id_status='pending' AND (? IS NULL OR d.id<?) ORDER BY d.id DESC LIMIT ?""", (before, before, n))
    for o in out:  # one submission holds all three photos, so every kind shares the pending doc id
        o["doc_ids"] = {"front": o["doc_id"], "back": o["doc_id"], "selfie": o["doc_id"]}
    return 200, out


def a_id_review(c, ctx, user, body, q):
    need(c, user, "id_reviewer")
    try:
        mid = int(body.get("member_id"))
    except (TypeError, ValueError):
        raise E(400, "member_id مطلوب")
    dec = body.get("decision")
    if dec not in ("approve", "reject", "retry"):
        raise E(400, "قرار غير صالح")
    reason = (body.get("reason") or "").strip()
    if dec != "approve" and not reason:
        raise E(400, "السبب مطلوب")
    m = row(c, "SELECT * FROM community_members WHERE id=?", (mid,))
    d = row(c, "SELECT id FROM community_id_documents WHERE member_id=? AND status='pending' AND deleted_at IS NULL ORDER BY id DESC", (mid,))
    if not m or not d or m["id_status"] != "pending":
        raise E(404, "مفيش طلب توثيق قيد المراجعة")
    if m["user_id"] == user["id"]:
        raise E(403, "مينفعش تراجع بطاقتك")
    newst = {"approve": "approved", "reject": "rejected", "retry": "retry"}[dec]
    c.execute("UPDATE community_id_documents SET status=?, reviewer_user=?, reason=?, reviewed_at=? WHERE id=?", (newst, user["id"], reason or None, _ts(), d["id"]))
    if dec == "approve":
        c.execute("UPDATE community_members SET id_status='approved', stage='id' WHERE id=?", (mid,))
        w = weights(c)
        add_trust(c, mid, w["id_approved"], "id_approved", "doc:%s" % d["id"])
        if m["invited_by"]:
            add_trust(c, m["invited_by"], w["vouch"], "vouch", "member:%s" % mid)
    else:
        c.execute("UPDATE community_members SET id_status=? WHERE id=?", ("rejected" if dec == "reject" else "none", mid))
    audit_log(c, ctx["audit"], user, "community.id.review", mid, {"decision": dec, "reason": reason})
    notify_member(c, ctx["notify"], mid, "id_result", {"decision": dec})
    return 200, {"ok": True, "id_status": "rejected" if dec == "reject" else ("approved" if dec == "approve" else "none")}


def _id_doc_row(c, mid, kind, q):
    col = {"front": "front_file_id", "back": "back_file_id", "selfie": "selfie_file_id"}.get(kind)
    if not col:
        raise E(400, "نوع الصورة غير صالح")
    sql, args = "SELECT id, %s tok FROM community_id_documents WHERE member_id=? AND deleted_at IS NULL" % col, [int(mid)]
    if q.get("doc_id") not in (None, ""):
        try:
            args.append(int(q["doc_id"]))
        except (TypeError, ValueError):
            raise E(400, "doc_id غير صالح")
        sql += " AND id=?"
    d = row(c, sql + " ORDER BY id DESC", args)
    if not d or not d["tok"]:
        raise E(404, "الصورة مش موجودة")
    return d


def _id_doc_need(c, user, mid):
    """قرار معماري: المالك/المدير يرى الصور دائمًا؛ المراجع يراها فقط ما دامت البطاقة قيد المراجعة."""
    rs = _roles(c, user)
    if "admin" in rs or "manager" in rs:
        return
    if "id_reviewer" not in rs:
        raise E(403, "مالكش صلاحية لده")
    m = row(c, "SELECT id_status FROM community_members WHERE id=?", (int(mid),))
    if not m or m["id_status"] != "pending":
        raise E(403, "عرض صور البطاقة متاح وهي قيد المراجعة فقط")


def a_id_doc_get(c, ctx, user, body, q, mid, kind):
    _id_doc_need(c, user, mid)
    d = _id_doc_row(c, mid, kind, q)
    wm = "reviewer:%s %s" % (user["id"], _ts())
    audit_log(c, ctx["audit"], user, "community.id_view", mid, {"kind": kind, "doc_id": d["id"], "via": "meta"})
    return 200, {"token": d["tok"], "doc_id": d["id"], "kind": kind, "watermark": wm, "download": False,
                 "image_path": "/api/admin/community/id-docs/%s/%s/image?doc_id=%s" % (int(mid), kind, d["id"])}


def a_id_doc_image(c, ctx, user, body, q, mid, kind):
    """Bytes route. Role is re-checked here and every fetch is audited. The wrapper must send
    obj["_headers"] (Cache-Control no-store, X-Content-Type-Options nosniff) and must NOT send Content-Disposition.
    Return convention: obj has "_binary" (bytes) and "_mime"; there is no JSON body."""
    _id_doc_need(c, user, mid)
    d = _id_doc_row(c, mid, kind, q)
    data, mime = read_private(c, d["tok"])
    audit_log(c, ctx["audit"], user, "community.id_view", mid, {"kind": kind, "doc_id": d["id"], "via": "bytes"})
    return 200, {"_binary": data, "_mime": mime,
                 "_headers": {"Cache-Control": "no-store, private", "Pragma": "no-cache", "X-Content-Type-Options": "nosniff"}}


def a_report_image(c, ctx, user, body, q, rid):
    """Bytes route مثل مسار صور البطاقات: إعادة فحص الدور + تدقيق لكل عرض + ترويسات no-store، ولا Content-Disposition."""
    need(c, user, "moderator")
    r = row(c, "SELECT id, image_file_id tok FROM community_reports WHERE id=?", (int(rid),))
    if not r or not r["tok"]:
        raise E(404, "مفيش صورة")
    data, mime = read_private(c, r["tok"])
    audit_log(c, ctx["audit"], user, "community.report_image_view", r["id"], {"via": "bytes"})
    return 200, {"_binary": data, "_mime": mime,
                 "_headers": {"Cache-Control": "no-store, private", "Pragma": "no-cache", "X-Content-Type-Options": "nosniff"}}


def a_id_doc_delete(c, ctx, user, body, q, mid):
    if not is_owner(c, user):
        raise E(403, "حذف صور البطاقات للمالك فقط")
    ds = rows(c, "SELECT id, front_file_id f, back_file_id b, selfie_file_id s FROM community_id_documents WHERE member_id=? AND deleted_at IS NULL", (int(mid),))
    if not ds:
        raise E(404, "مفيش صور")
    n = 0
    for d in ds:
        for tok in (d["f"], d["b"], d["s"]):
            u = row(c, "SELECT stored_name FROM community_uploads WHERE token=?", (tok,)) if tok else None
            if u:
                try:
                    os.remove(os.path.join(upload_dir(), u["stored_name"]))
                except OSError:
                    pass
                c.execute("UPDATE community_uploads SET deleted_at=?, stored_name=NULL WHERE token=?", (_ts(), tok))
                n += 1
        c.execute("UPDATE community_id_documents SET deleted_at=?, deleted_by=?, front_file_id=NULL, back_file_id=NULL, selfie_file_id=NULL WHERE id=?",
                  (_ts(), user["id"], d["id"]))
    audit_log(c, ctx["audit"], user, "community.id.delete", mid, {"docs": len(ds), "files": n})
    return 200, {"ok": True, "deleted_docs": len(ds), "deleted_files": n}


def a_members(c, ctx, user, body, q):
    need(c, user, "moderator")
    sql, args = "SELECT * FROM community_members WHERE 1=1", []
    if q.get("area"):
        sql += " AND area_id=?"
        args.append(q["area"])
    if q.get("stage"):
        sql += " AND stage=?"
        args.append(q["stage"])
    n, before = page_args(q)
    if before:
        sql += " AND id<?"
        args.append(before)
    sql += " ORDER BY id DESC LIMIT %d" % n
    return 200, [{"id": m["id"], "nickname": m["nickname"], "area_id": m["area_id"], "stage": m["stage"], "title": m["title"],
                  "id_status": m["id_status"], "status": m["status"], "suspended_until": m["suspended_until"],
                  "trust": trust_total(c, m["id"])} for m in rows(c, sql, args)]


def a_reveal(c, ctx, user, body, q, mid):
    need(c, user, "manager")
    reason = clean_text(body.get("reason"), "السبب", 300)
    m = row(c, "SELECT user_id FROM community_members WHERE id=?", (int(mid),))
    if not m:
        raise E(404, "العضو مش موجود")
    u = row(c, "SELECT name, phone FROM users WHERE id=?", (m["user_id"],))
    audit_log(c, ctx["audit"], user, "community.identity.reveal", mid, {"reason": reason})
    if not u:
        raise E(404, "المستخدم مش موجود")
    return 200, {"name": u["name"], "phone": u["phone"]}


def a_member_status(c, ctx, user, body, q, mid):
    action = body.get("action")
    if action not in ("suspend", "lift", "ban"):
        raise E(400, "إجراء غير صالح")
    reason = clean_text(body.get("reason"), "السبب", 300)
    m = row(c, "SELECT * FROM community_members WHERE id=?", (int(mid),))
    if not m:
        raise E(404, "العضو مش موجود")
    if action == "ban":
        need(c, user, "manager")
        c.execute("UPDATE community_members SET status='banned', suspended_until=NULL WHERE id=?", (m["id"],))
        c.execute("INSERT INTO community_penalties(member_id,kind,reason,created_by,created_at) VALUES(?,?,?,?,?)", (m["id"], "ban", reason, user["id"], _ts()))
    elif action == "suspend":
        need(c, user, "moderator")
        try:
            days = int(body.get("days", 1))
        except (TypeError, ValueError):
            raise E(400, "عدد الأيام غير صالح")
        rs = _roles(c, user)
        cap = 7 if not ({"admin", "manager"} & rs) else 365
        if not 1 <= days <= cap:
            raise E(400, "الإيقاف من 1 إلى %d يوم" % cap)
        if m["status"] == "banned":
            raise E(409, "العضو محظور")
        until = _iso(NOW() + timedelta(days=days))
        c.execute("UPDATE community_members SET status='suspended', suspended_until=? WHERE id=?", (until, m["id"]))
        c.execute("INSERT INTO community_penalties(member_id,kind,days,reason,created_by,created_at) VALUES(?,?,?,?,?,?)", (m["id"], "suspend", days, reason, user["id"], _ts()))
    else:
        need(c, user, "manager" if m["status"] == "banned" else "moderator")
        c.execute("UPDATE community_members SET status='active', suspended_until=NULL WHERE id=?", (m["id"],))
    audit_log(c, ctx["audit"], user, "community.member." + action, m["id"], {"reason": reason})
    return 200, {"ok": True}


def a_requests(c, ctx, user, body, q):
    need(c, user, "moderator")
    st = q.get("status", "review")
    if st == "":
        st = "all"
    out = []
    n, before = page_args(q)
    for r in rows(c, "SELECT * FROM community_requests WHERE (?='all' OR status=?) AND (? IS NULL OR id<?) ORDER BY id DESC LIMIT ?", (st, st, before, before, n)):
        o = _req_list_item(c, r)
        o["code_attempts"] = scalar(c, "SELECT attempts FROM community_deliveries WHERE request_id=?", (r["id"],))
        o["review_reason"] = r["review_reason"]
        o["data"] = json.loads(r["data"])
        out.append(o)
    return 200, out


def a_moderate(c, ctx, user, body, q, rid):
    need(c, user, "moderator")
    act = body.get("action")
    if act not in ("approve", "reject", "hide"):
        raise E(400, "إجراء غير صالح")
    reason = (body.get("reason") or "").strip()
    if act != "approve" and not reason:
        raise E(400, "السبب مطلوب")
    r = row(c, "SELECT id,status,review_reason,accepted_by,member_id FROM community_requests WHERE id=?", (int(rid),))
    if not r:
        raise E(404, "الطلب مش موجود")
    if act == "hide":
        c.execute("UPDATE community_requests SET hidden=1 WHERE id=?", (r["id"],))
    elif r["status"] not in ("review", "frozen"):
        raise E(409, "الطلب مش قيد المراجعة")
    elif act == "reject":
        if not transition(c, r["id"], r["status"], "rejected", review_reason=reason):
            raise E(409, "الطلب اتغير")
    elif r["status"] == "review" and r["review_reason"] == "code_attempts":
        if not transition(c, r["id"], "review", "accepted", review_reason=None):
            raise E(409, "الطلب اتغير")
        c.execute("UPDATE community_deliveries SET attempts=0, locked=0 WHERE request_id=?", (r["id"],))
    else:
        # review -> open, or frozen -> open (acceptance cleared so it can be accepted again)
        if not transition(c, r["id"], r["status"], "open", review_reason=None, accepted_by=None, accepted_at=None, delivered_at=None):
            raise E(409, "الطلب اتغير")
        c.execute("DELETE FROM community_acceptances WHERE request_id=?", (r["id"],))
        c.execute("DELETE FROM community_deliveries WHERE request_id=?", (r["id"],))
    audit_log(c, ctx["audit"], user, "community.request." + act, r["id"], {"reason": reason, "before": r["status"]})
    notify_member(c, ctx["notify"], r["member_id"], "moderation", {"request_id": r["id"]}, kind="mod_" + act)
    if act == "approve" and row(c, "SELECT 1 x FROM community_requests WHERE id=? AND status='open'", (r["id"],)) and r["status"] == "review":
        notify_area_new(c, ctx["notify"], r["id"])
    return 200, {"ok": True}


def a_templates(c, ctx, user, body, q):
    if ctx["method"] == "POST":
        need(c, user, "manager")
        name = clean_text(body.get("name"), "الاسم", 60)
        tid = _create_template(c, name, clean_text(body.get("category"), "الفئة", 40), body.get("audience", "all"),
                               body.get("women_only"), body.get("fields"), user["id"])
        audit_log(c, ctx["audit"], user, "community.template.create", tid, {"name": name})
        return 201, {"id": tid}
    need(c, user, "any")
    out = []
    for t in rows(c, "SELECT * FROM community_templates ORDER BY id"):
        o = _tmpl_out(c, t)
        o["areas"] = [{"area_id": a["area_id"], "active": bool(a["active"])} for a in rows(c, "SELECT * FROM community_template_areas WHERE template_id=?", (t["id"],))]
        out.append(o)
    return 200, out


def a_tmpl_publish(c, ctx, user, body, q, tid):
    need(c, user, "manager")
    t = row(c, "SELECT * FROM community_templates WHERE id=?", (int(tid),))
    if not t:
        raise E(404, "القالب مش موجود")
    before = row(c, "SELECT fields FROM community_template_versions WHERE id=?", (t["current_version_id"],))["fields"]
    fields = _check_fields(body.get("fields"))
    vid, v = _new_version(c, t["id"], fields, user["id"])
    audit_log(c, ctx["audit"], user, "community.template.publish", t["id"],
              {"version": v, "before": json.loads(before), "after": fields})
    return 201, {"version_id": vid, "version": v}


def a_tmpl_toggle(c, ctx, user, body, q, tid):
    need(c, user, "manager")
    t = row(c, "SELECT * FROM community_templates WHERE id=?", (int(tid),))
    if not t:
        raise E(404, "القالب مش موجود")
    act = 1 if body.get("active") else 0
    c.execute("UPDATE community_templates SET active=? WHERE id=?", (act, t["id"]))
    audit_log(c, ctx["audit"], user, "community.template.toggle", t["id"], {"before": t["active"], "after": act})
    return 200, {"ok": True, "active": bool(act)}


def a_tmpl_area(c, ctx, user, body, q, tid):
    need(c, user, "manager")
    try:
        aid = int(body.get("area_id"))
    except (TypeError, ValueError):
        raise E(400, "area_id مطلوب")
    if not row(c, "SELECT 1 FROM community_templates WHERE id=?", (int(tid),)) or not row(c, "SELECT 1 FROM community_areas WHERE id=?", (aid,)):
        raise E(404, "القالب أو المنطقة مش موجودين")
    act = 1 if body.get("active") else 0
    c.execute("INSERT OR REPLACE INTO community_template_areas(template_id,area_id,active) VALUES(?,?,?)", (int(tid), aid, act))
    audit_log(c, ctx["audit"], user, "community.template.area", tid, {"area_id": aid, "active": act})
    return 200, {"ok": True}


def a_reports(c, ctx, user, body, q):
    need(c, user, "moderator")
    sql, args = "SELECT * FROM community_reports WHERE 1=1", []
    if q.get("status"):
        sql += " AND status=?"
        args.append(q["status"])
    n, before = page_args(q)
    if before:
        sql += " AND id<?"
        args.append(before)
    sql += " ORDER BY id DESC LIMIT %d" % n
    return 200, [{"id": r["id"], "request_id": r["request_id"], "reason": r["reason"], "body": r["body"], "grave": bool(r["grave"]),
                  "status": r["status"], "reporter": _nick(c, r["reporter_member_id"]), "reported": _nick(c, r["reported_member_id"]),
                  "reported_member_id": r["reported_member_id"], "created_at": r["created_at"], "has_image": bool(r["image_file_id"])} for r in rows(c, sql, args)]


def _apply_penalty(c, ctx, user, mid, kind, days, reason, report_id):
    if kind not in ("warning", "suspend", "ban"):
        raise E(400, "نوع العقوبة غير صالح")
    reason = clean_text(reason, "سبب العقوبة", 300)
    if kind == "ban":
        need(c, user, "manager")
        c.execute("UPDATE community_members SET status='banned', suspended_until=NULL WHERE id=?", (mid,))
    elif kind == "suspend":
        days = int(days or 1)
        cap = 365 if ({"admin", "manager"} & _roles(c, user)) else 7
        if not 1 <= days <= cap:
            raise E(400, "الإيقاف من 1 إلى %d يوم" % cap)
        c.execute("UPDATE community_members SET status='suspended', suspended_until=? WHERE id=? AND status<>'banned'",
                  (_iso(NOW() + timedelta(days=days)), mid))
    cur = c.execute("INSERT INTO community_penalties(member_id,report_id,kind,days,reason,created_by,created_at) VALUES(?,?,?,?,?,?,?)",
                    (mid, report_id, kind, days, reason, user["id"], _ts()))
    notify_member(c, ctx["notify"], mid, "moderation", {}, kind="penalty")
    return cur.lastrowid


def a_report_resolve(c, ctx, user, body, q, rid):
    need(c, user, "moderator")
    rep = row(c, "SELECT * FROM community_reports WHERE id=?", (int(rid),))
    if not rep:
        raise E(404, "البلاغ مش موجود")
    if rep["status"] != "open":
        raise E(409, "البلاغ اتحل قبل كده")
    res = body.get("resolution")
    if res not in ("dismiss", "uphold", "false_report"):
        raise E(400, "القرار: dismiss أو uphold أو false_report")
    pen = body.get("penalty")
    w = weights(c)
    pid = None
    if res == "uphold":
        add_trust(c, rep["reported_member_id"], w["report_upheld"], "report_upheld", "report:%s" % rep["id"])
        rm = row(c, "SELECT invited_by FROM community_members WHERE id=?", (rep["reported_member_id"],))
        if rm and rm["invited_by"]:
            add_trust(c, rm["invited_by"], w["vouch_violation"], "vouch_violation", "report:%s" % rep["id"])
        if pen:
            pid = _apply_penalty(c, ctx, user, rep["reported_member_id"], pen.get("type"), pen.get("days"), pen.get("reason"), rep["id"])
    elif res == "false_report":
        add_trust(c, rep["reporter_member_id"], w["false_report"], "false_report", "report:%s" % rep["id"])
        if pen:
            pid = _apply_penalty(c, ctx, user, rep["reporter_member_id"], pen.get("type"), pen.get("days"), pen.get("reason"), rep["id"])
    elif pen:
        raise E(400, "مفيش عقوبة مع قرار الرفض")
    c.execute("UPDATE community_reports SET status='resolved', resolution=?, resolved_by=?, resolved_at=? WHERE id=?", (res, user["id"], _ts(), rep["id"]))
    audit_log(c, ctx["audit"], user, "community.report.resolve", rep["id"], {"resolution": res, "penalty_id": pid})
    notify_member(c, ctx["notify"], rep["reporter_member_id"], "moderation", {"request_id": rep["request_id"]}, kind="report_resolved")
    return 200, {"ok": True, "penalty_id": pid}


def a_appeals(c, ctx, user, body, q):
    need(c, user, "manager")
    n, before = page_args(q)
    return 200, [{"id": a["id"], "penalty_id": a["penalty_id"], "member": _nick(c, a["member_id"]), "body": a["body"], "status": a["status"], "created_at": a["created_at"]}
                 for a in rows(c, "SELECT * FROM community_appeals WHERE (? IS NULL OR id<?) ORDER BY id DESC LIMIT ?", (before, before, n))]


def a_appeal_decide(c, ctx, user, body, q, aid):
    need(c, user, "manager")
    reason = clean_text(body.get("reason"), "سبب القرار", 500)
    a = row(c, "SELECT * FROM community_appeals WHERE id=?", (int(aid),))
    if not a:
        raise E(404, "التظلم مش موجود")
    if a["status"] != "open":
        raise E(409, "التظلم اتقرر قبل كده")
    acc = bool(body.get("accept"))
    c.execute("UPDATE community_appeals SET status=?, decision_reason=?, decided_by=?, decided_at=? WHERE id=?",
              ("accepted" if acc else "rejected", reason, user["id"], _ts(), a["id"]))
    if acc:
        p = row(c, "SELECT * FROM community_penalties WHERE id=?", (a["penalty_id"],))
        c.execute("UPDATE community_penalties SET status='reversed' WHERE id=?", (p["id"],))
        if p["kind"] in ("suspend", "ban"):
            c.execute("UPDATE community_members SET status='active', suspended_until=NULL WHERE id=?", (p["member_id"],))
        if p["report_id"]:
            ev = row(c, "SELECT id FROM community_trust_events WHERE ref=? AND reason='report_upheld' AND member_id=?", ("report:%s" % p["report_id"], p["member_id"]))
            if ev:
                add_trust(c, p["member_id"], -weights(c)["report_upheld"], "appeal_reversal", "appeal:%s" % a["id"])
    audit_log(c, ctx["audit"], user, "community.appeal.decide", a["id"], {"accept": acc, "reason": reason})
    notify_member(c, ctx["notify"], a["member_id"], "appeals", {"appeal_id": a["id"], "accepted": acc})
    return 200, {"ok": True, "status": "accepted" if acc else "rejected"}


def a_trust_weights(c, ctx, user, body, q):
    need(c, user, "manager")
    if ctx["method"] == "POST":
        if not isinstance(body, dict) or not body:
            raise E(400, "الأوزان JSON object")
        cur = weights(c)
        for k, v in body.items():
            if k not in cur or not isinstance(v, (int, float)) or isinstance(v, bool):
                raise E(400, "وزن غير صالح: %s" % k)
        before = dict(cur)
        cur.update(body)
        val = json.dumps(cur)
        if scalar(c, "SELECT 1 FROM settings WHERE key='community_trust_weights'"):
            c.execute("UPDATE settings SET value=? WHERE key='community_trust_weights'", (val,))
        else:
            c.execute("INSERT INTO settings(key,value) VALUES('community_trust_weights',?)", (val,))
        audit_log(c, ctx["audit"], user, "community.trust.weights", "weights", {"before": before, "after": cur})
    return 200, weights(c)


def a_title(c, ctx, user, body, q, direction):
    need(c, user, "manager")
    try:
        m = row(c, "SELECT * FROM community_members WHERE id=?", (int(body.get("member_id")),))
    except (TypeError, ValueError):
        raise E(400, "member_id مطلوب")
    if not m:
        raise E(404, "العضو مش موجود")
    i = TITLES.index(m["title"])
    if direction == "promote":
        t = body.get("title")
        if t not in TITLES or TITLES.index(t) <= i:
            raise E(400, "اللقب لازم يكون أعلى من الحالي")
        if t in ("ابن بلد", "سَنَد") and m["id_status"] != "approved":
            raise E(409, "الترقية محتاجة بطاقة معتمدة")
        new, reason = t, (body.get("reason") or "")
    else:
        reason = clean_text(body.get("reason"), "السبب", 300)
        if i == 0:
            raise E(409, "أقل لقب بالفعل")
        new = TITLES[i - 1]
    c.execute("UPDATE community_members SET title=? WHERE id=?", (new, m["id"]))
    audit_log(c, ctx["audit"], user, "community.title." + direction, m["id"], {"from": m["title"], "to": new, "reason": reason})
    return 200, {"ok": True, "title": new}


def a_area_lead(c, ctx, user, body, q, aid):
    need(c, user, "manager")
    try:
        m = row(c, "SELECT * FROM community_members WHERE id=?", (int(body.get("member_id")),))
    except (TypeError, ValueError):
        raise E(400, "member_id مطلوب")
    a = row(c, "SELECT * FROM community_areas WHERE id=?", (int(aid),))
    if not m or not a:
        raise E(404, "العضو أو المنطقة مش موجودين")
    if m["area_id"] != a["id"] or m["status"] != "active":
        raise E(409, "العضو لازم يكون نشط ومن نفس المنطقة")
    if m["id_status"] != "approved":
        raise E(409, "كبير الحتة لازم يكون موثق بالبطاقة")
    c.execute("UPDATE community_areas SET lead_member_id=? WHERE id=?", (m["id"], a["id"]))
    audit_log(c, ctx["audit"], user, "community.area.lead", a["id"], {"member_id": m["id"], "before": a["lead_member_id"]})
    return 200, {"ok": True}


def a_fees(c, ctx, user, body, q):
    need(c, user, "finance")
    return 200, {"fee_type": setting(c, "community_fee_type"), "fee_value": float(setting(c, "community_fee_value") or 0),
                 "shadow_total": scalar(c, "SELECT COALESCE(SUM(fee_amount),0) FROM community_fees_shadow"),
                 "shadow_count": scalar(c, "SELECT COUNT(*) FROM community_fees_shadow")}


def a_fee_settings(c, ctx, user, body, q):
    need(c, user, "finance")
    ft = body.get("fee_type")
    if ft not in ("fixed", "percent"):
        raise E(400, "fee_type: fixed أو percent")
    try:
        fv = float(body.get("fee_value"))
    except (TypeError, ValueError):
        raise E(400, "fee_value رقم")
    if not math.isfinite(fv) or fv < 0 or fv > 1000000 or (ft == "percent" and fv > 100):
        raise E(400, "قيمة غير صالحة")
    before = {"fee_type": setting(c, "community_fee_type"), "fee_value": setting(c, "community_fee_value")}
    for k, v in (("community_fee_type", ft), ("community_fee_value", repr(fv))):
        if scalar(c, "SELECT 1 FROM settings WHERE key=?", (k,)):
            c.execute("UPDATE settings SET value=? WHERE key=?", (v, k))
        else:
            c.execute("INSERT INTO settings(key,value) VALUES(?,?)", (k, v))
    audit_log(c, ctx["audit"], user, "community.fee.settings", "fees", {"before": before, "after": {"fee_type": ft, "fee_value": fv}})
    return 200, {"ok": True}


def a_fees_shadow(c, ctx, user, body, q):
    need(c, user, "finance")
    return 200, rows(c, "SELECT * FROM community_fees_shadow ORDER BY id DESC LIMIT 500")


def a_fund(c, ctx, user, body, q):
    need(c, user, "finance")
    led = rows(c, "SELECT * FROM community_fund_ledger ORDER BY id DESC LIMIT 500")
    bal = 0.0
    for e in rows(c, "SELECT * FROM community_fund_ledger WHERE status='approved'"):
        bal += e["amount"] if e["kind"] in ("deposit", "adjust") else -e["amount"]
    return 200, {"balance": round(bal, 2), "entries": led}


def a_fund_entry(c, ctx, user, body, q):
    need(c, user, "finance")
    kind = body.get("kind")
    if kind not in FUND_KINDS:
        raise E(400, "نوع الحركة غير صالح")
    try:
        amount = float(body.get("amount"))
    except (TypeError, ValueError):
        raise E(400, "المبلغ رقم")
    if not math.isfinite(amount) or amount <= 0 or amount > 100000000:
        raise E(400, "المبلغ لازم يكون أكبر من صفر وبحد معقول")
    note = clean_text(body.get("note"), "الملاحظة", 300)
    cur = c.execute("INSERT INTO community_fund_ledger(kind,amount,note,ref_id,status,created_by,created_at) VALUES(?,?,?,?,'pending',?,?)",
                    (kind, amount, note, body.get("ref_id"), user["id"], _ts()))
    audit_log(c, ctx["audit"], user, "community.fund.entry", cur.lastrowid, {"kind": kind, "amount": amount})
    return 201, {"id": cur.lastrowid, "status": "pending"}


def a_fund_approve(c, ctx, user, body, q, eid):
    need(c, user, "manager")
    e = row(c, "SELECT * FROM community_fund_ledger WHERE id=?", (int(eid),))
    if not e:
        raise E(404, "الحركة مش موجودة")
    if e["created_by"] == user["id"]:
        raise E(403, "الاعتماد لشخص تاني غير اللي أنشأ الحركة")
    cur = c.execute("UPDATE community_fund_ledger SET status='approved', approved_by=?, approved_at=? WHERE id=? AND status='pending'", (user["id"], _ts(), e["id"]))
    if cur.rowcount != 1:
        raise E(409, "الحركة اتعالجت قبل كده")
    audit_log(c, ctx["audit"], user, "community.fund.approve", e["id"], {"amount": e["amount"]})
    return 200, {"ok": True}


def a_pickup(c, ctx, user, body, q):
    need(c, user, "area_lead")
    if ctx["method"] == "POST":
        try:
            aid, sid = int(body.get("area_id")), int(body.get("shop_id"))
        except (TypeError, ValueError):
            raise E(400, "area_id و shop_id مطلوبين")
        if not row(c, "SELECT 1 FROM community_areas WHERE id=?", (aid,)):
            raise E(404, "المنطقة مش موجودة")
        mine = my_area_ids(c, user)
        if mine is not None and aid not in mine:
            raise E(403, "منطقتك بس")
        try:  # existing table, read only
            ok = row(c, "SELECT id FROM shops WHERE id=?", (sid,))
        except Exception:
            ok = None
        if not ok:
            raise E(404, "المحل مش موجود")
        cur = c.execute("INSERT INTO community_pickup_points(area_id,shop_id,status,created_at) VALUES(?,?, 'active',?)", (aid, sid, _ts()))
        audit_log(c, ctx["audit"], user, "community.pickup.create", cur.lastrowid, {"area_id": aid, "shop_id": sid})
        return 201, {"id": cur.lastrowid}
    mine = my_area_ids(c, user)
    out = [p for p in rows(c, "SELECT id,area_id,shop_id,status,created_at FROM community_pickup_points ORDER BY id DESC") if mine is None or p["area_id"] in mine]
    for p in out:
        p["active"] = p["status"] == "active"
        p["area_name"] = scalar(c, "SELECT name FROM community_areas WHERE id=?", (p["area_id"],))
        try:
            p["shop_name"] = scalar(c, "SELECT name FROM shops WHERE id=?", (p["shop_id"],))
        except Exception:
            p["shop_name"] = None
    return 200, out


def a_pickup_status(c, ctx, user, body, q, pid):
    need(c, user, "area_lead")
    st = body.get("status")
    if st is None and "active" in body:
        st = "active" if body.get("active") else "inactive"
    if st not in ("active", "inactive"):
        raise E(400, "حالة غير صالحة")
    pp = row(c, "SELECT area_id FROM community_pickup_points WHERE id=?", (int(pid),))
    mine = my_area_ids(c, user)
    if pp and mine is not None and pp["area_id"] not in mine:
        raise E(403, "منطقتك بس")
    if c.execute("UPDATE community_pickup_points SET status=? WHERE id=?", (st, int(pid))).rowcount != 1:
        raise E(404, "النقطة مش موجودة")
    audit_log(c, ctx["audit"], user, "community.pickup.status", pid, {"status": st})
    return 200, {"ok": True}


def a_team(c, ctx, user, body, q):
    need(c, user, "manager")
    if ctx["method"] == "GET":
        return 200, rows(c, "SELECT user_id, role FROM community_team_roles ORDER BY user_id")
    src = body if body else q
    try:
        uid = int(src.get("user_id"))
    except (TypeError, ValueError):
        raise E(400, "user_id مطلوب")
    role = src.get("role")
    if role not in TEAM_ROLES:
        raise E(400, "دور غير صالح")
    if ctx["method"] == "POST":
        if not row(c, "SELECT 1 FROM users WHERE id=?", (uid,)):
            raise E(404, "المستخدم مش موجود")
        c.execute("INSERT OR IGNORE INTO community_team_roles(user_id,role) VALUES(?,?)", (uid, role))
        audit_log(c, ctx["audit"], user, "community.team.add", uid, {"role": role})
        return 201, {"ok": True}
    c.execute("DELETE FROM community_team_roles WHERE user_id=? AND role=?", (uid, role))
    audit_log(c, ctx["audit"], user, "community.team.remove", uid, {"role": role})
    return 200, {"ok": True}


def a_me(c, ctx, user, body, q):
    rs = _roles(c, user)
    order = ["admin"] + ["manager", "moderator", "id_reviewer", "area_lead", "finance", "observer"]
    top = next((r for r in order if r in rs), None)
    return 200, {"role": top, "roles": sorted(rs), "is_admin": user.get("role") == "admin", "is_owner": is_owner(c, user)}


SETTING_RULES = {
    "community_enabled": ("bool", None), "community_pilot_regions": ("text", 300),
    "community_daily_post_limit": ("int", (1, 20)), "community_id_grace_days": ("int", (0, 90)),
    "community_fee_type": ("enum", ("fixed", "percent")), "community_fee_value": ("num", (0, 100000)),
    "community_limit_stage1": ("int", (0, 100000)), "community_limit_stage2": ("int", (0, 100000)),
    "community_appeal_hours": ("int", (1, 720)), "community_code_attempts": ("int", (1, 10)),
    "community_confirm_hours": ("int", (2, 720)), "community_accept_hours": ("int", (2, 720)), "community_code_regen_max": ("int", (0, 10)),
    "community_owner_user_id": ("owner_uid", None),
}


def a_settings(c, ctx, user, body, q):
    need(c, user, "manager")
    keys = list(SETTING_RULES) + ["community_trust_weights"]
    if ctx["method"] == "POST":
        if not body:
            raise E(400, "مفيش إعدادات")
        before, after = {}, {}
        for k, v in body.items():
            if k not in SETTING_RULES:  # trust weights have their own route
                raise E(400, "إعداد غير معروف: %s" % k)
            kind, arg = SETTING_RULES[k]
            if kind == "bool":
                if v not in (0, 1, True, False, "0", "1"):
                    raise E(400, "%s: 0 أو 1" % k)
                val = "1" if v in (1, True, "1") else "0"
            elif kind == "int":
                try:
                    iv = int(v)
                except (TypeError, ValueError):
                    raise E(400, "%s: رقم صحيح" % k)
                if isinstance(v, bool) or not arg[0] <= iv <= arg[1]:
                    raise E(400, "%s خارج النطاق" % k)
                val = str(iv)
            elif kind == "num":
                try:
                    nv = float(v)
                except (TypeError, ValueError):
                    raise E(400, "%s: رقم" % k)
                if isinstance(v, bool) or not arg[0] <= nv <= arg[1]:
                    raise E(400, "%s خارج النطاق" % k)
                val = repr(nv)
            elif kind == "enum":
                if v not in arg:
                    raise E(400, "%s: قيمة غير صالحة" % k)
                val = v
            elif kind == "owner_uid":
                if not is_owner(c, user):
                    raise E(403, "تغيير المالك للمالك فقط")
                try:
                    uid = int(v)
                except (TypeError, ValueError):
                    raise E(400, "user id غير صالح")
                if scalar(c, "SELECT 1 FROM users WHERE id=? AND role='admin'", (uid,)) is None:
                    raise E(400, "المالك لازم يكون admin")
                val = str(uid)
            else:
                val = str(v).strip()[:arg]
                if has_phone(val):
                    raise E(400, "قيمة غير صالحة")
            before[k] = setting(c, k)
            after[k] = val
        for k, val in after.items():
            if scalar(c, "SELECT 1 FROM settings WHERE key=?", (k,)):
                c.execute("UPDATE settings SET value=? WHERE key=?", (val, k))
            else:
                c.execute("INSERT INTO settings(key,value) VALUES(?,?)", (k, val))
        audit_log(c, ctx["audit"], user, "community.settings.update", "settings", {"before": before, "after": after})
    return 200, {k: setting(c, k) for k in keys}


def a_template_get(c, ctx, user, body, q, tid):
    need(c, user, "any")
    t = row(c, "SELECT * FROM community_templates WHERE id=?", (int(tid),))
    if not t:
        raise E(404, "القالب مش موجود")
    o = _tmpl_out(c, t)
    o["areas"] = [{"area_id": a["area_id"], "active": bool(a["active"])} for a in rows(c, "SELECT area_id,active FROM community_template_areas WHERE template_id=?", (t["id"],))]
    o["versions"] = [{"id": v["id"], "version": v["version"], "created_at": v["created_at"]} for v in rows(c, "SELECT id,version,created_at FROM community_template_versions WHERE template_id=? ORDER BY version DESC", (t["id"],))]
    return 200, o


def a_invites_list(c, ctx, user, body, q):
    rs = _roles(c, user)
    if not ({"admin", "manager", "moderator", "observer", "area_lead"} & rs):
        raise E(403, "مالكش صلاحية لده")
    mine = my_area_ids(c, user) if "area_lead" in rs and not ({"admin", "manager", "moderator", "observer"} & rs) else None
    n, before = page_args(q)
    sql, args = "SELECT id,area_id,status,inviter_member_id,used_by_member_id,created_at FROM community_invites WHERE (? IS NULL OR id<?)", [before, before]
    if q.get("area"):
        sql += " AND area_id=?"
        args.append(q["area"])
    if q.get("status"):
        sql += " AND status=?"
        args.append(q["status"])
    sql += " ORDER BY id DESC LIMIT ?"
    args.append(n)
    out = []
    for i in rows(c, sql, args):  # codes are never returned here (hash-only for admin-generated)
        if mine is not None and i["area_id"] not in mine:
            continue
        out.append({"id": i["id"], "area_id": i["area_id"], "status": i["status"], "created_at": i["created_at"],
                    "inviter_nickname": _nick(c, i["inviter_member_id"]) if i["inviter_member_id"] else None,
                    "used_by_nickname": _nick(c, i["used_by_member_id"]) if i["used_by_member_id"] else None})
    return 200, out


def a_team_remove(c, ctx, user, body, q):
    ctx = dict(ctx, method="DELETE")
    return a_team(c, ctx, user, body, q)


def a_audit(c, ctx, user, body, q):
    rs = need(c, user, "any")
    sql, args = "SELECT * FROM community_audit WHERE 1=1", []
    full = "admin" in rs or "manager" in rs
    if not full:
        if "moderator" in rs:
            sql += " AND actor=?"
            args.append(user["id"])
        elif "finance" in rs:
            sql += " AND (action LIKE 'community.fee%' OR action LIKE 'community.fund%')"
        else:
            raise E(403, "مالكش صلاحية لده")
    if q.get("actor"):
        sql += " AND actor=?"
        args.append(q["actor"])
    if q.get("action"):
        sql += " AND action LIKE ?"
        args.append(str(q["action"]) + "%")
    if q.get("from"):
        sql += " AND created_at>=?"
        args.append(q["from"])
    if q.get("to"):
        sql += " AND created_at<=?"
        args.append(q["to"])
    try:
        page = max(int(q.get("page", 1)), 1)
    except (TypeError, ValueError):
        page = 1
    total = scalar(c, sql.replace("SELECT *", "SELECT COUNT(*)", 1), args)
    items = rows(c, sql + " ORDER BY id DESC LIMIT 50 OFFSET ?", args + [(page - 1) * 50])
    return 200, {"page": page, "per_page": 50, "total": total, "items": items}


# ---------------------------------------------------------------- routing

ID = r"(\d+)"
ROUTES = [
    # member
    ("POST", r"/api/community/join", r_join, "m"),
    ("GET", r"/api/community/me", r_me, "m"),
    ("POST", r"/api/community/id-docs-upload", r_upload_id, "m"),
    ("POST", r"/api/community/report-upload", r_upload_report, "m"),
    ("POST", r"/api/community/id-docs", r_id_docs, "m"),
    ("POST", r"/api/community/requests/%s/id-docs" % ID, r_id_docs, "m"),
    ("GET", r"/api/community/areas", r_areas_member, "m"),
    ("GET", r"/api/community/penalties/mine", r_penalties_mine, "m"),
    ("POST", r"/api/community/requests/%s/code/regenerate" % ID, r_code_regen, "m"),
    ("POST", r"/api/community/invites", r_invite_create, "m"),
    ("GET", r"/api/community/invites", r_invite_list, "m"),
    ("GET", r"/api/community/templates", r_templates, "m"),
    ("POST", r"/api/community/requests", r_request_create, "m"),
    ("GET", r"/api/community/requests", r_request_list, "m"),
    ("GET", r"/api/community/requests/%s" % ID, r_request_get, "m"),
    ("POST", r"/api/community/requests/%s/ask" % ID, r_ask, "m"),
    ("POST", r"/api/community/requests/%s/reply" % ID, r_reply, "m"),
    ("POST", r"/api/community/requests/%s/accept" % ID, r_accept, "m"),
    ("POST", r"/api/community/requests/%s/code" % ID, r_code, "m"),
    ("POST", r"/api/community/requests/%s/deliver" % ID, r_deliver, "m"),
    ("POST", r"/api/community/requests/%s/confirm" % ID, r_confirm, "m"),
    ("POST", r"/api/community/requests/%s/cancel" % ID, r_cancel, "m"),
    ("POST", r"/api/community/requests/%s/report" % ID, r_report, "m"),
    ("GET", r"/api/community/reports/mine", r_reports_mine, "m"),
    ("POST", r"/api/community/penalties/%s/appeal" % ID, r_appeal, "m"),
    ("GET", r"/api/community/appeals/mine", r_appeals_mine, "m"),
    ("GET", r"/api/community/trust", r_trust, "m"),
    ("GET", r"/api/community/notif-prefs", r_notif, "m"),
    ("POST", r"/api/community/notif-prefs", r_notif, "m"),
    # admin
    ("GET", r"/api/admin/community/metrics", a_metrics, "a"),
    ("GET", r"/api/admin/community/areas", a_areas, "a"),
    ("POST", r"/api/admin/community/areas", a_areas, "a"),
    ("POST", r"/api/admin/community/areas/%s/status" % ID, a_area_status, "a"),
    ("POST", r"/api/admin/community/areas/%s/lead" % ID, a_area_lead, "a"),
    ("POST", r"/api/admin/community/invites/generate", a_invites_generate, "a"),
    ("GET", r"/api/admin/community/id-queue", a_id_queue, "a"),
    ("POST", r"/api/admin/community/id-review", a_id_review, "a"),
    ("GET", r"/api/admin/community/id-docs/%s/(front|back|selfie)" % ID, a_id_doc_get, "a"),
    ("GET", r"/api/admin/community/id-docs/%s/(front|back|selfie)/image" % ID, a_id_doc_image, "a"),
    ("DELETE", r"/api/admin/community/id-docs/%s" % ID, a_id_doc_delete, "a"),
    ("GET", r"/api/admin/community/members", a_members, "a"),
    ("POST", r"/api/admin/community/members/%s/reveal-identity" % ID, a_reveal, "a"),
    ("POST", r"/api/admin/community/members/%s/status" % ID, a_member_status, "a"),
    ("GET", r"/api/admin/community/requests", a_requests, "a"),
    ("POST", r"/api/admin/community/requests/%s/moderate" % ID, a_moderate, "a"),
    ("GET", r"/api/admin/community/templates", a_templates, "a"),
    ("POST", r"/api/admin/community/templates", a_templates, "a"),
    ("POST", r"/api/admin/community/templates/%s/publish" % ID, a_tmpl_publish, "a"),
    ("POST", r"/api/admin/community/templates/%s/toggle" % ID, a_tmpl_toggle, "a"),
    ("POST", r"/api/admin/community/templates/%s/areas" % ID, a_tmpl_area, "a"),
    ("GET", r"/api/admin/community/reports", a_reports, "a"),
    ("GET", r"/api/admin/community/report-images/%s" % ID, a_report_image, "a"),
    ("POST", r"/api/admin/community/reports/%s/resolve" % ID, a_report_resolve, "a"),
    ("GET", r"/api/admin/community/appeals", a_appeals, "a"),
    ("POST", r"/api/admin/community/appeals/%s/decide" % ID, a_appeal_decide, "a"),
    ("GET", r"/api/admin/community/trust-weights", a_trust_weights, "a"),
    ("POST", r"/api/admin/community/trust-weights", a_trust_weights, "a"),
    ("POST", r"/api/admin/community/titles/promote", lambda *a: a_title(*a, "promote"), "a"),
    ("POST", r"/api/admin/community/titles/demote", lambda *a: a_title(*a, "demote"), "a"),
    ("GET", r"/api/admin/community/fees", a_fees, "a"),
    ("POST", r"/api/admin/community/fees/settings", a_fee_settings, "a"),
    ("GET", r"/api/admin/community/fees/shadow", a_fees_shadow, "a"),
    ("GET", r"/api/admin/community/fund", a_fund, "a"),
    ("POST", r"/api/admin/community/fund/entry", a_fund_entry, "a"),
    ("POST", r"/api/admin/community/fund/%s/approve" % ID, a_fund_approve, "a"),
    ("GET", r"/api/admin/community/pickup-points", a_pickup, "a"),
    ("POST", r"/api/admin/community/pickup-points", a_pickup, "a"),
    ("POST", r"/api/admin/community/pickup-points/%s/status" % ID, a_pickup_status, "a"),
    ("GET", r"/api/admin/community/me", a_me, "a"),
    ("GET", r"/api/admin/community/settings", a_settings, "a"),
    ("POST", r"/api/admin/community/settings", a_settings, "a"),
    ("GET", r"/api/admin/community/templates/%s" % ID, a_template_get, "a"),
    ("GET", r"/api/admin/community/invites", a_invites_list, "a"),
    ("POST", r"/api/admin/community/team/remove", a_team_remove, "a"),
    ("GET", r"/api/admin/community/team", a_team, "a"),
    ("POST", r"/api/admin/community/team", a_team, "a"),
    ("DELETE", r"/api/admin/community/team", a_team, "a"),
    ("GET", r"/api/admin/community/audit", a_audit, "a"),
]
_COMPILED = [(m, re.compile("^" + p + "/?$"), f, k) for m, p, f, k in ROUTES]


def is_community_path(path):
    return path.startswith("/api/community/") or path.startswith("/api/admin/community/") or path in ("/api/community", "/api/admin/community")


def handle(c, method, path, query, body, user, audit=None, notify=None, delete_file=None, headers=None):
    """Returns None for non-community paths, else (status, obj). Raises E on errors (after rollback)."""
    path = path.split("?")[0]
    if not is_community_path(path):
        return None
    enabled = scalar(c, "SELECT value FROM settings WHERE key='community_enabled'") in ("1", 1, "true", "True")
    # Public, read-only feature discovery: the homepage must know whether to show the section
    # without requiring the visitor to be logged in or already enrolled in the community.
    if path == "/api/community/status":
        if method != "GET":
            raise E(405, "طريقة غير مسموحة")
        return 200, {"enabled": bool(enabled)}
    # Keep the manager bootstrap reachable while the feature is off, but expose no member data
    # or operational endpoints until the owner enables the feature.
    if not enabled and path not in ("/api/admin/community/me", "/api/admin/community/settings"):
        raise E(404, "غير موجود")
    if not user or not user.get("id"):
        raise E(401, "لازم تسجل دخول")
    query = {k: (v[0] if isinstance(v, (list, tuple)) else v) for k, v in (query or {}).items()}
    body = body if isinstance(body, dict) else {}
    path_known = False
    for m, rx, fn, kind in _COMPILED:
        mt = rx.match(path)
        if not mt:
            continue
        path_known = True
        if m != method:
            continue
        ctx = {"method": method, "audit": audit, "notify": notify, "delete_file": delete_file, "headers": headers or {}}
        try:
            if c.in_transaction:
                c.commit()
            if method != "GET":
                c.execute("BEGIN IMMEDIATE")  # one write lock for accept / limits / attempts / confirm
                sweep(c, notify)
            res = fn(c, ctx, user, body, query, *mt.groups())
            c.commit()
            return res
        except Exception:
            c.rollback()
            raise
    raise E(405 if path_known else 404, "غير موجود")

import math
import html as html_lib
from datetime import datetime
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError
import base64, sqlite3, json, os, secrets, hashlib, hmac, sys, time, mimetypes, re, threading, ipaddress
import notif, account, client_extras, errorlog, staffperms, admin_notifications, idempotency, region_scope, region_cleanup
from core import name_en  # الأسماء الإنجليزية (name_en): ترحيل إضافي + fallback للعربية
from core import region_rules  # قواعد المنطقة الواحدة: مناطق التجربة + محافظة النقطة + أقرب مركز
from core import name_en as _names  # نفس الموديول باسم تاني: بعض الدوال فيها متغير محلي اسمه name_en
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import urlparse, parse_qs, quote
from urllib.request import urlopen
from urllib.error import HTTPError, URLError
import market
import community

import gsearch, products, product_orders, provider_delivery, shops, shop_delivery, cart, shop_delivery_stats, rx, chat, overview, fcm, exchange, lsocial, bulk_import, shop_bulk_import, push_broadcast
from core.rebuild import rebuild_table
from core import guarded_sqlite  # إعادة بناء جدول بأمان (فئة عيب 8 ديسمبر 2026)
from core import indexes  # فهارس ناقصة على أعمدة المسار الساخن (قايمة نقاط التعليق 10 ديسمبر 2026)
ORDER_OFFER_COLUMNS = ("order_id", "courier_id", "status", "offered_at", "responded_at", "rounds")
from core.helpers import (
    E, err_code, hp, hpw, pw_check, PBKDF2_PW_ITERS, PBKDF2_PW_ITERS_LEGACY, geo_pair, haversine_km, listing_flags, norm_ar, norm_search, toint,
    wa_to_local, wa_codes, wa_link, _wa_stored, _b64u,
    _exif_orientation, strip_image_metadata, check_admin_password, image_dimensions,
    PHONE, AR_DIGITS, WA_NUMBER, WEAK_ADMIN_PW, _AR,
    error_catalog, catalog_entry, ERR_CODES,
)
import domains.features

# «الدايرة» — ربط حزمة A ببيئة الخادم (عمل المُدمِج، مراجعة المعمارية 2:34):
if os.environ.get("LAQINO_COMMUNITY_UPLOADS"):
    os.environ.setdefault("COMMUNITY_PRIVATE_DIR", os.environ["LAQINO_COMMUNITY_UPLOADS"])  # صور البطاقات/البلاغات في مجلد مستقل 0700 خارج /api/files
community.E = E  # أخطاء الحزمة من فئة الخادم (E(code,msg)) فلا يصل 500 للعميل
def _community_strip(raw, mime):
    try: return strip_image_metadata(raw)  # strip_image_metadata من core/helpers: يزيل EXIF/GPS ويحفظ الاتجاه والألوان
    except ValueError: raise E(400, "الصورة تالفة أو غير مدعومة، جرّب صورة أخرى")
community.strip_hook = _community_strip
_COMMUNITY_NOTIF_TEXT = {"community.replies": "رد جديد على طلبك في الدايرة", "community.accepts": "طلبك اتقبل في الدايرة", "community.code": "تحديث كود التسليم", "community.id_result": "نتيجة توثيق البطاقة", "community.area_new": "خبر منطقتك في الدايرة", "community.appeals": "تحديث على التظلم", "community.admin_news": "خبر من إدارة الدايرة", "community.member_joined": "عضو جديد انضم للدايرة", "community.req_delivered": "طلبك اتسلّم، أكّد الاستلام", "community.req_confirmed": "صاحب الطلب أكّد التسليم", "community.req_cancelled": "طلب سألت عليه اتلغى", "community.mod_approve": "تمت مراجعة طلبك والموافقة عليه", "community.mod_reject": "طلبك اتراجع ومتنشرش", "community.mod_hide": "طلبك اتخفى بعد المراجعة", "community.report_resolved": "اتقرر بلاغك في الدايرة", "community.penalty": "إجراء على حسابك في الدايرة", "community.id_queue": "طلب توثيق جديد للمراجعة"}
def _community_handle(h, c, u, method, path, q):
    """موائم handle(h,c,u,method,path,q) لحزمة الدايرة A؛ قرار مسجل: لا تشفير ثابت للصور (لا مكتبة في stdlib) — نعتمد صلاحيات المجلد وتشفير القرص."""
    if not community.is_community_path(path): return False
    body = None
    if method in ("POST", "PUT", "PATCH", "DELETE"):
        body = h.body(6_000_000 if path.endswith(("/id-docs-upload", "/report-upload")) else 100_000)
    user = {"id": u["id"], "role": u["role"]} if u else None
    pushes = []
    def _notify(uid, kind, payload):  # نفس اتصال المعاملة، والدفع الخارجي بعد نجاح الرد فقط؛ الحمولة نوع ورقم طلب فقط
        try:
            c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)",
                      (uid, "community", "دايرة لاقينو", _COMMUNITY_NOTIF_TEXT.get(kind, "تحديث جديد في الدايرة"), "/community.html", "community_request", (payload or {}).get("request_id"), int(time.time())))
            pushes.append(uid)
        except Exception as e: print("community notify failed:", e, file=sys.stderr)
    r = community.handle(c, method, path, q, body, user, audit=audit, notify=_notify, headers=h.headers)
    if r is None: return False
    status, obj = r
    if isinstance(obj, dict) and isinstance(obj.get("_binary"), (bytes, bytearray)):
        # مسار الحزمة أعاد فحص الدور وكتب community.id_view في التدقيق؛ نبث البايتات بترويسات الحزمة (no-store) وبلا Content-Disposition أبدًا
        h.send(status, None, obj.get("_mime") or "application/octet-stream", bytes(obj["_binary"]), dict(obj.get("_headers") or {}))
    else:
        h.send(status, obj)
    for uid in set(pushes):
        try: _user_event_push(uid, "community", "/community.html")
        except Exception as e: print("community push failed:", e, file=sys.stderr)
    return True

import domains.regions
import domains.prefs as prefs

def _dsel(en=False):
    """SELECT الأطباء مع تخصص/منطقة بلغة الطلب (ترتيب الأعمدة بس، مش تعديل داتا)."""
    sp = name_en.name_sql("s", en)
    rg = name_en.name_sql("rg", en)
    # اللغتين مع بعض (قرار لاقينو 10 ديسمبر 2026): specialty/region_name بيفضلوا
    # زي ما هما على حسب لغة الطلب للتوافق، ومعاهم specialty_ar/en وregion_name_ar/en
    # عشان التطبيق يختار وقت العرض من غير طلب جديد.
    return ("SELECT d.*," + sp + " specialty," + rg + " region_name,"
            " s.name_ar specialty_ar, s.name_en specialty_en,"
            " rg.name_ar region_name_ar, rg.name_en region_name_en FROM doctors d"
            " JOIN specialties s ON s.id=d.specialty_id JOIN regions rg ON rg.id=d.region_id")


DB = os.environ.get("LAQINO_DB", "laqino.db")
DATA_DIR = os.path.dirname(DB) or "."  # مجلد البيانات (volume على Railway: /data)
BOOT_AT = time.time()  # لحظة إقلاع العملية: أي تغيير فيه معناها إعادة تشغيل
BOOT_ID = secrets.token_hex(6)  # هوية الإقلاع: تتغير مع كل تشغيل جديد للعملية
UP = os.environ.get("LAQINO_UPLOADS", "uploads")

HOME_CAMPAIGN_SCREENS = {
    "medical.home": {"label": "الخدمات الطبية — الرئيسية", "href": "/?screen=medical.home"},
    "medical.prescription": {"label": "إرسال روشتة", "href": "/?screen=medical.prescription"},
    "medical.ask": {"label": "اسأل عن دواء", "href": "/?screen=medical.ask"},
    "medical.doctors": {"label": "الأطباء", "href": "/?screen=medical.doctors"},
    "medical.labs": {"label": "المعامل", "href": "/?screen=medical.labs"},
    "medical.products": {"label": "منتجات الصيدليات", "href": "/?screen=medical.products"},
    "market.home": {"label": "سوق لاقينو", "href": "/?screen=market.home"},
    "market.add": {"label": "إضافة إعلان للسوق", "href": "/?market-add=1"},
    "services": {"label": "الخدمات المحلية", "href": "/?screen=services"},
    "delivery": {"label": "إنشاء طلب توصيل", "href": "/?screen=delivery"},
    "account": {"label": "حسابي وطلباتي", "href": "/?screen=account"},
}


CAMPAIGN_MIN_IMAGE = (1200, 675)  # أقل مقاس لصورة إعلان الرئيسية (16:9) — نفس الحد في لوحة الإدارة


def campaign_image_dims(c, image_id):
    """مقاس صورة الإعلان من الملف المحفوظ، أو None لو مش مقروء."""
    f = c.execute("SELECT path FROM files WHERE id=?", (image_id,)).fetchone()
    if not f:
        return None
    try:
        raw = open(os.path.join(UP, f["path"]), "rb").read()
    except OSError:
        return None
    return image_dimensions(raw)


def home_campaign_today():
    """Return today's date in Cairo, honoring daylight-saving changes."""
    try:
        return datetime.now(ZoneInfo("Africa/Cairo")).date()
    except (ZoneInfoNotFoundError, OSError):
        # Last-resort fallback uses the host's configured local timezone, never a fixed UTC offset.
        return datetime.now().astimezone().date()

ROOT = os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "static"))
MIME = {".webmanifest": "application/manifest+json", ".js": "text/javascript", ".png": "image/png", ".webp": "image/webp"}
SCHEMA = """
PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS regions(id INTEGER PRIMARY KEY, parent_id INTEGER REFERENCES regions(id),
 level TEXT NOT NULL CHECK(level IN('country','governorate','markaz','zone')),  -- قرار المالك 6 ديسمبر 2026: مستوى «قرية» اتشال من النظام (المركز يغطي نفسه)
 slug TEXT UNIQUE NOT NULL, name_ar TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 0, sort INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, phone TEXT UNIQUE NOT NULL, name TEXT NOT NULL,
 pw_hash TEXT NOT NULL, salt TEXT NOT NULL,
 role TEXT NOT NULL DEFAULT 'customer' CHECK(role IN('customer','seller','medical_provider','courier','staff','admin')),
 region_id INTEGER REFERENCES regions(id), created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS sessions(token_hash TEXT PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), expires INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS throttle(k TEXT NOT NULL, ts INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_throttle_k ON throttle(k,ts);
CREATE INDEX IF NOT EXISTS ix_throttle_ts ON throttle(ts);
CREATE TABLE IF NOT EXISTS audit_log(id INTEGER PRIMARY KEY, actor_id INTEGER, action TEXT NOT NULL, target TEXT, detail TEXT, at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_audit_action_target ON audit_log(action,target,at);
CREATE TABLE IF NOT EXISTS categories(id INTEGER PRIMARY KEY, parent_id INTEGER REFERENCES categories(id),
 section TEXT NOT NULL CHECK(section IN('medical','souq','delivery','services')), slug TEXT UNIQUE NOT NULL, name_ar TEXT NOT NULL,
 sort INTEGER DEFAULT 0, is_active INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS category_fields(id INTEGER PRIMARY KEY, category_id INTEGER NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
 key TEXT NOT NULL, label_ar TEXT NOT NULL, type TEXT NOT NULL CHECK(type IN('text','price','number','image','date','select','location')),
 required INTEGER NOT NULL DEFAULT 0, searchable INTEGER NOT NULL DEFAULT 0, options TEXT, sort INTEGER DEFAULT 0, UNIQUE(category_id,key));
CREATE TABLE IF NOT EXISTS listings(id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), category_id INTEGER NOT NULL REFERENCES categories(id),
 region_id INTEGER NOT NULL REFERENCES regions(id), title TEXT NOT NULL, description TEXT, price REAL, data TEXT,
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','rejected','deleted')), reject_reason TEXT, created_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_listings ON listings(status,category_id,region_id);
CREATE INDEX IF NOT EXISTS ix_listings_owner_id ON listings(user_id,id DESC);
CREATE TABLE IF NOT EXISTS couriers(user_id INTEGER PRIMARY KEY REFERENCES users(id), status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','suspended','rejected')),
 region_id INTEGER NOT NULL REFERENCES regions(id), is_available INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS vehicle_types(key TEXT PRIMARY KEY, name_ar TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN(0,1)), sort INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS region_fees(region_id INTEGER PRIMARY KEY REFERENCES regions(id), fee REAL NOT NULL CHECK(fee>=0));
CREATE TABLE IF NOT EXISTS region_neighbors(region_id INTEGER NOT NULL REFERENCES regions(id), neighbor_id INTEGER NOT NULL REFERENCES regions(id), PRIMARY KEY(region_id,neighbor_id));
CREATE TABLE IF NOT EXISTS password_resets(user_id INTEGER PRIMARY KEY REFERENCES users(id), code_hash TEXT NOT NULL, salt TEXT NOT NULL, expires INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, issued_by INTEGER, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS push_subs(endpoint TEXT PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS push_keys(id INTEGER PRIMARY KEY CHECK(id=1), priv TEXT NOT NULL, pub TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS delivery_orders(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES users(id), region_id INTEGER NOT NULL REFERENCES regions(id),
 pickup_text TEXT NOT NULL, dropoff_text TEXT NOT NULL, details TEXT, fee REAL NOT NULL, courier_id INTEGER REFERENCES users(id),
 status TEXT NOT NULL DEFAULT 'searching' CHECK(status IN('searching','assigned','heading_pickup','picked_up','heading_customer','arrived','awaiting_confirmation','completed','cancelled','disputed')),
 commission REAL NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS order_events(id INTEGER PRIMARY KEY, order_id INTEGER NOT NULL, actor_id INTEGER, from_status TEXT, to_status TEXT NOT NULL, at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_orders ON delivery_orders(status,region_id);
CREATE INDEX IF NOT EXISTS ix_delivery_customer_id ON delivery_orders(customer_id,id DESC);
CREATE INDEX IF NOT EXISTS ix_order_events_order_status_at ON order_events(order_id,to_status,at);
CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS wallet_entries(id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), kind TEXT NOT NULL CHECK(kind IN('topup','commission','reversal')),
 amount REAL NOT NULL, ref_type TEXT NOT NULL, ref_id INTEGER NOT NULL, created_at INTEGER NOT NULL, UNIQUE(kind,ref_type,ref_id));
CREATE TABLE IF NOT EXISTS topup_requests(id INTEGER PRIMARY KEY, courier_id INTEGER NOT NULL REFERENCES users(id), amount REAL NOT NULL CHECK(amount>0),
 transfer_ref TEXT NOT NULL UNIQUE, note TEXT, status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','rejected')), reason TEXT, reviewed_by INTEGER, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS wallet_adjustments(id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), amount REAL NOT NULL CHECK(amount!=0), reason TEXT NOT NULL,
 admin_id INTEGER NOT NULL REFERENCES users(id), request_key TEXT, created_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_wadj_user ON wallet_adjustments(user_id);
CREATE UNIQUE INDEX IF NOT EXISTS ux_wadj_key ON wallet_adjustments(admin_id,request_key) WHERE request_key IS NOT NULL;
CREATE TABLE IF NOT EXISTS ratings(order_id INTEGER PRIMARY KEY REFERENCES delivery_orders(id), customer_id INTEGER NOT NULL, courier_id INTEGER NOT NULL,
 stars INTEGER NOT NULL CHECK(stars BETWEEN 1 AND 5), comment TEXT, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS providers(user_id INTEGER PRIMARY KEY REFERENCES users(id), name_ar TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'pharmacy' CHECK(kind IN('pharmacy')),
 region_id INTEGER NOT NULL REFERENCES regions(id), address TEXT, status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','suspended','rejected')), created_at INTEGER NOT NULL,
 lat REAL, lng REAL, distribution_enabled INTEGER NOT NULL DEFAULT 1 CHECK(distribution_enabled IN(0,1)), logo_file_id INTEGER, cover_file_id INTEGER);
CREATE TABLE IF NOT EXISTS files(id INTEGER PRIMARY KEY, owner_id INTEGER NOT NULL REFERENCES users(id), path TEXT NOT NULL, mime TEXT NOT NULL, size INTEGER NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS provider_stock(provider_id INTEGER NOT NULL REFERENCES providers(user_id), name_norm TEXT NOT NULL, medicine_name TEXT NOT NULL, available INTEGER NOT NULL, price REAL, confirmed_at INTEGER NOT NULL, PRIMARY KEY(provider_id,name_norm));
CREATE TABLE IF NOT EXISTS medicine_inquiries(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES users(id), region_id INTEGER NOT NULL REFERENCES regions(id), medicine_name TEXT NOT NULL, note TEXT,
 status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','closed','cancelled','expired')), created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS inquiry_responses(inquiry_id INTEGER NOT NULL REFERENCES medicine_inquiries(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id),
 status TEXT NOT NULL CHECK(status IN('available','unavailable','needs_confirmation')), price REAL, note TEXT, updated_at INTEGER NOT NULL, PRIMARY KEY(inquiry_id,provider_id));
CREATE TABLE IF NOT EXISTS prescriptions(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES users(id), region_id INTEGER NOT NULL REFERENCES regions(id), file_id INTEGER REFERENCES files(id), note TEXT,
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','forwarded','closed')), created_at INTEGER NOT NULL, kind TEXT NOT NULL DEFAULT 'rx' CHECK(kind IN('rx','item')));
CREATE TABLE IF NOT EXISTS prescription_access(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), PRIMARY KEY(prescription_id,provider_id));
CREATE TABLE IF NOT EXISTS prescription_responses(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id),
 status TEXT NOT NULL CHECK(status IN('available','unavailable','needs_confirmation')), price REAL, note TEXT, updated_at INTEGER NOT NULL, PRIMARY KEY(prescription_id,provider_id));
CREATE TABLE IF NOT EXISTS medical_delivery_links(order_id INTEGER PRIMARY KEY REFERENCES delivery_orders(id), source_type TEXT NOT NULL CHECK(source_type IN('inquiry','prescription')), source_id INTEGER NOT NULL, provider_id INTEGER NOT NULL REFERENCES providers(user_id), created_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_mdl ON medical_delivery_links(source_type,source_id,provider_id);
CREATE INDEX IF NOT EXISTS ix_cat_section ON categories(section,parent_id);
CREATE INDEX IF NOT EXISTS ix_regions_parent ON regions(parent_id);
CREATE TABLE IF NOT EXISTS order_offers(order_id INTEGER NOT NULL REFERENCES delivery_orders(id), courier_id INTEGER NOT NULL REFERENCES users(id),
 status TEXT NOT NULL DEFAULT 'offered' CHECK(status IN('offered','rejected','expired','accepted','lost','admin_pulled')), offered_at INTEGER NOT NULL, responded_at INTEGER, rounds INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(order_id,courier_id));
CREATE TABLE IF NOT EXISTS specialties(id INTEGER PRIMARY KEY, name_ar TEXT NOT NULL UNIQUE, name_norm TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS doctors(id INTEGER PRIMARY KEY, name_ar TEXT NOT NULL, name_norm TEXT NOT NULL, specialty_id INTEGER NOT NULL REFERENCES specialties(id), region_id INTEGER NOT NULL REFERENCES regions(id),
 clinic_name TEXT, address TEXT, schedule TEXT, phone TEXT, whatsapp TEXT, bio TEXT, is_published INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_doctors ON doctors(is_published,specialty_id,region_id);
CREATE TABLE IF NOT EXISTS labs(id INTEGER PRIMARY KEY, name_ar TEXT NOT NULL, name_norm TEXT NOT NULL, region_id INTEGER NOT NULL REFERENCES regions(id), address TEXT, hours TEXT, tests TEXT, home_visit INTEGER NOT NULL DEFAULT 0,
 phone TEXT, whatsapp TEXT, is_published INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS ix_labs ON labs(is_published,region_id);
CREATE TABLE IF NOT EXISTS courier_documents(courier_id INTEGER NOT NULL REFERENCES couriers(user_id), kind TEXT NOT NULL CHECK(kind IN('id_front','id_back','selfie')), file_id INTEGER NOT NULL REFERENCES files(id), created_at INTEGER NOT NULL, PRIMARY KEY(courier_id,kind));
CREATE TABLE IF NOT EXISTS phone_verifications(phone TEXT NOT NULL, purpose TEXT NOT NULL CHECK(purpose IN('register','reset')), code TEXT NOT NULL, expires INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, verified_at INTEGER, created_at INTEGER NOT NULL, PRIMARY KEY(phone,purpose));
"""
def opt_en(v, hi=120):
    """name_en اختياري: None/الفارغ => NULL (فيرجع العرض للعربية)، وإلا نص مقصوص. لا يمسّ name_ar أبدًا."""
    if v in (None, ""): return None
    t = str(v).strip()
    return t[:hi] if t else None


def _boot_mark():
    """يسجّل كل إقلاع في ملف داخل مجلد البيانات (يبقى بعد إعادة التشغيل) ويرجع عدد مرات التشغيل."""
    try:
        p = os.path.join(DATA_DIR, "boot_count")
        try:
            n = int(open(p, encoding="utf-8").read().strip() or "0")
        except (OSError, ValueError):
            n = 0
        n += 1
        with open(p, "w", encoding="utf-8") as f:
            f.write(str(n))
        return n
    except OSError:
        return None


def db():
    c = sqlite3.connect(DB, timeout=10, factory=guarded_sqlite.GuardedConnection); c.row_factory = sqlite3.Row; c.execute("PRAGMA foreign_keys=ON"); c.execute("PRAGMA busy_timeout=10000")
    guarded_sqlite.install(c)  # قفل DDL على main: أي CREATE/DROP/ALTER برة rebuild_table بيرمي SchemaLocked
    if not getattr(db, "wal", False):
        try: c.execute("PRAGMA journal_mode=WAL"); db.wal = True  # concurrent readers during writes; persists in the db file
        except sqlite3.Error: pass
    return c
_BOOT_THREAD = None  # الخيط اللي مسموح له يفتح اتصال إقلاع (main فقط: init والسكربتات)


def boot_db():
    """اتصال الإقلاع: DDL مسموح — لـserver.init والتيستات اللي بتحاكي الإقلاع فقط.
    أي نداء من خيط غير الخيط الرئيسي (معالج طلب/عامل خلفي) بيرمي استثناء: القفل ما يتفتحش من مسار طلب."""
    if threading.current_thread() is not threading.main_thread():
        raise RuntimeError("boot_db() ممنوعة برة الإقلاع: اتصال الإقلاع بيفتح قفل DDL (شوف core/guarded_sqlite.py). "
                           "من معالج طلب استخدم server.db()، ولو محتاج إعادة بناء جدول استخدم rebuild_table.")
    return guarded_sqlite.allow_boot(db())


def _rowflag(u, key):
    """قراءة علم اختياري من صف sqlite3.Row أو من dict (النسخة المرفوعة لطلب واحد من staffperms)."""
    try: return bool(u[key])
    except (IndexError, KeyError, TypeError): return False
_FILE_REFS_CACHE = None  # (بصمة المخطط, [(جدول, عمود), ...]) — شوف _file_ref_columns


def _schema_signature(c):
    """بصمة المخطط: كل جداول/فهارس/triggers/views ونص تعريفها. أي جدول أو عمود جديد بيغيّر نص
    تعريف الجدول، فالبصمة بتتغيّر — والكاش مايخفيش مرجع جديد (ده الفرق بين توفير وقت وبين مسح ملف لسه مستخدم).

    ليه مش PRAGMA schema_version: القفل في core/guarded_sqlite.py بيرفضه على أي اتصال عادي
    (اتصال الطلبات)، والاعتماد عليه كان بيخلي فحص المراجع يفشل في الطلبات الحقيقية (عيب ١٠ ديسمبر ٢٠٢٦).
    قراءة sqlite_master مسموحة على الاتصال المقفول، واستعلام واحد رخيص.
    """
    rows = c.execute("SELECT name, sql FROM sqlite_master WHERE type IN ('table','index','trigger','view')").fetchall()
    return hashlib.md5(repr(sorted((r[0] or "", r[1] or "") for r in rows)).encode("utf-8")).hexdigest()


def _file_ref_columns(c):
    """أعمدة الملفات في المخطط: أي عمود اسمه file_id أو بينتهي بـ_file_id في أي جدول.

    استعلام واحد (sqlite_master مع pragma_table_info كدالة جدولية) بدل استعلام لكل جدول،
    والنتيجة متكاشة على بصمة المخطط. شغال على اتصال الطلبات المقفول وعلى اتصال الإقلاع.
    """
    global _FILE_REFS_CACHE
    sig = _schema_signature(c)
    if _FILE_REFS_CACHE is not None and _FILE_REFS_CACHE[0] == sig:
        return _FILE_REFS_CACHE[1]
    rows = c.execute("""SELECT m.name, p.name FROM sqlite_master m JOIN pragma_table_info(m.name) p
                          WHERE m.type='table' AND m.name NOT LIKE 'sqlite_%'""").fetchall()
    pairs = [(r[0], r[1]) for r in rows if r[1] == "file_id" or str(r[1]).endswith("_file_id")]
    _FILE_REFS_CACHE = (sig, pairs)
    return pairs


def file_refs(c, fid):
    """كل الأعمدة اللي لسه بتشاور على الملف ده — مكتشفة من الـschema نفسها (أي عمود
    اسمه file_id أو بينتهي بـ_file_id في أي جدول)، فأي جدول جديد بيتحسب تلقائيًا.

    استعلام واحد (UNION ALL على كل الأعمدة المكتشفة) بدل استعلام لكل جدول في القاعدة:
    قبل كده كان بيعمل ~٢٤٠ استعلام لكل حذف ملف، وكله في خيط الطلب (قايمة نقاط التعليق ١٠ ديسمبر ٢٠٢٦).
    """
    # fail-closed: لو الفحص ما اكتملش (قاعدة مقفولة/جدول مش مقروء) بنرجع None (مش معروف)،
    # مش قايمة فاضية — لأن القايمة الفاضية معناها «مفيش مراجع» وده بيسمح بمسح ملف ممكن يكون مستخدم.
    try:
        pairs = _file_ref_columns(c)
        if not pairs:
            return []
        lit = lambda v: "'" + str(v).replace("'", "''") + "'"
        # كل فرع في subquery عشان LIMIT مسموح في subquery بس (مش قبل UNION ALL)
        q = " UNION ALL ".join(
            'SELECT %s AS ref FROM (SELECT 1 FROM "%s" WHERE "%s"=? LIMIT 1)'
            % (lit("%s.%s" % (t, col)), str(t).replace('"', '""'), str(col).replace('"', '""'))
            for t, col in pairs
        )
        return [r[0] for r in c.execute(q, (fid,) * len(pairs))]
    except Exception:
        return None


def drop_file(c, fid):
    """حذف ملف إداري (صف + قرص) — بس لو مفيش أي مرجع تاني ليه.
    لو الملف لسه مستخدم في مكان تاني (قسم تاني، لوجو محل/صيدلية، منتج، دكتور، معمل...)
    بننفض عمود القسم بس وبنسيب الملف على القرص — زي drop_photo — عشان مايبقاش فيه
    logo_file_id بيشاور على ملف ممسوح (404 للأبد). عيب المراجع 8 ديسمبر 2026."""
    row = c.execute("SELECT path FROM files WHERE id=?", (fid,)).fetchone()
    if not row: return
    # ما بنلمسش أي عمود هنا: اللي بيحذف القسم/يغيّر صورته بيفكّ مرجعه هو الأول، وأي
    # مرجع فاضل (قسم تاني، لوجو، منتج...) معناه الملف لسه مستخدم — بنسيبه ونخرج.
    refs = file_refs(c, fid)
    if refs is None:  # الفحص ما اكتملش = fail-closed: ما نمسحش الملف ولا الصف
        return
    if refs:
        return
    try: os.remove(os.path.join(UP, row["path"]))
    except OSError: pass
    c.execute("DELETE FROM files WHERE id=?", (fid,)); c.commit()
def audit(c, actor, action, target=None, detail=None):
    c.execute("INSERT INTO audit_log(actor_id,action,target,detail,at) VALUES(?,?,?,?,?)", (actor, action, target, json.dumps(detail, ensure_ascii=False), int(time.time())))
_FILE_TAB_REFS = (  # (استعلام: الملف مستخدم في الجدول ده؟, تبويب لوحة الإدارة اللي يحكم قراءته) — منح staffperms هو الحاكم
    # الترتيب = الأولوية، والأول اللي يطابق هو **مالك** الملف الوحيد. مفيش fallback على تبويب تاني:
    # ملف روشتة اتحط كمان في محادثة يفضل ملك تبويب الروشتات، فموظف مقفول عليه الروشتات ما يقراهوش من باب المحادثات
    # (تسريب صلاحيات اتقفل 10 ديسمبر 2026). الأكثر حساسية الأول، و«مرفق محادثة» آخر واحد لأنه إشارة للملف مش مالكه.
    ("SELECT 1 FROM prescriptions WHERE file_id=?", "rx"),
    ("SELECT 1 FROM rx_images WHERE file_id=?", "rx"),
    ("SELECT 1 FROM courier_documents WHERE file_id=?", "couriers"),
    ("SELECT 1 FROM couriers WHERE avatar_file_id=?", "couriers"),
    ("SELECT 1 FROM listing_images WHERE file_id=?", "listings"),
    ("SELECT 1 FROM product_images WHERE file_id=?", "products"),
    ("SELECT 1 FROM shop_item_images WHERE file_id=?", "shops"),
    ("SELECT 1 FROM shops WHERE logo_file_id=? OR cover_file_id=?", "shops"),
    ("SELECT 1 FROM providers WHERE logo_file_id=? OR cover_file_id=?", "providers"),
    ("SELECT 1 FROM doctors WHERE photo_file_id=?", "doctors"),
    ("SELECT 1 FROM labs WHERE photo_file_id=?", "labs"),
    ("SELECT 1 FROM home_campaigns WHERE image_file_id=?", "homecampaigns"),
    ("SELECT 1 FROM push_broadcasts WHERE image_file_id=?", "broadcast"),
    ("SELECT 1 FROM exchange_images WHERE file_id=?", "exchange"),
    ("SELECT 1 FROM market_files WHERE file_id=?", "exchange"),
    ("SELECT 1 FROM chat_messages WHERE file_id=?", "chats"),
)
def staff_file_visible(c, uid, fid):
    """الموظف يشوف ملف بس لو التبويب اللي **بيملك** الملف مفتوح له قراءة في staffperms.
    المالك = أول جدول في _FILE_TAB_REFS بيشاور على الملف (الترتيب أولوية، الأكثر حساسية الأول)، ومفيش أي fallback
    على تبويب تاني: الملف اللي بيخص الروشتات ما بيتقراش بمنح المحادثات ولا غيره (إصلاح تسريب صلاحيات 10 ديسمبر 2026).
    ملف مش تابع لأي تبويب معروف (رفع لسه ما اتربطش بحاجة) = مفيش صلاحية بتغطيه، فالموظف ميشوفهوش — صاحبه والأدمن بس."""
    p = staffperms.effective(c, uid)
    for sql, k in _FILE_TAB_REFS:
        if c.execute(sql, (fid,) * sql.count("?")).fetchone():
            return bool(p[k]["read"])
    return False
def charge_commission(c, oid):
    """Idempotent: UNIQUE(kind,ref_type,ref_id) + INSERT OR IGNORE guarantee a single commission per order."""
    r = c.execute("SELECT courier_id,commission FROM delivery_orders WHERE id=?", (oid,)).fetchone()
    if r and r["courier_id"] and r["commission"] > 0:
        c.execute("INSERT OR IGNORE INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (r["courier_id"], "commission", -r["commission"], "order", oid, int(time.time())))
def sweep(c):
    """Lazy auto-confirm + تحرير الطلبات المعلّقة على مندوب غير معتمد.
    (1) طلب في awaiting_confirmation أطول من auto_confirm_hours (24 ساعة افتراضيًا) يكتمل وتُخصم عمولته مرة واحدة.
    (2) طلب مسلّم لمندوب اتوقف/اتعلق حسابه قبل الاستلام، وثابت بلا حركة أطول من stuck_release_secs
        (10 دقايق افتراضيًا — قرار المالك 6 ديسمبر): يتحرر ويرجع للبحث عن مندوب تاني،
        بلا أي خصم عمولة (العمولة تُخصم عند التسليم فقط) وبلا حجز رصيد على المندوب الموقوف."""
    try:
        _cm = {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}
        hrs = float(_cm.get("auto_confirm_hours", 24)); now = int(time.time()); cut = now - int(hrs * 3600)
        done = []
        for r in c.execute("SELECT id FROM delivery_orders WHERE status='awaiting_confirmation' AND updated_at<=?", (cut,)).fetchall():
            if c.execute("UPDATE delivery_orders SET status='completed',updated_at=? WHERE id=? AND status='awaiting_confirmation' AND updated_at<=?", (now, r["id"], cut)).rowcount:
                c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,NULL,'awaiting_confirmation','completed',?)", (r["id"], now))
                charge_commission(c, r["id"]); audit(c, None, "order.auto_confirm", str(r["id"]), {"hours": hrs})
                pid_ = provider_delivery.on_completed(c, r["id"], now)  # إشعار الصيدلية صاحبة الطلب + إغلاق الروشتة المرتبطة
                if pid_: done.append((pid_, r["id"]))
        # تحرير الطلب من مندوب غير معتمد (موقوف/مرفوض/ملغي الاعتماد) بعد المهلة.
        # قبل الاستلام فقط: بعد picked_up البضاعة مع المندوب، فالتحرير التلقائي يضيّعها — القرار هناك للإدارة (reassign).
        try: rel_secs = max(60, int(float(_cm.get("stuck_release_secs", 600) or 600)))
        except (TypeError, ValueError): rel_secs = 600
        rel_cut = now - rel_secs; released = []
        for r in c.execute("SELECT o.id,o.status,o.courier_id FROM delivery_orders o JOIN couriers cr ON cr.user_id=o.courier_id "
                           "WHERE o.status IN ('assigned','heading_pickup') AND cr.status!='approved' AND o.updated_at<=?", (rel_cut,)).fetchall():
            if c.execute("UPDATE delivery_orders SET status='searching',courier_id=NULL,fare_status='none',updated_at=?,search_started_at=? "
                         "WHERE id=? AND status=? AND courier_id=? AND courier_id IN (SELECT user_id FROM couriers WHERE status!='approved')",
                         (now, now, r["id"], r["status"], r["courier_id"])).rowcount:
                c.execute("DELETE FROM order_offers WHERE order_id=?", (r["id"],))  # زي مسار التخلّي: الطلب يتعرض على الكل من جديد
                c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,NULL,?,'searching',?)", (r["id"], r["status"], now))
                audit(c, None, "order.stuck_courier_released", str(r["id"]), {"courier_id": r["courier_id"], "from": r["status"], "seconds": rel_secs})
                released.append(r["id"])
        community.cleanup_orphan_uploads(c)  # «الدايرة»: حذف رفوع لم تُقدَّم بعد 48 ساعة (المرفوعات المقدَّمة لا يحذفها إلا المالك)
        c.commit()
        for pid_, oid_ in done: provider_delivery.after_completed(pid_, oid_)
        for oid_ in released: push_new_order(oid_)  # بعد الـcommit: إيقاظ مناديب المنطقة على الطلب المتحرر
    except (sqlite3.Error, ValueError): c.rollback()
# ---- مستويات المنطقة المعتمدة (قرار المالك 6 ديسمبر 2026: لا مستوى «قرية» تحت المركز — المركز يغطي نفسه) ----
REGION_LEVELS = ('country', 'governorate', 'markaz')  # قرار المالك 6 ديسمبر: المركز آخر مستوى — zone/village مبقوش مستويات تُنشأ (صفوف قديمة بس)
# ---- الموقع الموحد (المرحلة 22) ----
# السيرفر لا يخزّن موقع المستخدم أبدًا إلا إذا أرفقه صراحةً بطلب توصيل (يراه المندوب بعد قبول الطلب فقط).
RESOLVE_RADIUS_KM = (("zone", 10.0), ("markaz", 40.0))  # المناطق الفرعية تُطابق جغرافيًا، لكن فروع مركز الرياض تُحوّل إلى المركز الموحد
def _qa_phone_set(c=None):
    """أرقام حسابات التست المسموح لها تختار منطقة تجربة — إعداد قاعدة البيانات qa_phones الأول، وبعدها متغير البيئة LAQINO_QA_PHONES.

    قرار المالك 12 ديسمبر 2026: الـQA على منطقة التجربة كان مستحيل (REGION_TEST بيرفض أي حساب)،
    ومفيش وصول لـ.env على السيرفر — فالإعداد في القاعدة بيبقى المصدر الأول (يتغير من غير نشر)،
    والمتغير بديل لو الإعداد مش موجود، والاتنين مش موجودين = السلوك القديم.
    إعداد موجود وفاضي = مفيش استثناء خالص (المتغير بيتجاهل)، مش معناها الكل.
    مفيش أي رقم مكتوب في الكود: القايمة مفصولة بفاصلة، ومقارنة بالأرقام فقط وآخر ١٠ أرقام
    (عشان 0100... و2010... يتحسبوا نفس الرقم).
    """
    def parse(raw):
        got = set()
        for p in (raw or "").split(","):
            d = re.sub(r"\D", "", p or "")
            if d:
                got.add(d[-10:])
        return got

    out = set()
    if c is not None:
        try:
            row = c.execute("SELECT value FROM settings WHERE key='qa_phones'").fetchone()
            if row is not None:  # الإعداد موجود → هو المرجع، حتى لو فاضي (فاضي = مفيش استثناء خالص)
                return parse(row[0])
        except Exception:
            pass
    return parse(os.environ.get("LAQINO_QA_PHONES", ""))


def _qa_phone_allowed(c, u):
    allowed = _qa_phone_set(c)
    if not allowed:
        return False
    try:
        row = c.execute("SELECT phone FROM users WHERE id=?", (u["id"],)).fetchone()
    except Exception:
        return False
    d = re.sub(r"\D", "", (row["phone"] if row else "") or "")
    return bool(d) and d[-10:] in allowed


def resolve_info(c, lat, lng):
    """نتيجة التحديد كاملة: {region, distance_km, state, governorate}.

    القواعد نفسها في core/region_rules.py (مناطق التجربة خارج المسار، والمركز لازم يكون
    في محافظة النقطة). """
    return region_rules.resolve(c, lat, lng, RESOLVE_RADIUS_KM)

def resolve_region(c, lat, lng):
    """يرجع (المنطقة، المسافة، الحالة). لا يختار تلقائيًا عند تعادل مرشحين قريبين؛ حينها يطلب اختيارًا يدويًا."""
    r = resolve_info(c, lat, lng)
    return r["region"], r["distance_km"], r["state"]

def region_path(c, rid):
    """مسار المنطقة من الجذر (بلا الدولة) — أسماء عربية (الشكل القديم)."""
    return [x["name_ar"] for x in region_path_objects(c, rid)]


def region_path_objects(c, rid):
    """نفس المسار ككائنات {id,name_ar,name_en,name} — إضافة فقط؛ name = الإنجليزي إن وُجد وإلا العربي."""
    out, seen = [], set()
    while rid and rid not in seen:
        seen.add(rid); r = c.execute("SELECT id,parent_id,name_ar,COALESCE(NULLIF(name_en,''),name_ar) name_en,level FROM regions WHERE id=?", (rid,)).fetchone()
        if not r: break
        if r["level"] != "country": out.append({"id": r["id"], "name_ar": r["name_ar"], "name_en": r["name_en"], "name": r["name_en"]})
        rid = r["parent_id"]
    out.reverse()
    return out
    return list(reversed(out))
# مراكز محافظة كفر الشيخ (10 مراكز بحسب التقسيم الإداري). الإحداثيات = مدينة عاصمة المركز (تقريبية، للتحديد التلقائي بالـGPS وتُعدَّل من لوحة الإدارة).
# مركز الرياض يُزرع في init بإحداثياته الخاصة. المراكز التسعة الباقية: (slug، الاسم، lat، lng).
KFS_MARKAZ = (("kafr-el-sheikh", "مركز كفر الشيخ", 31.11167, 30.94583), ("desouk", "مركز دسوق", 31.14222, 30.64500), ("fuwa", "مركز فوه", 31.20365, 30.54908),
              ("metoubes", "مركز مطوبس", 31.29167, 30.52222), ("burullus", "مركز البرلس (بلطيم)", 31.59917, 31.09167), ("hamool", "مركز الحامول", 31.31000, 31.14222),
              ("bella", "مركز بيلا", 31.17466, 31.22043), ("qallin", "مركز قلين", 31.04639, 30.85458), ("sidi-salem", "مركز سيدي سالم", 31.27133, 30.78617))
def seed_kfs_markaz(c):
    """يزرع مراكز كفر الشيخ تحت المحافظة (مفعّلة): لا يكرّر مركزًا موجودًا (بالـslug أو الاسم) ولا يكتب فوق إحداثيات عدّلتها الإدارة."""
    gov = c.execute("SELECT id FROM regions WHERE slug='eg-kfs'").fetchone()
    if not gov: return
    for i, (slug, name, la, ln) in enumerate(KFS_MARKAZ):
        r = c.execute("SELECT id FROM regions WHERE slug=? OR (parent_id=? AND name_ar=?)", ("eg-kfs-" + slug, gov[0], name)).fetchone()
        if r: c.execute("UPDATE regions SET lat=?,lng=? WHERE id=? AND lat IS NULL AND lng IS NULL", (la, ln, r[0]))
        else: c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active,sort,lat,lng) VALUES(?,'markaz',?,?,1,?,?,?)", (gov[0], "eg-kfs-" + slug, name, i + 2, la, ln))
FTS_OK = False
def ensure_fts(c):
    """Trigram full-text index over listings(title, description). Same substring semantics as LIKE '%q%' for queries of 3+ chars, but indexed
    (no full scan). Optional: if this SQLite lacks FTS5/trigram, FTS_OK stays False and search keeps using LIKE. Idempotent; triggers keep it in sync."""
    global FTS_OK
    FTS_OK = False
    try:
        c.execute("CREATE VIRTUAL TABLE IF NOT EXISTS listings_fts USING fts5(title, description, content='listings', content_rowid='id', tokenize='trigram')")
        c.execute("SELECT COUNT(*) FROM listings_fts").fetchone()  # probe: some SQLite versions treat CREATE IF NOT EXISTS as a no-op and only fail when the broken vtable is really constructed (per-connection, e.g. in request threads)
        c.execute("CREATE TRIGGER IF NOT EXISTS listings_fts_ai AFTER INSERT ON listings BEGIN INSERT INTO listings_fts(rowid,title,description) VALUES(new.id,new.title,new.description); END")
        c.execute("CREATE TRIGGER IF NOT EXISTS listings_fts_ad AFTER DELETE ON listings BEGIN INSERT INTO listings_fts(listings_fts,rowid,title,description) VALUES('delete',old.id,old.title,old.description); END")
        c.execute("CREATE TRIGGER IF NOT EXISTS listings_fts_au AFTER UPDATE OF title,description ON listings BEGIN INSERT INTO listings_fts(listings_fts,rowid,title,description) VALUES('delete',old.id,old.title,old.description); INSERT INTO listings_fts(rowid,title,description) VALUES(new.id,new.title,new.description); END")
        n_l = c.execute("SELECT COUNT(*) FROM listings").fetchone()[0]; n_f = c.execute("SELECT COUNT(*) FROM listings_fts_docsize").fetchone()[0]
        if n_l != n_f: c.execute("INSERT INTO listings_fts(listings_fts) VALUES('rebuild')")  # first run on an existing DB, or drift after a table rebuild
        c.commit(); FTS_OK = True
    except sqlite3.Error as e:  # OperationalError و/أو DatabaseError (بعض إصدارات SQLite ترفع «vtable constructor failed» كـDatabaseError)
        c.rollback(); print("FTS5 trigram unavailable, search uses LIKE:", e)
        # Broken FTS leftovers (triggers/shadow tables from an older DB) fail every INSERT INTO listings
        # with "vtable constructor failed". Drop them so writes work and search falls back to LIKE.
        for stmt in ("DROP TRIGGER IF EXISTS listings_fts_ai", "DROP TRIGGER IF EXISTS listings_fts_ad",
                     "DROP TRIGGER IF EXISTS listings_fts_au", "DROP TABLE IF EXISTS listings_fts"):
            try: c.execute(stmt); c.commit()
            except sqlite3.Error: c.rollback()
def auto_backup(keep=5):
    """نسخة احتياطية متسقة (sqlite backup API) قبل أي ترحيل تلقائي للمخطط. لا تعمل إن لم توجد قاعدة، أو إن LAQINO_AUTO_BACKUP=0.
    تُحفظ في مجلد backups بجوار القاعدة، ويُبقى آخر keep نسخ فقط. فشل النسخ لا يوقف الخادم (يُطبع تحذير)."""
    if os.environ.get("LAQINO_AUTO_BACKUP", "1") == "0" or not os.path.isfile(DB) or os.path.getsize(DB) == 0: return None
    try:
        d = os.path.join(os.path.dirname(os.path.abspath(DB)), "backups"); os.makedirs(d, exist_ok=True)
        dst = os.path.join(d, "pre-start-%s.db" % time.strftime("%Y%m%d-%H%M%S"))
        src = sqlite3.connect(DB, timeout=10); out = sqlite3.connect(dst)
        try: src.backup(out)
        finally: out.close(); src.close()
        old = sorted(f for f in os.listdir(d) if f.startswith("pre-start-") and f.endswith(".db"))
        for f in old[:-keep]: os.remove(os.path.join(d, f))
        return dst
    except Exception as e: print("AUTO BACKUP WARNING:", e, file=sys.stderr); return None
def _admin_closed_distribution(c, pid):
    """True لو آخر إعداد أدمن للصيدلية دي (audit_log.provider.settings) بيقول distribution_enabled=0.
    يعني الأدمن قافل الاستقبال بنفسه، فالاعتماد التلقائي والـbackfill ما بيفتحوهوش."""
    try:
        row = c.execute("SELECT detail FROM audit_log WHERE action='provider.settings' AND target=? ORDER BY id DESC LIMIT 1", (str(pid),)).fetchone()
        if not row or not row[0]: return False
        return int(json.loads(row[0]).get('distribution_enabled') or 0) == 0
    except Exception:
        return False


def init(admin_phone=None, admin_pw=None):
    bk = auto_backup()
    if bk: print("auto-backup:", bk)
    if os.environ.get("LAQINO_WA_VERIFY", "1") != "1": print("WARNING: LAQINO_WA_VERIFY=0 — التسجيل بدون تحقق من الهاتف (للتطوير والاختبارات فقط؛ في الإنتاج اتركه الافتراضي 1)", file=sys.stderr)
    c = boot_db()  # مسار الإقلاع الموثّق: إنشاء المخطط وتزويد الأعمدة (شوف core/guarded_sqlite.py)
    c.executescript(SCHEMA)
    c.execute("""CREATE TABLE IF NOT EXISTS home_campaigns(
        id INTEGER PRIMARY KEY,title TEXT NOT NULL,description TEXT NOT NULL DEFAULT '',
        image_file_id INTEGER REFERENCES files(id),destination_type TEXT NOT NULL,destination_value TEXT NOT NULL DEFAULT '',
        start_date TEXT,end_date TEXT,sort_order INTEGER NOT NULL DEFAULT 1,
        is_active INTEGER NOT NULL DEFAULT 0 CHECK(is_active IN(0,1)),created_at INTEGER NOT NULL,updated_at INTEGER NOT NULL)""")
    c.execute("CREATE INDEX IF NOT EXISTS ix_home_campaigns_active ON home_campaigns(is_active,sort_order,start_date,end_date)")
    for ddl in ('ALTER TABLE delivery_orders ADD COLUMN commission REAL NOT NULL DEFAULT 0', 'ALTER TABLE couriers ADD COLUMN last_seen INTEGER NOT NULL DEFAULT 0', 'ALTER TABLE couriers ADD COLUMN review_reason TEXT', 'ALTER TABLE couriers ADD COLUMN avatar_file_id INTEGER REFERENCES files(id)',
                "ALTER TABLE couriers ADD COLUMN vehicle_type TEXT NOT NULL DEFAULT 'motorcycle'", "ALTER TABLE delivery_orders ADD COLUMN vehicle_type TEXT NOT NULL DEFAULT 'motorcycle'",
                'ALTER TABLE delivery_orders ADD COLUMN search_started_at INTEGER NOT NULL DEFAULT 0', 'ALTER TABLE delivery_orders ADD COLUMN delivery_code TEXT', 'ALTER TABLE delivery_orders ADD COLUMN request_key TEXT',
                'ALTER TABLE doctors ADD COLUMN photo_file_id INTEGER REFERENCES files(id)', 'ALTER TABLE labs ADD COLUMN photo_file_id INTEGER REFERENCES files(id)',
                "ALTER TABLE categories ADD COLUMN description TEXT NOT NULL DEFAULT ''",
                "ALTER TABLE categories ADD COLUMN icon TEXT NOT NULL DEFAULT ''",
                "ALTER TABLE categories ADD COLUMN display_mode TEXT NOT NULL DEFAULT 'auto'",
                # صورة القسم (قرار المالك 8 ديسمبر 2026): عمود إضافي فقط nullable، والأيقونة النصية تفضل احتياطيًا.
                "ALTER TABLE categories ADD COLUMN image_file_id INTEGER REFERENCES files(id)",
                # الموقع الموحد (المرحلة 22): إحداثيات اختيارية للمناطق (تحدّدها الإدارة) وموقع تسليم اختياري على طلب التوصيل
                'ALTER TABLE regions ADD COLUMN lat REAL', 'ALTER TABLE regions ADD COLUMN lng REAL',
                'ALTER TABLE delivery_orders ADD COLUMN dropoff_lat REAL', 'ALTER TABLE delivery_orders ADD COLUMN dropoff_lng REAL',
                # الأجرة التفاوضية (المرحلة 25): حدود أدنى/أقصى لكل منطقة + حالة الأجرة على الطلب. الطلبات القديمة تُعتبر «approved» فلا يتغير سلوكها
                'ALTER TABLE region_fees ADD COLUMN min_fee REAL', 'ALTER TABLE delivery_orders ADD COLUMN comm_type TEXT', 'ALTER TABLE delivery_orders ADD COLUMN comm_value REAL', 'ALTER TABLE region_fees ADD COLUMN max_fee REAL',
                "ALTER TABLE delivery_orders ADD COLUMN fare_status TEXT NOT NULL DEFAULT 'approved'",
                'ALTER TABLE delivery_orders ADD COLUMN offer_fee REAL',  # المرحلة 27: أجرة يقترحها العميل (اختيارية)
                'ALTER TABLE phone_verifications ADD COLUMN salt TEXT',  # P0: أكواد تحقق واتساب تُخزَّن كهاش PBKDF2 بملح؛ الصفوف القديمة (salt NULL) تُقارن كنص حتى انتهائها (10 دقائق)
                # إعلانات الرئيسية: عمود منطقة اختياري (NULL = يظهر في كل المناطق). إضافة فقط، بلا لمس أي صف موجود
                'ALTER TABLE home_campaigns ADD COLUMN region_id INTEGER REFERENCES regions(id)',
                # نص زرار الإعلان (اختياري، يكتبه الأدمن): فاضي = التطبيق والويب بيحسبوا النص من الوجهة.
                "ALTER TABLE home_campaigns ADD COLUMN cta_label TEXT NOT NULL DEFAULT ''",
                'ALTER TABLE product_orders ADD COLUMN completed_at INTEGER',
                # م88 (تعيين/تحويل الطلب من الأدمن): رقم نسخة الطلب يمنع تعارض أدمنين. إضافة عمود فقط، كل الصفوف تبدأ من 0
                'ALTER TABLE delivery_orders ADD COLUMN version INTEGER NOT NULL DEFAULT 0'):  # المهمة 7: إضافة فقط (بدون إعادة بناء الجدول) — وقت تسليم طلب المنتجات
        try: c.execute(ddl)
        except sqlite3.OperationalError: pass
    # م88: «اتسحب من الأدمن» حالة سادسة في سجل العروض. SQLite مابيعدّلش CHECK، فالجدول بيتبني من جديد مرة واحدة
    # لو الـCHECK القديم لسه مكانه. آمن للتكرار. إعادة البناء بتمر على core.rebuild.rebuild_table (legacy_alter_table
    # + معاملة واحدة + rollback + تنظيف بقايا order_offers_legacy) — نفس دالة ترحيل rx_offers؛ ومفيش except بيبلع
    # الخطأ: لو الترحيل فشل، الإقلاع يقع بصوت عالي بدل ما العروض تتحبس في جدول مؤقت في صمت.
    _oo = c.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='order_offers'").fetchone()
    if _oo and "admin_pulled" not in (_oo[0] or ""):
        rebuild_table(c, "order_offers", """CREATE TABLE order_offers(order_id INTEGER NOT NULL REFERENCES delivery_orders(id), courier_id INTEGER NOT NULL REFERENCES users(id),
 status TEXT NOT NULL DEFAULT 'offered' CHECK(status IN('offered','rejected','expired','accepted','lost','admin_pulled')), offered_at INTEGER NOT NULL, responded_at INTEGER, rounds INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(order_id,courier_id))""",
                      ORDER_OFFER_COLUMNS, fk_safe=True)
    # الأسماء الإنجليزية الاختيارية (إضافة فقط، بلا إعادة كتابة أي صف): null = مفيش إنجليزي والواجهة بتقع على العربي.
    # بتبان بالـ PRAGMA قبل الإضافة فإعادة التشغيل آمنة، وبتترمي لو فشلت بدل ما تعدّي في صمت.
    for _tbl, _col in (("categories", "name_en"), ("providers", "name_en"), ("listings", "title_en")):
        if _col not in {r[1] for r in c.execute("PRAGMA table_info(%s)" % _tbl)}:
            c.execute("ALTER TABLE %s ADD COLUMN %s TEXT" % (_tbl, _col))
    # إيقاف/تفعيل حساب (قرار المالك 6 ديسمبر 2026): إضافة عمود فقط — كل الصفوف الموجودة تبقى 'active' ولا يتغير أي صف
    if "status" not in {r[1] for r in c.execute("PRAGMA table_info(users)")}:
        c.execute("ALTER TABLE users ADD COLUMN status TEXT NOT NULL DEFAULT 'active'")
    # P0: الصفوف النصية القديمة (salt NULL) كانت تقارن كنص حتى انتهائها؛ نُنهيها فورًا عند الإقلاع
    # بدل بقائها قابلة للتسريب حتى 10 دقائق. المستخدم صاحب الكود القديم يطلب كودًا جديدًا ببساطة.
    c.execute("UPDATE phone_verifications SET expires=0 WHERE salt IS NULL")
    for _vk, _vn, _vs in (("motorcycle", "موتوسيكل", 1), ("tuk-tuk", "توك توك", 2), ("sedan", "سيارة ملاكي", 3), ("half-truck", "سيارة نص نقل", 4)):
        c.execute("INSERT OR IGNORE INTO vehicle_types(key,name_ar,sort) VALUES(?,?,?)", (_vk, _vn, _vs))
    c.execute("UPDATE vehicle_types SET name_ar='سيارة ملاكي' WHERE key='sedan' AND name_ar='سيدان'")  # ترقية الاسم المزروع القديم فقط؛ تعديلات الأدمن اليدوية لا تُمس
    c.execute("UPDATE vehicle_types SET name_ar='سيارة نص نقل' WHERE key='half-truck' AND name_ar='نص نقل'")
    c.commit()
    # Phase 1 / ج1: safe additive schema migrations. Existing rows remain rx and excluded from pharmacy distribution until explicitly enabled.
    for ddl in (
        "ALTER TABLE prescriptions ADD COLUMN kind TEXT NOT NULL DEFAULT 'rx' CHECK(kind IN('rx','item'))",
        'ALTER TABLE providers ADD COLUMN lat REAL',
        'ALTER TABLE providers ADD COLUMN lng REAL',
        'ALTER TABLE providers ADD COLUMN distribution_enabled INTEGER NOT NULL DEFAULT 0 CHECK(distribution_enabled IN(0,1))'
        ,'ALTER TABLE providers ADD COLUMN is_open INTEGER NOT NULL DEFAULT 1 CHECK(is_open IN(0,1))'
        # صورة الصيدلية (نفس نمط هوية المحل في shops.py): لوجو وغلاف اختياريان، إضافة فقط وبلا تغيير على أي عمود قائم
        ,'ALTER TABLE providers ADD COLUMN logo_file_id INTEGER'
        ,'ALTER TABLE providers ADD COLUMN cover_file_id INTEGER'
        ,'ALTER TABLE providers ADD COLUMN address_en TEXT'  # العنوان الإنجليزي الاختياري (إضافة فقط؛ غيابه = fallback للعربي)
        ,'ALTER TABLE doctors ADD COLUMN clinic_name_en TEXT'
        ,'ALTER TABLE doctors ADD COLUMN address_en TEXT'
        ,'ALTER TABLE labs ADD COLUMN address_en TEXT'
        ,'ALTER TABLE labs ADD COLUMN hours_en TEXT'
        # وقت إرسال الروشتة لكل صيدلية (إضافة فقط، nullable): كان ناقصًا فتقرير المتابعة كان يستنتج وقت الإرسال من created_at بتاع الروشتة
        ,'ALTER TABLE prescription_access ADD COLUMN sent_at INTEGER'
        # أرشفة الروشتة من الأدمن (قرار المالك 7 ديسمبر 2026): عمودان اختياريان فقط — بلا إعادة بناء ولا حذف،
        # والصفوف القديمة تفضل NULL = مش مؤرشفة.
        ,'ALTER TABLE prescriptions ADD COLUMN archived_at INTEGER'
        ,'ALTER TABLE prescriptions ADD COLUMN archived_by INTEGER'
    ):
        try: c.execute(ddl)
        except sqlite3.OperationalError as e:
            if 'duplicate column name' not in str(e).lower(): raise
    # قرار المالك (7 ديسمبر 2026): الصيدلية المعتمدة كانت بتفضل مقفولة عن استقبال الروشتات لحد تدخل يدوي.
    # backfill إضافي (مش هدمي): المعتمد والمقفول يتفتح — باستثناء أي صيدلية الأدمن قافلها بنفسه (آخر provider.settings بيقول 0).
    _bf_ids = [r[0] for r in c.execute("SELECT user_id FROM providers WHERE status='approved' AND distribution_enabled=0").fetchall()]
    _bf_open = [pid for pid in _bf_ids if not _admin_closed_distribution(c, pid)]
    for _pid in _bf_open:
        c.execute("UPDATE providers SET distribution_enabled=1 WHERE user_id=?", (_pid,))
    if _bf_open:
        print("[RX-DISTRIBUTION] backfill: فتح استقبال الروشتات لـ %d صيدلية معتمدة (منهم %d كان الأدمن قافلهم فاتسابوا)" % (len(_bf_open), len(_bf_ids) - len(_bf_open)), flush=True)
    # وقت الإرسال لكل صيدلية: الصفوف القديمة تاخد created_at بتاع الروشتة كقيمة مبدئية (مرة واحدة؛ الشرط بيخلي إعادة التشغيل بلا أثر)،
    # وأي إرسال جديد بعد كده يتسجّل وقته تلقائيًا من trigger — فمفيش نقطة إدراج محتاجة تتعدّل.
    c.execute("UPDATE prescription_access SET sent_at=(SELECT p.created_at FROM prescriptions p WHERE p.id=prescription_access.prescription_id) WHERE sent_at IS NULL")
    c.execute("CREATE TRIGGER IF NOT EXISTS rx_access_sent_at AFTER INSERT ON prescription_access WHEN NEW.sent_at IS NULL "
              "BEGIN UPDATE prescription_access SET sent_at=CAST(strftime('%s','now') AS INTEGER) "
              "WHERE prescription_id=NEW.prescription_id AND provider_id=NEW.provider_id; END")
    # إعادة إرسال لنفس الصيدلية = «آخر إرسال» مش «أول إرسال»: أي تحديث للصف من غير ما يغيّر sent_at بنفسه بيختم الوقت الحالي
    # (شرط NEW.sent_at IS OLD.sent_at بيمنع أي حلقة، والكتابة الصريحة للوقت مش بتتلمس)
    c.execute("CREATE TRIGGER IF NOT EXISTS rx_access_sent_at_upd AFTER UPDATE ON prescription_access WHEN NEW.sent_at IS OLD.sent_at "
              "BEGIN UPDATE prescription_access SET sent_at=CAST(strftime('%s','now') AS INTEGER) "
              "WHERE prescription_id=NEW.prescription_id AND provider_id=NEW.provider_id; END")
    # Administrative settings are additive; INSERT OR IGNORE فقط — أي قاعدة فيها القيم بالفعل ما بتتغيّرش.
    # قرار المالك (7 ديسمبر 2026): منطقة/نظام جديد يبدأ تلقائي — rx_claim_mode=1 + rx_routing_mode=automatic
    # + rx_distribution_mode=auto من أول يوم، مش لازم حد يحوّله يدوي.
    for key, value in (("rx_claim_mode", "1"), ("rx_routing_mode", "automatic"),
                       ("rx_distribution_mode", "auto"),
                       ("rx_direct_provider_id", ""), ("rx_claim_timeout_minutes", "10"),
                       ("rx_total_timeout_minutes", "60")):
        c.execute('INSERT OR IGNORE INTO settings(key,value) VALUES(?,?)', (key, value))
    # إخفاء الروشتة عند صيدلية بعينها (مش أرشفة): صف واحد لكل (صيدلية، روشتة). بيأثر على قايمة الصيدلية دي بس،
    # والأدمن والعميل ما بيتأثروش. إضافة فقط، بلا أي تغيير على جداول قائمة.
    c.execute('CREATE TABLE IF NOT EXISTS rx_hidden(provider_id INTEGER NOT NULL, prescription_id INTEGER NOT NULL, created_at INTEGER NOT NULL, PRIMARY KEY(provider_id, prescription_id))')
    c.execute('CREATE INDEX IF NOT EXISTS ix_rx_hidden_prescription ON rx_hidden(prescription_id)')
    c.execute('CREATE INDEX IF NOT EXISTS ix_providers_region_distribution ON providers(region_id,status,distribution_enabled)')
    c.execute('CREATE UNIQUE INDEX IF NOT EXISTS ux_order_reqkey ON delivery_orders(customer_id,request_key) WHERE request_key IS NOT NULL')
    # قرار الـ user (a15): الاستفسار يُقفل عند اختيار العميل صيدلية وينتهي بحد زمني —
    # حالات medicine_inquiries تصبح open/closed/cancelled/expired. إعادة بناء idempotent
    # للـ CHECK على القواعد الموجودة (نفس نمط market.migrate)، لا تغيير على الصفوف.
    # إعادة البناء مش بتتم غير لو الجدول فعلًا محتاجها (مش كل الحالات الأربعة مقبولة في الـCHECK)،
    # والأعمدة بتتكتب بالاسم مش SELECT * — ترتيب أو عدد أعمدة مختلف في أي قاعدة قديمة ما يكسربش الإقلاع.
    MI_COLS = ("id", "customer_id", "region_id", "medicine_name", "note", "status", "created_at")
    mi_sql = (c.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='medicine_inquiries'").fetchone() or [None])[0]
    mi_have = [r[1] for r in c.execute("PRAGMA table_info(medicine_inquiries)").fetchall()]
    mi_missing = [k for k in MI_COLS if k not in mi_have]
    mi_extra = [k for k in mi_have if k not in MI_COLS]
    mi_check_ok = bool(mi_sql) and all(("'" + s + "'") in mi_sql for s in ("open", "closed", "cancelled", "expired"))
    mi_core_missing = [k for k in mi_missing if k not in ("status", "note")]
    if mi_sql and not mi_check_ok:
        if mi_extra or mi_core_missing:
            # مش بنعيد بناء جدول فيه أعمدة مش معروفة (هنضيّع بيانات) أو ناقص أعمدة أساسية: نسيب الجدول زي ما هو.
            print("medicine_inquiries: rebuild skipped — extra columns %s, missing core columns %s; table left untouched" % (mi_extra, mi_core_missing), file=sys.stderr)
        else:
            # إعادة البناء بتمر على core.rebuild.rebuild_table (legacy_alter_table + معاملة واحدة + rollback
            # + إعادة triggers الجدول + مقارنة foreign_key_check للجدول) — مفيش RENAME يدوي هنا.
            mi_status_src = ("CASE status WHEN 'answered' THEN 'closed' WHEN 'closed' THEN 'closed' WHEN 'cancelled' THEN 'cancelled' WHEN 'expired' THEN 'expired' ELSE 'open' END"
                              if "status" in mi_have else "'open'")  # حالة قديمة زي answered تتحوّل closed؛ أي قيمة مش معروفة تفضل open — الصف ما يضيعش والبيان ما يفشلش
            mi_src = {k: (k if (k in mi_have and k != "status") else (mi_status_src if k == "status" else "NULL")) for k in MI_COLS}
            rebuild_table(c, "medicine_inquiries", """CREATE TABLE medicine_inquiries(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES users(id), region_id INTEGER NOT NULL REFERENCES regions(id), medicine_name TEXT NOT NULL, note TEXT,
 status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','closed','cancelled','expired')), created_at INTEGER NOT NULL)""", MI_COLS, source=mi_src)
    c.execute("INSERT OR IGNORE INTO settings(key,value) VALUES('inquiry_ttl_hours','24')")  # الحد الزمني الافتراضي لاستفسار التوفر: 24 ساعة
    market.migrate(c, DB)
    community.migrate(c)  # «الدايرة»: جداول community_ إضافية وأعلام مقفولة افتراضيًا  # Phase 2: market schema (listing statuses/columns, images, favorites, reports); idempotent
    # إصلاح إضافي آمن: أضف/صحّح حقل السعر في كل تصنيفات الملابس داخل السوق،
    # بما فيها التصنيفات التي أنشأتها الإدارة يدويًا بعد تشغيل النظام.
    # التغيير لا يلمس التصنيفات الأخرى أو الإعلانات أو الحقول غير المرتبطة بالسعر.
    clothing_categories = c.execute(
        "SELECT id FROM categories WHERE section='souq' AND parent_id IS NOT NULL "
        "AND (name_ar LIKE '%ملابس%' OR name_ar LIKE '%أزياء%' OR name_ar LIKE '%ازياء%' "
        "OR lower(slug) LIKE '%cloth%' OR lower(slug) LIKE '%fashion%')"
    ).fetchall()
    for clothing in clothing_categories:
        price_field = c.execute(
            "SELECT id FROM category_fields WHERE category_id=? AND key='price'",
            (clothing['id'],)
        ).fetchone()
        if not price_field:
            c.execute(
                "INSERT INTO category_fields(category_id,key,label_ar,type,required,searchable,options,sort) "
                "VALUES(?,?,?,?,?,?,?,?)",
                (clothing['id'], 'price', 'السعر', 'price', 1, 0, None, 10)
            )
        else:
            c.execute(
                "UPDATE category_fields SET label_ar='السعر',type='price',required=1 "
                "WHERE id=? AND (type!='price' OR label_ar!='السعر' OR required!=1)",
                (price_field['id'],)
            )
    if not c.execute("SELECT 1 FROM regions").fetchone():
        # geographic structure only; coverage is activated explicitly by admin
        c.execute("INSERT INTO regions(id,parent_id,level,slug,name_ar,is_active) VALUES(1,NULL,'country','eg','مصر',1)")
        c.execute("INSERT INTO regions(id,parent_id,level,slug,name_ar,is_active) VALUES(2,1,'governorate','eg-kfs','كفر الشيخ',1)")
        c.execute("INSERT INTO regions(id,parent_id,level,slug,name_ar,is_active) VALUES(3,2,'markaz','eg-kfs-riyad','مركز الرياض',1)")
    # إحداثيات مركز الرياض (كفر الشيخ) للتحديد التلقائي بالـGPS؛ تُملأ فقط لو فارغة (لا تكتب فوق تعديل الإدارة)
    c.execute("UPDATE regions SET lat=31.314810,lng=30.928087 WHERE slug='eg-kfs-riyad' AND lat IS NULL AND lng IS NULL")
    seed_kfs_markaz(c)
    c.commit()
    if not c.execute("SELECT 1 FROM categories").fetchone():
        # section roots only; hidden until the admin activates them
        for sec, nm in (("medical", "الطبي"), ("souq", "سوق لاقينو"), ("delivery", "دليفري ومشاوير"), ("services", "الخدمات")):
            c.execute("INSERT INTO categories(section,slug,name_ar,is_active) VALUES(?,?,?,0)", (sec, sec, nm))
    if admin_phone and admin_pw and not c.execute("SELECT 1 FROM users WHERE phone=?", (admin_phone,)).fetchone():
        check_admin_password(admin_pw, admin_phone); s = secrets.token_hex(16)
        c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,created_at) VALUES(?,?,?,?,?,?)", (admin_phone, "مدير النظام", hpw(admin_pw, s), s, "admin", int(time.time())))
        community.migrate(c)  # «الدايرة»: إعادة تشغيل idempotent بعد إنشاء المدير ليُضبط community_owner_user_id على أقل admin id
    c.execute("DELETE FROM sessions WHERE expires<=?", (int(time.time()),))  # purge expired sessions at startup
    account.ensure_column(c)  # حذف الحساب (Google Play): users.deleted_at
    notif.install(c)
    staffperms.install(c)  # صلاحيات الموظفين لكل موظف (جدول جديد فقط؛ بدون صفوف = السلوك الحالي)
    idempotency.install(c)  # منع تكرار مسارات الإنشاء (جدول جديد فقط؛ بلا مفاتيح = السلوك الحالي)
    errorlog.install(c)  # سجل الأخطاء (جدول جديد فقط)
    prefs.install(c)  # تفضيلات المستخدم (لغة/وضع داكن) — وقت الإقلاع مش على مسار الطلب
    client_extras.install(c)  # courier_locations + rx_reservations — وقت الإقلاع مش على مسار الطلب
    exchange.install(c)  # سوق الصيدليات (إضافة بعد الخطوة 7): exchange_deals/images/reports (idempotent)
    provider_delivery.bind(push_new_order, audit, default_delivery_region, COUNT_SQL["orders"], push_completed=_delivery_completed_push); provider_delivery.install(c)  # Phase 40: زر «اطلب دليفري» للصيدليات
    shops.bind(audit, UP, resolve_region=resolve_region); shops.install(c)  # Phase 66 (م1 المحلات): shop_types + shops + مفتاح shops_enabled مطفي (idempotent)
    shop_delivery.bind(push_new_order, push_stop_order, audit, default_delivery_region, COUNT_SQL["orders"], region_fee, commission_for, LIMITS["orders"], shop_order_push, shop_customer_push, wallet_free=wallet_free, courier_push=courier_order_push); shop_delivery.install(c)  # Phase 69 (م4 المحلات): المحل يطلب مندوب + العميل يطلب من المحل (بعد shops.install لأنه يعيد كتابة triggers ntf_shop_)
    cart.bind(db, audit, commission_for, region_fee, _push_to_users, lambda cc, uid: bool(cc.execute("SELECT 1 FROM push_subs WHERE user_id=?", (uid,)).fetchone()) or fcm.has_tokens(cc, uid), throttled, note_fail, COVER, COVER_REV, is_online, wallet_free); cart.install(c)  # السلة متعددة المحلات (وحدة مستقلة، مطفية افتراضيًا) — wallet_free لفحص تغطية العمولة عند قبول القاومة
    push_broadcast.bind(db, audit, fcm.send_custom, push_send, vapid_keys, HOME_CAMPAIGN_SCREENS, market, UP); push_broadcast.install(c)  # «إشعار عرض»: بث إداري لكل المستخدمين (additive، أدمن فقط)
    products.bind(resolve_region=resolve_region); products.install(c)  # Phase 2: product_offers + medical sub-categories (idempotent)
    name_en.ensure(c)  # الأسماء الإنجليزية: عمود name_en اختياري (nullable) على كل جدول اسمه يظهر للمستخدم — إضافي فقط، idempotent، بلا مساس بأي عمود قائم
    for _vk, _ven in (("motorcycle", "Motorcycle"), ("tuk-tuk", "Tuk-tuk"), ("sedan", "Private car"), ("half-truck", "Light truck")):  # بذرة إنجليزية للأنواع الأربعة (قائمة ثابتة يملكها الأدمن) — بعد ضمان العمود، وبتمس الصفوف الفاضية بس
        c.execute("UPDATE vehicle_types SET name_en=? WHERE key=? AND name_en IS NULL", (_ven, _vk))
    product_orders.bind(push_new_order, push_stop_order, audit, region_fee, commission_for, COUNT_SQL["orders"], LIMITS["orders"]); product_orders.install(c)  # Phase 87: «اطلب من الصيدلية مباشرة» (بعد notif.install لأن triggers ntf_po_ تُنشأ هنا)
    rx.install(c)  # RX schema extensions (idempotent, additive migrations)
    try: c.execute("ALTER TABLE listings ADD COLUMN featured_until INTEGER")  # المرحلة 30: تمييز الإعلان حتى تاريخ (NULL = غير مميز). بعد market.migrate لأنه قد يعيد بناء الجدول
    except sqlite3.OperationalError: pass
    try: c.execute("ALTER TABLE listings ADD COLUMN anonymous INTEGER NOT NULL DEFAULT 0 CHECK(anonymous IN (0,1))")  # تحديث السوق المعزول: إظهار الاسم أو إخفاؤه
    except sqlite3.OperationalError: pass
    ensure_fts(c)  # المرحلة 30: فهرس بحث trigram للإعلانات (اختياري)
    indexes.ensure(c)  # فهارس ناقصة (إضافة فقط): السلة، الملفات، الإشعارات، دور المستخدم، أصل طلب الدليفري
    chat.install(c)  # Phase 4: chat_* tables + listings.contact_mode (idempotent; after market.migrate)
    fcm.install(c)  # Phase 8: fcm_tokens (Android push; idempotent, inert until LAQINO_FCM_SERVICE_ACCOUNT is set)
    fcm.db_factory = db  # إشعارات الإدارة بتتبعت في ثريد مستقل، فبيفتح اتصال خاص بيه
    try:  # الترحيل ماينفعش يمنع الإقلاع: أي فشل بيتسجّل والسيرفر بيكمل (ممنوع crash loop على البرودكشن)
        region_cleanup.migrate(c, audit)  # ترحيل لمرة واحدة (قرار المالك 7 ديسمبر): حذف مناطق الرياض الفرعية العشر وأجورتها — idempotent وبيرفض لو فيه اعتمادية
    except Exception as e:
        print("region_cleanup: فشل الترحيل، السيرفر هيكمل من غيره:", repr(e), file=sys.stderr, flush=True)
        try: errorlog.record(c, "server", path="region_cleanup.migrate", kind="migration", message=repr(e))
        except Exception: pass
    c.commit(); c.close()
def listing_clean_fields(c, cat_id, vals):
    """يتحقق من حقول التصنيف ويعيد (البيانات النظيفة، السعر). نفس قواعد النشر القديمة حرفيًا."""
    if not isinstance(vals, dict): raise E(400, "الحقول غير صالحة")
    clean, price = {}, None
    for f in c.execute("SELECT * FROM category_fields WHERE category_id=?", (cat_id,)):
        v = vals.get(f["key"])
        if v in (None, ""):
            if f["required"]: raise E(400, "الحقل مطلوب: " + f["label_ar"])
            continue
        if f["type"] in ("price", "number"):
            try: v = float(v)
            except (TypeError, ValueError): raise E(400, "قيمة غير صحيحة: " + f["label_ar"])
            if v < 0: raise E(400, "قيمة غير صحيحة: " + f["label_ar"])
            if f["type"] == "price": price = v
        elif f["type"] == "select" and v not in json.loads(f["options"]): raise E(400, "اختيار غير صالح: " + f["label_ar"])
        elif f["type"] in ("text", "date") and len(str(v)) > 1000: raise E(400, "النص طويل: " + f["label_ar"])
        clean[f["key"]] = v
    return clean, price
def listing_image_ids(c, uid, raw, listing_id=None):
    """يتحقق من قائمة صور: ≤8، بلا تكرار، كلها مرفوعة بواسطة هذا المستخدم عبر مسار السوق، وغير مرتبطة بإعلان آخر."""
    if raw is None: return []
    if not isinstance(raw, list) or len(raw) > market.MAX_LISTING_IMAGES or len(set(map(repr, raw))) != len(raw) or not all(isinstance(i, int) and not isinstance(i, bool) for i in raw):
        raise E(400, "قائمة الصور غير صالحة (حتى %d صور بلا تكرار)" % market.MAX_LISTING_IMAGES)
    for fid in raw:
        r = c.execute("SELECT f.owner_id,li.listing_id FROM files f JOIN market_files mf ON mf.file_id=f.id LEFT JOIN listing_images li ON li.file_id=f.id WHERE f.id=?", (fid,)).fetchone()
        if not r or r["owner_id"] != uid or (r["listing_id"] is not None and r["listing_id"] != listing_id): raise E(400, "صورة غير صالحة")
    return raw
def rm_upload(path):
    try: os.remove(os.path.join(UP, path))
    except OSError: pass
ACTIVE = "('assigned','heading_pickup','picked_up','heading_customer','arrived','awaiting_confirmation')"  # phones are shared between the two parties only while an order is in these states
CONTACT_LIMIT = 30  # distinct phone numbers (listings + services + doctors + labs combined) one user may reveal per hour
CONTACT_ACTIONS = ("listing.contact", "service.contact", "doctor.contact", "lab.contact")
def contact_guard(c, u, action, target, msg="تجاوزت الحد المسموح لعرض الأرقام، حاول لاحقًا"):
    """Every public phone number sits behind login + one shared hourly cap, so no section is an easier scraping target than another."""
    cut = int(time.time()) - 3600; t = str(target)
    if c.execute("SELECT 1 FROM audit_log WHERE actor_id=? AND action=? AND target=? AND at>?", (u["id"], action, t, cut)).fetchone(): return
    n = c.execute("SELECT COUNT(DISTINCT action||':'||target) FROM audit_log WHERE actor_id=? AND action IN (%s) AND at>?" % ",".join("?" * len(CONTACT_ACTIONS)), (u["id"],) + CONTACT_ACTIONS + (cut,)).fetchone()[0]
    if n >= CONTACT_LIMIT: raise E(429, msg)
    audit(c, u["id"], action, t); c.commit()
LIMITS = {"orders": 5, "inquiries": 10, "prescriptions": 5, "files": 20}  # per-user caps on open items (server-side abuse guard)
# حد الرفع الزمني (إصلاح 11 ديسمبر 2026): عدّاد الملفات المستقل بيستثني أي ملف مربوط بميزة،
# فالربط لوحده كان بيرجّع العدّاد صفر وحلقة رفع+ربط كانت بتفضّي القرص بلا أي 429.
# الحد هنا زمني ومش مربوط بحالة الملف، فمفيش ربط يقدر يصفّره.
UPLOAD_BURST, UPLOAD_BURST_WINDOW = 30, 300      # 30 صورة في 5 دقايق
UPLOAD_DAY, UPLOAD_DAY_WINDOW = 120, 86400       # 120 صورة في اليوم
# قرار ١١ ديسمبر 2026 (مراجعة كريم): صيدلية أو محل بيرفع صور أصنافه بالجملة (استيراد Excel)
# كان بياخد 429 على الحد العادي. الحد الأعلى لمين عنده صيدلية أو محل بس — حد العميل العادي
# (30/5 دقايق و120/يوم) زي ما هو بالحرف.
UPLOAD_BURST_BULK, UPLOAD_DAY_BULK = 300, 1200   # 300 صورة في 5 دقايق و1200 في اليوم لصيدلية/محل
PICKUP_KINDS = (provider_delivery.KIND, shop_delivery.PICKUP)  # طلبات «استلام من مؤسسة»: بلا أجرة، قبول مباشر، وتمتد حتى التسليم للعميل (صيدلية أو محل)
# م79: «المحل يطلب مندوب» صار بنفس مسار الصيدلية (provider_delivery.NEXT): للمحل ← استلم ← للعميل ← سلّم؛ ينتهي عند التسليم للعميل والعمولة عند الاستلام
OPEN_ORDERS = "('searching','assigned','heading_pickup','picked_up','heading_customer','arrived','awaiting_confirmation')"
COUNT_SQL = {
    "orders": "SELECT COUNT(*) FROM delivery_orders WHERE customer_id=? AND status IN " + OPEN_ORDERS,
    "inquiries": "SELECT COUNT(*) FROM medicine_inquiries WHERE customer_id=? AND status='open'",
    "prescriptions": "SELECT COUNT(*) FROM prescriptions WHERE customer_id=? AND status!='closed' AND id NOT IN (SELECT prescription_id FROM rx_completed)",  # المرحلة 55: المكتملة لا تُحسب
    # Count only standalone/unattached uploads against the temporary 20-file quota.
    # Once a file is attached to a feature, that feature's own quota/policy applies.
    # This deliberately excludes courier verification documents and avatars too;
    # those were missing here and could permanently exhaust the generic quota.
    "files": "SELECT COUNT(*) FROM files WHERE owner_id=?"
        " AND id NOT IN (SELECT file_id FROM market_files)"
        " AND id NOT IN (SELECT file_id FROM listing_images)"
        " AND id NOT IN (SELECT file_id FROM chat_messages WHERE file_id IS NOT NULL)"
        " AND id NOT IN (SELECT file_id FROM prescriptions WHERE file_id IS NOT NULL)"
        " AND id NOT IN (SELECT file_id FROM rx_images)"
        " AND id NOT IN (SELECT file_id FROM courier_documents)"
        " AND id NOT IN (SELECT avatar_file_id FROM couriers WHERE avatar_file_id IS NOT NULL)"
        " AND id NOT IN (SELECT photo_file_id FROM doctors WHERE photo_file_id IS NOT NULL)"
        " AND id NOT IN (SELECT photo_file_id FROM labs WHERE photo_file_id IS NOT NULL)"
        " AND id NOT IN (SELECT file_id FROM product_images)"
        " AND id NOT IN (SELECT file_id FROM exchange_images)"
        " AND id NOT IN (SELECT file_id FROM shop_item_images)"
        " AND id NOT IN (SELECT logo_file_id FROM shops WHERE logo_file_id IS NOT NULL)"
        " AND id NOT IN (SELECT cover_file_id FROM shops WHERE cover_file_id IS NOT NULL)"
        " AND id NOT IN (SELECT logo_file_id FROM providers WHERE logo_file_id IS NOT NULL)"
        " AND id NOT IN (SELECT cover_file_id FROM providers WHERE cover_file_id IS NOT NULL)"
}
def bulk_uploader(c, uid):
    """حساب بيرفع صور بالجملة: صيدلية معتمدة أو محل معتمد (صاحب محل). حد الرفع بيبقى أعلى."""
    try:
        if c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (uid,)).fetchone(): return True
        if c.execute("SELECT 1 FROM shops WHERE owner_id=? AND status='approved'", (uid,)).fetchone(): return True
    except sqlite3.Error:
        return False
    return False


def check_limit(c, what, uid, msg):
    if c.execute(COUNT_SQL[what], (uid,)).fetchone()[0] >= LIMITS[what]: raise E(429, msg)

def _inquiry_expire_status(c):
    """الحالة اللي تتكتب للاستفسار المنتهي: expired لو الـCHECK بيقبلها، وإلا أقرب حالة نهائية مسموحة.
    قاعدة قديمة الـCHECK بتاعها ما بيعرفش expired (زي open/answered) — الكتابة وقتها بترمي IntegrityError
    وترجّع 500 من صفحة الاستفسارات، فبنختار حالة مسموحة فعلًا. مفيش ولا حالة مسموحة: None (منلمسش الصفوف)."""
    sql = (c.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='medicine_inquiries'").fetchone() or [None])[0] or ""
    for st in ("expired", "closed", "cancelled", "answered"):
        if ("'" + st + "'") in sql: return st
    return None

def expire_inquiries(c, now=None):
    """قرار الـ user: سؤال التوفر المفتوح ينتهي بعد inquiry_ttl_hours ساعة (افتراضي 24،
    قابل للتغيير من settings). Lazy: يُحدَّث عند أي قراءة/كتابة على الاستفسارات، فلا
    يحتاج مجدولًا. خارج rx.py ومنطق التوصيل تمامًا."""
    hrs = float(({r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}).get("inquiry_ttl_hours", 24))
    st = _inquiry_expire_status(c)
    if not st: return  # جدول مش موجود أو CHECK قديم ما بيقبلش أي حالة نهائية: نسيب الصفوف بدل ما نكسر الصفحة
    try:
        c.execute("UPDATE medicine_inquiries SET status=? WHERE status='open' AND created_at<?", (st, int((now or time.time()) - hrs * 3600)))
    except sqlite3.IntegrityError:
        c.rollback(); return  # حزام أمان: CHECK قديم يرفض الحالة — الصفحة تفضل شغالة
    c.commit()
LOGIN_MAX, LOGIN_WINDOW = 5, 900
REG_PER_IP, REG_PER_IP_WINDOW = int(os.environ.get("LAQINO_REG_PER_HOUR", 5)), 3600
REG_GLOBAL, REG_GLOBAL_WINDOW = int(os.environ.get("LAQINO_REG_PER_DAY", 200)), 86400
# Throttle state lives in SQLite (table `throttle`) so it survives restarts. Keys: "login|ip|phone", "reg|ip", "reg|*".
def throttled(c, key, mx=None, window=None):
    mx = LOGIN_MAX if mx is None else mx; window = LOGIN_WINDOW if window is None else window
    return c.execute("SELECT COUNT(*) FROM throttle WHERE k=? AND ts>?", (key, int(time.time()) - window)).fetchone()[0] >= mx
def note_fail(c, key):
    now = int(time.time())
    c.execute("DELETE FROM throttle WHERE ts<?", (now - 86400,))  # bound table size: nothing is ever counted past 24h
    c.execute("INSERT INTO throttle(k,ts) VALUES(?,?)", (key, now)); c.commit()
def throttle_reset(c, key): c.execute("DELETE FROM throttle WHERE k=?", (key,)); c.commit()
def throttle_clear(c=None):
    own = c is None; c = c or db(); c.execute("DELETE FROM throttle"); c.commit()
    if own: c.close()
PRESENCE_ENFORCED = True  # production default: a courier counts as online only with a fresh heartbeat (legacy tests switch this off via testutil)
def cfg(c, key, default):
    r = c.execute("SELECT value FROM settings WHERE key=?", (key,)).fetchone()
    try: return float(r[0]) if r else default
    except ValueError: return default
def is_online(c, cr):
    if not cr["is_available"]: return False
    return (not PRESENCE_ENFORCED) or cr["last_seen"] >= int(time.time()) - int(cfg(c, "heartbeat_ttl", 45))
OFFLINE_RECEIVING_OFF = "استقبال الطلبات متوقف، فعّله الأول"  # is_available=0: the courier's own standing switch is off
OFFLINE_CONNECTION = "الاتصال انقطع، افتح اللوحة"  # receiving is on but the heartbeat is stale
def offline_reason(c, cr):
    """None when the courier is online; otherwise (code, Arabic message) separating the two causes behind is_online() == False."""
    if is_online(c, cr): return None
    return ("receiving_off", OFFLINE_RECEIVING_OFF) if not cr["is_available"] else ("connection_lost", OFFLINE_CONNECTION)
def couriers_covering(c, rid, vt=None):
    """عدد المناديب المعتمدين اللي تغطيتهم تشمل منطقة الطلب (نفس COVER/COVER_REV اللي بيستخدمها قبول الطلب).
    vt=None معناها أي نوع مركبة. تُستخدم لتحذير العميل إن مفيش مندوب في منطقته — تحذير مش منع."""
    if not rid: return 0
    sql = "SELECT COUNT(*) FROM couriers cr JOIN users u ON u.id=cr.user_id AND u.role='courier' WHERE cr.status='approved' AND (cr.region_id IN " + COVER + " OR cr.region_id IN " + COVER_REV + ")"
    args = [rid, rid]
    if vt: sql += " AND cr.vehicle_type=?"; args.append(vt)
    return int(c.execute(sql, args).fetchone()[0])
def default_delivery_region(c):
    """المنطقة الداخلية لطلب التوصيل (المرحلة 28): مركز الرياض إن وُجد وكان مفعّلًا، وإلا أول مركز مفعّل، وإلا None."""
    r = c.execute("SELECT id FROM regions WHERE slug='eg-kfs-riyad' AND is_active=1").fetchone() or c.execute("SELECT id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY id LIMIT 1").fetchone()
    return r[0] if r else None

def delivery_region_guard(c, u, requested=None):
    """قرار المالك 8 ديسمبر 2026: طلب التوصيل ما يوصلش لمنطقة مش منطقة العميل.
    منطقة الحساب هي الحاكمة: مفيش تحويل صامت لمنطقة تانية، ومفيش منطقة افتراضية.
    - مفيش منطقة على الحساب (زائر/حساب جديد) → 400 يطلب منه يختار منطقته الأول.
    - منطقة الحساب مقفولة أو مش موجودة → 400، مفيش تحويل صامت (كان بيروح لمركز الرياض).
    - region_id في الطلب لازم يساوي منطقة الحساب، وإلا 400.
    ترجع منطقة الطلب (id) أو ترمي E(400) بكود مفهوم للعميل. مفيش فيها أي منطق أجرة أو توزيع."""
    areg = u["region_id"] if u is not None else None
    try: areg = int(areg) if areg is not None else None
    except (TypeError, ValueError): areg = None
    if areg is None: raise E(400, "مفيش منطقة محددة لحسابك — اختار منطقتك الأول وبعدها اطلب", "DELIVERY_NO_REGION")
    row = c.execute("SELECT is_active FROM regions WHERE id=?", (areg,)).fetchone()
    if not row or not row[0]: raise E(400, "منطقتك مقفولة أو مش موجودة دلوقتي — اختار منطقتك من حسابك الأول", "DELIVERY_REGION_CLOSED")
    if requested not in (None, ""):
        try: req = int(requested)
        except (TypeError, ValueError): raise E(400, "الطلب لازم يكون في منطقتك — المنطقة المختارة مش منطقة حسابك", "DELIVERY_REGION_NOT_YOURS")
        if req != areg:  # مختلف = برّه منطقة العميل. التابع (منطقة فرعية جوه منطقته) مقبول لأنه جوه منطقته.
            if not c.execute("SELECT is_active FROM regions WHERE id=?", (req,)).fetchone():
                raise E(400, "الطلب لازم يكون في منطقتك — المنطقة المختارة مش منطقة حسابك", "DELIVERY_REGION_NOT_YOURS")
            if req not in {int(x[0]) for x in c.execute("WITH RECURSIVE t(id) AS (SELECT ? UNION SELECT g.id FROM regions g JOIN t ON g.parent_id=t.id) SELECT id FROM t", (areg,))}:
                raise E(400, "الطلب لازم يكون في منطقتك — المنطقة المختارة مش منطقة حسابك", "DELIVERY_REGION_NOT_YOURS")
            _rq = c.execute("SELECT is_active FROM regions WHERE id=?", (req,)).fetchone()
            if _rq and not _rq[0]:  # فرع مقفول جوه منطقة العميل: رفض صريح، مش تسجيل صامت على منطقة مقفولة
                raise E(400, "المنطقة المختارة مقفولة دلوقتي — اختار منطقة تانية في منطقتك", "DELIVERY_REGION_CLOSED")
        # بنرجّع المنطقة المطلوبة نفسها (القرية/الحي) مش منطقة الحساب: تسجيل الطلب على المدينة
        # كان بيخلي مندوب قرية تانية يشوف طلب القرية (عيب 8 ديسمبر في دمج بوابة الدليفري).
        return req
    return areg

def fare_reset_sql(c, oid):
    """قرار المالك 8 ديسمبر 2026: عند التبديل أو الإرجاع للبحث —
    - أجرة اقترحها المندوب والعميل وافق عليها (offer_fee فاضي) → تتصفّر: fare_status='none' وfee=0 وcommission=0،
      والمندوب الجديد يقترح من جديد.
    - أجرة العميل نفسه (offer_fee متسجل على الطلب) → تفضل زي ما هي وfare_status='approved'.
    بترجع الجزء اللي يتحط في UPDATE."""
    o = c.execute("SELECT fee,offer_fee,fare_status,commission FROM delivery_orders WHERE id=?", (oid,)).fetchone()
    if o and o["offer_fee"] is not None and float(o["fee"] or 0) == float(o["offer_fee"]):
        return "fare_status='approved'"
    return "fare_status='none',fee=0,commission=0"

def region_fee(c, rid):
    """أجرة التوصيل الافتراضية لمنطقة (مع حدّيها min/max): المنطقة نفسها ثم أقرب منطقة أعلى منها لها أجرة (قرية/حي ← مركز ← محافظة).
    كانت المطابقة تامة فقط، فالعميل الذي يختار قرية تابعة لمركز مسعَّر يرى «الدليفري غير متاح» رغم أن المندوب (تغطيته تشمل التابعات) متصل.
    المنطقة المطلوبة يجب أن تكون مفعّلة. يرجع {"fee": ..} أو None."""
    try: n = int(rid)
    except (TypeError, ValueError): return None
    r = c.execute("SELECT is_active FROM regions WHERE id=?", (n,)).fetchone()
    if not r or not r[0]: return None
    for _ in range(8):
        f = c.execute("SELECT rf.fee,r.parent_id,rf.min_fee,rf.max_fee FROM regions r LEFT JOIN region_fees rf ON rf.region_id=r.id WHERE r.id=?", (n,)).fetchone()
        if not f: return None
        if f[0] is not None: return {"fee": f[0], "min": f[2] if f[2] is not None else f[0], "max": f[3] if f[3] is not None else f[0]}  # بلا حدود مخزّنة = أجرة ثابتة لا يعدّلها المندوب
        if f[1] is None: return None
        n = f[1]
    return None
def commission_for(c, fee, ct=None, cv=None):
    """عمولة لاقينو لأجرة معيّنة بنفس معادلة النظام الحالي (ثابتة أو نسبة). نوع/قيمة العمولة تُثبَّتان على الطلب عند إنشائه (comm_type/comm_value) فلا يغيّرهما تعديل الإعدادات لاحقًا؛
    الطلبات القديمة بلا لقطة تستعمل الإعدادات الحالية. تُحسب عند الاقتراح وتُخصم مرة واحدة فقط عند الإغلاق عبر charge_commission."""
    if ct is None:
        cm = {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}; ct, cv = cm.get("commission_type"), cm.get("commission_value", 0)
    return round(float(cv) * (fee / 100 if ct == "percent" else 1), 2)
COVER = "(WITH RECURSIVE r(id) AS (SELECT ? UNION SELECT g.id FROM regions g JOIN r ON g.parent_id=r.id) SELECT id FROM r)"
_ORDER_STATUS_AR = {"searching": "بندور على مندوب", "assigned": "مندوب قبل الطلب", "picked_up": "المندوب استلم",
                    "awaiting_confirmation": "مستني تأكيدك", "completed": "خلص", "delivered": "اتسلّم", "cancelled": "ملغي"}


def _delivery_sig(pickup, dropoff, details, offer_fee, vehicle, lat, lng):
    """بصمة محتوى طلب التوصيل: نفس المفتاح + نفس البصمة = إعادة محاولة (نرجّع نفس الطلب)،
    بصمة مختلفة = تعديل حقيقي لازم يبان (409 يحمل الطلب الأول) — نفس قاعدة طلبات الصيدلية."""
    def num(v):
        try: return None if v is None else round(float(v), 2)
        except (TypeError, ValueError): return None
    return json.dumps([str(pickup or ""), str(dropoff or ""), str(details or ""), num(offer_fee),
                       str(vehicle or ""), num(lat), num(lng)], ensure_ascii=False, sort_keys=True)


def region_scope_governorate(c, rid):
    """نطاق فلترة أي محتوى بالمنطقة — بيفوّض للدالة الوحيدة region_scope.scope (الاسم قديم، السلوك واحد)."""
    return region_scope.scope(c, rid)


LEDGER_SQL = ("SELECT kind,amount,ref_type,ref_id,created_at,NULL reason FROM wallet_entries WHERE user_id=? UNION ALL SELECT 'adjustment',amount,'adjustment',id,created_at,reason FROM wallet_adjustments WHERE user_id=? "
              "ORDER BY created_at DESC, ref_id DESC LIMIT %d")  # one merged ledger: ordinary entries + admin adjustments
def wallet_free(c, uid):
    bal = c.execute("SELECT (SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?)+(SELECT COALESCE(SUM(amount),0) FROM wallet_adjustments WHERE user_id=?)", (uid, uid)).fetchone()[0]
    held = c.execute("SELECT COALESCE(SUM(commission),0) FROM delivery_orders o WHERE courier_id=? AND status NOT IN('completed','cancelled','disputed') AND NOT EXISTS(SELECT 1 FROM wallet_entries w WHERE w.kind='commission' AND w.ref_type='order' AND w.ref_id=o.id)", (uid,)).fetchone()[0]  # المرحلة 28: العمولة المخصومة فعلًا (عند التسليم) لا تُحجز مرة ثانية
    try:  # عمولة طلبات السلة المقبولة ولم تُحصّل بعد محجوزة زي الطلب العادي (قرار المالك: حاجز رصيد للسلة كمان)
        held += c.execute("SELECT COALESCE(SUM(commission),0) FROM cart_orders o WHERE o.courier_id=? AND o.status NOT IN('completed','cancelled') AND NOT EXISTS(SELECT 1 FROM wallet_entries w WHERE w.kind='commission' AND w.ref_type='cart_order' AND w.ref_id=o.id)", (uid,)).fetchone()[0]
    except sqlite3.Error: pass  # قاعدة بلا جداول السلة (وحدة السلة لسه ما اتركبتش): مفيش حجز سلة
    return bal, bal - held
# ---- Web Push (VAPID, no payload): wakes a courier's device when a new order appears. The push carries NO data; the app fetches orders itself after login.
PUSH_HOSTS = ("fcm.googleapis.com", "android.googleapis.com", "push.services.mozilla.com", "push.apple.com", "notify.windows.com")  # known push services only (SSRF guard)
def push_endpoint_ok(url):
    from urllib.parse import urlparse as _up
    try: p = _up(url)
    except ValueError: return False
    if len(url) > 600 or not p.hostname: return False
    if os.environ.get("LAQINO_PUSH_ALLOW_ANY") == "1": return p.scheme in ("http", "https")  # tests only
    return p.scheme == "https" and any(p.hostname == h or p.hostname.endswith("." + h) for h in PUSH_HOSTS)
def vapid_keys(c):
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives import serialization as ser
    r = c.execute("SELECT priv,pub FROM push_keys WHERE id=1").fetchone()
    if r: return r["priv"], r["pub"]
    k = ec.generate_private_key(ec.SECP256R1())
    priv = _b64u(k.private_numbers().private_value.to_bytes(32, "big")); pub = _b64u(k.public_key().public_bytes(ser.Encoding.X962, ser.PublicFormat.UncompressedPoint))
    c.execute("INSERT OR IGNORE INTO push_keys VALUES(1,?,?)", (priv, pub)); c.commit()
    r = c.execute("SELECT priv,pub FROM push_keys WHERE id=1").fetchone(); return r["priv"], r["pub"]
def vapid_header(priv, pub, endpoint):
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives import hashes
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
    from urllib.parse import urlparse as _up
    pr = _up(endpoint); aud = pr.scheme + "://" + pr.netloc
    head = _b64u(json.dumps({"typ": "JWT", "alg": "ES256"}, separators=(",", ":")).encode()); body = _b64u(json.dumps({"aud": aud, "exp": int(time.time()) + 12 * 3600, "sub": os.environ.get("LAQINO_VAPID_SUBJECT", "mailto:admin@example.com")}, separators=(",", ":")).encode())
    key = ec.derive_private_key(int.from_bytes(base64.urlsafe_b64decode(priv + "=="), "big"), ec.SECP256R1())
    r, s_ = decode_dss_signature(key.sign((head + "." + body).encode(), ec.ECDSA(hashes.SHA256())))
    return "vapid t=%s.%s.%s, k=%s" % (head, body, _b64u(r.to_bytes(32, "big") + s_.to_bytes(32, "big")), pub)
def push_send(endpoint, priv, pub, ttl):
    import urllib.request, urllib.error
    rq = urllib.request.Request(endpoint, b"", {"Authorization": vapid_header(priv, pub, endpoint), "TTL": str(int(ttl)), "Urgency": "high", "Content-Length": "0"}, method="POST")
    try:
        with urllib.request.urlopen(rq, timeout=6) as r: return r.status
    except urllib.error.HTTPError as e: return e.code
    except Exception as e:
        print("web push request failed:", type(e).__name__, repr(e), file=sys.stderr)
        return 0
def active_vehicle_type(c, key):
    key = str(key or "").strip()
    if not key: return None
    return c.execute("SELECT key FROM vehicle_types WHERE key=? AND is_active=1", (key,)).fetchone()
# شرط «عنده جهاز مسجّل» في push_targets — منفصل عشان إشعار «طلب متاح» داخل التطبيق يستخدم نفس الأهلية بلا هذا الشرط.
_DEV = " AND (EXISTS(SELECT 1 FROM push_subs p WHERE p.user_id=cr.user_id) OR EXISTS(SELECT 1 FROM fcm_tokens ft WHERE ft.user_id=cr.user_id))"
def push_targets(c, oid, require_device=True, split=False):
    """Couriers to wake for an order: approved, receiving orders (couriers.is_available = the courier's standing choice), covering the region, with a registered push device, enough wallet for the commission, not the customer, not already rejected it.
    Heartbeat freshness (last_seen) is deliberately NOT a condition: a closed app has no heartbeat. Waking is NOT dispatch: offers/accept still require a fresh heartbeat, which the courier panel resumes by itself when opened.
    require_device=False: same eligibility without the "has a push device" condition — used by the in-app "order available" notification so a courier who is eligible for the order sees it in the notifications list even with no registered device."""
    o = c.execute("SELECT customer_id,region_id,commission,search_started_at,created_at,vehicle_type FROM delivery_orders WHERE id=? AND status='searching'", (oid,)).fetchone()
    if not o: return ([], []) if split else []
    # عمود has_dev جوه نفس الاستعلام: نداء أهلية واحد يخدم الاتنين — القايمة الكاملة
    # للإشعار الداخلي، والقايمة اللي عندها جهاز للإيقاظ والـsweep. من غير ما نعيد الاستعلام.
    _HD = ", (EXISTS(SELECT 1 FROM push_subs p WHERE p.user_id=cr.user_id) OR EXISTS(SELECT 1 FROM fcm_tokens ft WHERE ft.user_id=cr.user_id)) AS has_dev"
    out, out_dev = [], []
    def _add(uid_, has_dev):
        if uid_ in out: return
        out.append(uid_)
        if has_dev: out_dev.append(uid_)
    for r in c.execute("SELECT cr.user_id" + _HD + " FROM couriers cr JOIN users u ON u.id=cr.user_id AND u.role='courier' WHERE cr.status='approved' AND cr.is_available=1 AND cr.user_id!=? AND cr.vehicle_type=? AND (cr.region_id IN " + COVER_REV + " OR cr.region_id IN " + COVER + ") AND NOT EXISTS(SELECT 1 FROM order_offers f WHERE f.order_id=? AND f.courier_id=cr.user_id AND f.status IN('rejected','lost'))", (o["customer_id"], o["vehicle_type"], o["region_id"], o["region_id"], oid)).fetchall():
        if wallet_free(c, r["user_id"])[1] >= o["commission"]: _add(r["user_id"], bool(r["has_dev"]))
    nb = neighbor_cover(c, o["region_id"])
    if nb and expansion_open(c, o["region_id"], o["search_started_at"] if o["search_started_at"] > 0 else o["created_at"], int(time.time())):  # المرحلة 64: المناطق المجاورة
        nbl = sorted(nb)
        for r in c.execute(("SELECT cr.user_id" + _HD + " FROM couriers cr JOIN users u ON u.id=cr.user_id AND u.role='courier' WHERE cr.status='approved' AND cr.is_available=1 AND cr.user_id!=? AND cr.vehicle_type=? AND cr.region_id IN (%s) AND NOT EXISTS(SELECT 1 FROM order_offers f WHERE f.order_id=? AND f.courier_id=cr.user_id AND f.status IN('rejected','lost'))") % ",".join("?" * len(nbl)), (o["customer_id"], o["vehicle_type"], *nbl, oid)).fetchall():
            if wallet_free(c, r["user_id"])[1] >= o["commission"]: _add(r["user_id"], bool(r["has_dev"]))
    if split: return out, out_dev
    return out_dev if require_device else out
COVER_REV = "(WITH RECURSIVE r(id) AS (SELECT ? UNION SELECT g.parent_id FROM regions g JOIN r ON g.id=r.id WHERE g.parent_id IS NOT NULL) SELECT id FROM r)"  # courier region must be the order region or one of its ancestors

def _region_gate(c, u, row_region_id, req_rid=None):
    """بوابة منطقة صفحات التفاصيل. ترجع dict رد جاهز لو المحتوى برّه نطاق الطالب، أو None لو مسموح.

    - الأدمن/الموظف معفيين، ومالك المحتوى بيمرّ من مساره (public/own) قبل البوابة.
    - المسجّل بلا منطقة معروفة = مسموح (مفيش أساس نحاسبه عليه).
    - الزائر: نطاقه اللي بعته مع الطلب (req_rid من region_scope.request_region: region_id أو هيدر X-Region-Id)؛
      ولو مفيش = 403 REGION_REQUIRED برسالة يختار منطقته، مش فتح محتوى أي منطقة بالتعداد.
    - الرد 403 بكود ثابت OUT_OF_REGION ورسالة مفهومة، مش 404 خام.
    التعريف الواحد في region_scope.gate — نفس البوابة بتخدم المحلات والصيدليات كمان.
    """
    return region_scope.gate(c, u, row_region_id, req_rid)


def _tag_or(c, items, rowids, orid, cache=None):
    """يضيف out_of_region + region_name لقايمة نتائج (dicts) مقابل المنطقة الحاكمة orid — القايمة نفسها تفضل شجرة المنطقة."""
    cache = {} if cache is None else cache
    for it, rid_ in zip(items, rowids):
        rid_ = int(rid_ or 0) or None
        if rid_ and rid_ not in cache:
            _q = c.execute("SELECT name_ar FROM regions WHERE id=?", (rid_,)).fetchone()
            cache[rid_] = _q[0] if _q else None
        it["region_name"] = cache.get(rid_) if rid_ else None
        it["out_of_region"] = bool(orid and rid_ != orid)
    return items
# ---- المرحلة 64: التوسّع للمناطق المجاورة (الأدمن يربط المناطق يدويًا في region_neighbors، مثلًا الرياض ↔ سيدي سالم).
# الطلب يظهر أولًا لمناديب منطقته؛ ويتوسّع لمناديب المناطق المجاورة فورًا إن لم يكن في منطقته مندوب متصل، أو بعد neighbor_expand_secs (افتراضي 60ث) دون قبول.
def _cover_set(c, rid):
    """مناطق المندوب التي تخدم طلبًا في rid مباشرة: المنطقة نفسها وأسلافها وأحفادها."""
    return {r[0] for r in c.execute("SELECT id FROM " + COVER_REV, (rid,))} | {r[0] for r in c.execute("SELECT id FROM " + COVER, (rid,))}
def neighbor_cover(c, rid):
    """مناطق المندوب المسموح لها بالتوسّع على طلب في rid (جيران المنطقة وأسلافها، وما يغطّيه كل جار) بعد استبعاد التغطية المباشرة."""
    out = set()
    for a in {r[0] for r in c.execute("SELECT id FROM " + COVER_REV, (rid,))}:
        for (n,) in c.execute("SELECT neighbor_id FROM region_neighbors WHERE region_id=?", (a,)).fetchall(): out |= _cover_set(c, n)
    return out - _cover_set(c, rid) if out else out
def expansion_open(c, rid, started, now):
    if now - started >= int(cfg(c, "neighbor_expand_secs", 60)): return True
    cov = sorted(_cover_set(c, rid))
    rows = c.execute("SELECT * FROM couriers WHERE status='approved' AND region_id IN (%s)" % ",".join("?" * len(cov)), cov).fetchall()
    return not any(is_online(c, r) for r in rows)  # لا مندوب متصل في منطقته → لا داعي للانتظار
def can_extend(c, courier_region, o, now=None):
    """هل يحق لمندوب في courier_region رؤية/قبول الطلب o (صف فيه region_id وsearch_started_at وcreated_at) عبر التوسّع للمجاورة؟"""
    now = now or int(time.time()); started = o["search_started_at"] if o["search_started_at"] and o["search_started_at"] > 0 else o["created_at"]
    nb = neighbor_cover(c, o["region_id"])
    return bool(nb) and courier_region in nb and expansion_open(c, o["region_id"], started, now)
# ---- Repeating push (phase 17): the wake-up push is re-sent every `push_repeat_secs` (default 25s; 0 = off) while the order is still searching,
# then ONE final "sweep" push when it is accepted / cancelled / expired so devices drop the alert. The push still carries NO data:
# sw.js asks /api/push/state how many orders are still waiting for that device's courier and shows or clears the alert accordingly.
PUSH_WORKERS = 16        # أقصى إرسالات Web Push متزامنة في الجولة الواحدة
PUSH_MIN_GAP = 5          # seconds, floor for push_repeat_secs (lowered only by tests)
PUSH_MAX_ROUNDS = 20      # hard cap of repeats per order
_PUSH_LOOPS, _PUSH_LOCK = {}, threading.Lock()
def push_pending(c, uid):
    """How many searching orders are currently waiting for this courier (same eligibility as push_targets). Count only, never order data."""
    cr = c.execute("SELECT region_id,vehicle_type FROM couriers WHERE user_id=? AND status='approved' AND is_available=1", (uid,)).fetchone()  # receiving orders; no last_seen freshness (a closed app has no heartbeat)
    now = int(time.time())
    if not cr: return 0
    win = int(cfg(c, "search_timeout", 300)); free = wallet_free(c, uid)[1]; n = 0
    for o in c.execute("SELECT o.commission FROM delivery_orders o WHERE o.status='searching' AND o.courier_id IS NULL AND o.customer_id!=? AND o.vehicle_type=? AND (o.region_id IN " + COVER + " OR o.region_id IN " + COVER_REV + ") AND (CASE WHEN o.search_started_at>0 THEN o.search_started_at ELSE o.created_at END)>? AND NOT EXISTS(SELECT 1 FROM order_offers f WHERE f.order_id=o.id AND f.courier_id=? AND f.status IN('rejected','lost'))", (uid, cr["vehicle_type"], cr["region_id"], cr["region_id"], now - win, uid)).fetchall():
        if free >= o["commission"]: n += 1
    for o in c.execute("SELECT o.id,o.commission,o.region_id,o.search_started_at,o.created_at FROM delivery_orders o WHERE o.status='searching' AND o.courier_id IS NULL AND o.customer_id!=? AND o.vehicle_type=? AND (CASE WHEN o.search_started_at>0 THEN o.search_started_at ELSE o.created_at END)>? AND NOT EXISTS(SELECT 1 FROM order_offers f WHERE f.order_id=o.id AND f.courier_id=? AND f.status IN('rejected','lost'))", (uid, cr["vehicle_type"], now - win, uid)).fetchall():  # المرحلة 64: التوسّع للمجاورة
        if free >= o["commission"] and can_extend(c, cr["region_id"], o, now): n += 1
    return n
def _push_to_users(c, uids, ttl, native=True, kind="order", target=None, oid=None, oid_kind=None):
    """Web Push and Android FCM are independent best-effort channels; failure in either must not suppress the other."""
    n = 0
    try:
        priv, pub = vapid_keys(c)
        eps = [sub["endpoint"] for uid in uids for sub in c.execute("SELECT endpoint FROM push_subs WHERE user_id=?", (uid,)).fetchall()]
        from concurrent.futures import ThreadPoolExecutor  # إرسال متوازٍ بدفعات محدودة؛ لا يغيّر من يُوقَظ، والـDB يُلمس من هذا الخيط فقط
        with ThreadPoolExecutor(max_workers=PUSH_WORKERS) as ex:
            for ep, st in zip(eps, ex.map(lambda e: push_send(e, priv, pub, ttl), eps)):
                if st in (404, 410): c.execute("DELETE FROM push_subs WHERE endpoint=?", (ep,)); c.commit()  # اشتراك ميت: تنظيف
                elif 200 <= st < 300: n += 1
    except Exception as e:
        print("web push failed:", e, file=sys.stderr)
    if native:
        try:
            kw = {"kind": kind}  # oid/oid_kind إضافة فقط: لو مفيش رقم نبعته، منبعتش المفتاحين خالص — أي send قديم أو مُستبدَل في الاختبارات يفضل شغال
            if target: kw["target"] = target
            if oid is not None or oid_kind is not None: kw.update(oid=oid, oid_kind=oid_kind)
            n += fcm.send(c, uids, ttl, **kw)
        except Exception as e:
            print("native FCM push failed:", e, file=sys.stderr)
    return n
def _delivery_completed_push(pid, oid):
    """إشعار الصيدلية على أجهزتها إن التوصيل اكتمل: لوحة الصيدلية + رقم الطلب (نفس نمط _user_event_push)."""
    _user_event_push(pid, "medical", "/pharmacy.html", oid=oid)


def _user_event_push(uid, kind, target="/", oid=None, oid_kind=None):
    """إشعار عام آمن للمستخدم بعد حفظ الحدث؛ لا يحمل بيانات الطلب.

    oid اختياري (إضافة فقط): رقم الطلب يروح في data عشان التطبيق يفتح صفحة
    الطلب نفسها بدل الرئيسية. العنوان/النص ما بيتغيروش."""
    def run():
        try:
            time.sleep(0.25)
            c = db()
            try:
                if c.execute("SELECT 1 FROM push_subs WHERE user_id=?", (uid,)).fetchone() or fcm.has_tokens(c, uid):
                    _push_to_users(c, [uid], 3600, kind=kind, target=target, oid=oid, oid_kind=oid_kind)
            finally:
                c.close()
        except Exception as e:
            print("user event push failed:", e, file=sys.stderr)
    try: threading.Thread(target=run, daemon=True).start()
    except Exception: pass


def order_update_push(uid, oid=None):
    """تحديث حالة طلب توصيل للعميل. oid = رقم الطلب (التطبيق يفتح الطلب نفسه بدل الرئيسية)."""
    _user_event_push(uid, "order_update", "/", oid=oid, oid_kind="delivery")


def courier_order_push(uid, oid=None):
    """تحديث حالة طلب توصيل للمندوب (قاومة/إلغاء محل): kind="courier_order" مش "order_update" —
    التطبيق بيفرّق بينهم فيفتح شاشة المندوب، والويب على /courier.html، ورقم الطلب في oid."""
    _user_event_push(uid, "courier_order", "/courier.html", oid=oid, oid_kind="delivery")


def product_customer_push(uid):
    _user_event_push(uid, "product_update", "/")


def shop_customer_push(uid):
    _user_event_push(uid, "shop_update", "/")


def inquiry_push(uid):
    """إيقاظ الصيدلية خارجيًا عند استفسار دواء جديد في منطقتها."""
    def run():
        try:
            time.sleep(0.25)
            c = db()
            try:
                if c.execute("SELECT 1 FROM push_subs WHERE user_id=?", (uid,)).fetchone() or fcm.has_tokens(c, uid):
                    _push_to_users(c, [uid], 3600, kind="inquiry", target="/pharmacy.html")
            finally:
                c.close()
        except Exception as e:
            print("inquiry push failed:", e, file=sys.stderr)
    threading.Thread(target=run, daemon=True).start()
notif.push_hook = inquiry_push


def medical_push(uid, kind="rx.update", rx_id=None, inquiry_id=None):
    """Wake the user's devices for an unread medical notification. The payload carries the notification kind and the prescription NUMBER only
    (no medicine names, prices or customer details) so a tap opens that prescription instead of the notifications screen."""
    def run():
        try:
            time.sleep(0.25)  # allow the transaction that inserted the notification to commit before devices re-check counts
            c = db()
            try:
                if c.execute("SELECT 1 FROM push_subs WHERE user_id=?", (uid,)).fetchone() or fcm.has_tokens(c, uid):
                    # رد صيدلية على استفسار دواء (11 ديسمبر 2026): رقم الاستفسار + مسار مخصص عشان
                    # العميل يفتح الرد نفسه مش شاشة الإشعارات. مسار الروشتات تحت زي ما هو بالحرف.
                    if inquiry_id:
                        # نفس شكل بوش الروشتة للعميل: target محايد + oid/oid_kind، والتطبيق بيوجّه بالـoid_kind.
                        # ممنوع نبعت مسار فيه pharmacy هنا: فرع الصيدلية في التطبيق بيتفعّل بـdata.url قبل غيره.
                        _push_to_users(c, [uid], 3600, kind="medical", target="/", oid=int(inquiry_id), oid_kind="inquiry")
                        return
                    # نوع إشعار الروشتة يحدد صاحب الوجهة: عروض/اعتماد الصيدلية مقابل رد العميل.
                    target = ("/pharmacy.html#rx=%d" % int(rx_id)) if kind in ("rx.offer", "rx.approved", "rx.rejected") and rx_id else ("/pharmacy.html" if kind in ("rx.offer", "rx.approved", "rx.rejected") else "/")
                    # oid = رقم الروشتة + oid_kind='prescription': نفس شكل إشعارات الطلبات (oid/oid_kind) عشان التطبيق يفتح الروشتة نفسها.
                    # إضافة فقط: العملاء القديمة بتتجاهل المفاتيح اللي مش بتعرفها.
                    _push_to_users(c, [uid], 3600, kind="medical", target=target, oid=rx_id, oid_kind="prescription")
            finally: c.close()
        except Exception as e: print("medical push failed:", e, file=sys.stderr)
    threading.Thread(target=run, daemon=True).start()
rx.push_hook = medical_push


def chat_push(uid, oid=None):
    """Phase 4: wakes the recipient's devices for a new chat message. Data-less like the courier push: sw.js asks /api/push/state for the unread COUNT. Best effort, background thread."""
    def run():
        try:
            c = db()
            try:
                has_web = bool(c.execute("SELECT 1 FROM push_subs WHERE user_id=?", (uid,)).fetchone())
                has_native = fcm.has_tokens(c, uid)
                if has_web or has_native:
                    # oid = رقم المحادثة: التطبيق يفتح المحادثة نفسها (openThreadId) بدل قايمة المحادثات
                    _push_to_users(c, [uid], 3600, kind="chat", target="/market.html#/chats", oid=oid)
            finally:
                c.close()
        except Exception as e:
            print("chat push failed:", e, file=sys.stderr)
    threading.Thread(target=run, daemon=True).start()
chat.push_hook = chat_push
def product_order_push(uid):
    """م87: يوقظ أجهزة الصيدلية عند طلب منتجات جديد (بلا بيانات؛ sw.js يسأل /api/push/state عن العدد). best-effort في خيط خلفي."""
    def run():
        try:
            time.sleep(0.25)  # ليلتزم الـtrigger الذي كتب الإشعار قبل أن يعيد الجهاز عدّ الإشعارات
            c = db()
            try:
                if c.execute("SELECT 1 FROM push_subs WHERE user_id=?", (uid,)).fetchone() or fcm.has_tokens(c, uid): _push_to_users(c, [uid], 3600, kind="product")
            finally: c.close()
        except Exception as e: print("product order push failed:", e, file=sys.stderr)
    threading.Thread(target=run, daemon=True).start()
product_orders.push_hook = product_order_push
product_orders.customer_push_hook = product_customer_push

def shop_order_push(uid):
    """إشعار خارجي لمالك المحل عند وصول طلب عميل جديد؛ مستقل عن تنبيه المندوب."""
    def run():
        try:
            time.sleep(0.25)
            c = db()
            try:
                if c.execute("SELECT 1 FROM push_subs WHERE user_id=?", (uid,)).fetchone() or fcm.has_tokens(c, uid):
                    _push_to_users(c, [uid], 3600, kind="shop", target="/shop.html#o")
            finally:
                c.close()
        except Exception as e:
            print("shop order push failed:", e, file=sys.stderr)
    threading.Thread(target=run, daemon=True).start()
chat.UPLOADS = UP  # صور المحادثة تُحفظ في مجلد الرفع نفسه
exchange.UP = UP
def mutate(c, sql, args, table, row_id, col="id", msg_missing="غير موجود", msg_state="الحالة اتغيرت، حدّث الصفحة"):
    """UPDATE/DELETE إداري: صفر صفوف = 404 لو الصف مش موجود، و409 لو موجود بس حالته ما اسمحتش بالتغيير.

    قبل كده المسارات كانت بتخلط الحالتين (409 «الحالة اتغيرت» لصف مش موجود أصلًا، فالرسالة تضلّل)،
    أو بتكتب من غير ما تتأكد إن فيه صف اتغيّر فترد 200 على لا شيء. أي مسار كتابة إداري جديد يستخدم دي.
    """
    n = c.execute(sql, args).rowcount
    if n: return n
    if c.execute("SELECT 1 FROM %s WHERE %s=?" % (table, col), (row_id,)).fetchone(): raise E(409, msg_state)
    raise E(404, msg_missing)


def push_stop_order(oid):
    """Called right after an order is accepted / cancelled by the customer: wakes the repeat loop so it sends the final sweep immediately."""
    with _PUSH_LOCK: st = _PUSH_LOOPS.get(oid)
    if st: st["stop"] = True; st["evt"].set()
def expire_stuck_searches(c=None, oid=None):
    """طلب دليفري عدّت نافذة البحث بتاعته (search_timeout، 300 ثانية افتراضيًا) ولسه status='searching' ومحدش قبله
    -> إلغاء بحالة 'cancelled' + إشعار واضح للعميل + سطر في الـaudit. من غير أي DELETE، ومن غير أي لمس للأجرة أو التوزيع.

    الإلغاء مشروط بـstatus='searching' وcourier_id IS NULL في نفس الـUPDATE، فطلب اتقبل في نفس اللحظة مستحيل يتلغي.
    بيتنادى من تلات أماكن: (1) نهاية حلقة الإرسال المتكرر لما الوقت يخلص، (2) sweep دوري كل دقيقة كاحتياطي
    (لو الحلقة ماتت مع restart أو مفيش مناديب خالص)، (3) مرة عند الإقلاع بعد push_resume.
    c اختياري: لو متبعتش بيفتح اتصال بنفسه. بيرجع [(order_id, customer_id)] للطلبات اللي اتلغت."""
    own = c is None
    if own: c = db()
    done = []
    try:
        win = int(cfg(c, "search_timeout", 300)); now = int(time.time())
        started = "(CASE WHEN search_started_at>0 THEN search_started_at ELSE created_at END)"
        sql = ("SELECT id,customer_id,%s AS started FROM delivery_orders "
               "WHERE status='searching' AND courier_id IS NULL AND %s+?<=?" % (started, started))
        args = [win, now]
        if oid is not None: sql += " AND id=?"; args.append(oid)
        rows = c.execute(sql, tuple(args)).fetchall()
        for r in rows:
            if not c.execute("UPDATE delivery_orders SET status='cancelled',updated_at=? WHERE id=? AND status='searching' AND courier_id IS NULL", (now, r["id"])).rowcount:
                continue  # اتقبل/اتغير في نفس اللحظة: منلمسوش
            c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,NULL,'searching','cancelled',?)", (r["id"], now))
            # إشعار صريح بالسبب (غير إشعار تغيير الحالة العام اللي بيجي من الـtrigger)
            c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) "
                      "SELECT ?,?,?,?,?,?,?,? WHERE NOT EXISTS (SELECT 1 FROM notifications WHERE user_id=? AND kind=? AND ref_type='order' AND ref_id=?)",
                      (r["customer_id"], "order.no_courier", "محدش قبل طلب التوصيل",
                       "طلب #%d — انتهت مدة البحث بدون قبول من أي مندوب. تقدر تعيد الطلب في أي وقت." % r["id"],
                       "orders", "order", r["id"], now, r["customer_id"], "order.no_courier", r["id"]))
            audit(c, None, "order.search_expired", str(r["id"]), {"window": win, "waited": now - int(r["started"] or now)})
            done.append((r["id"], r["customer_id"]))
        c.commit()
    finally:
        if own: c.close()
    for _oid, _uid in done:  # بره المعاملة: إيقاف حلقة الإرسال + إيقاظ جهاز العميل (بلا بيانات)
        try: push_stop_order(_oid)
        except Exception: pass
        try: _user_event_push(_uid, "order_update", "/", oid=_oid, oid_kind="delivery")
        except Exception: pass
    return done


def search_expiry_worker(stop_event=None, interval=None, db_factory=None):
    """Sweep دوري: أي طلب دليفري عدّت نافذة بحثه ولسه searching بيتلغي (احتياطي مستقل عن حلقات الإرسال).
    الإلغاء نفسه idempotent (UPDATE مشروط بالحالة) فتشغيل أكتر من عملية على نفس القاعدة آمن."""
    stop_event = stop_event or threading.Event()
    interval = max(5, int(interval if interval is not None else os.environ.get("LAQINO_SEARCH_EXPIRY_SWEEP_SECONDS", "60")))
    db_factory = db_factory or db
    while not stop_event.is_set():
        try:
            _sc = db_factory()
            try:  # finally واحد حوالين الاتنين: الكنسة أو البرون لو رموا، الاتصال بيتقفل برضه
                n = len(expire_stuck_searches(_sc))
                try: notif.order_available_prune(_sc)  # إشعارات «طلب متاح» لطلبات مابقاش متاح تتشال في نفس الكنسة
                except Exception as e: print("available prune failed:", e, file=sys.stderr)
            finally: _sc.close()
            if n: print("search expiry sweep: %d order(s) cancelled (no courier accepted)" % n, flush=True)
        except Exception as e:
            print("search expiry sweep failed:", e, file=sys.stderr)
        if stop_event.wait(interval): break


def push_new_order(oid):
    def run():
        st = gen = None
        try:
            c = db()
            fcm.notify_admins(c, "admin_delivery", oid=oid, oid_kind="delivery")  # إشعار لوحة الإدارة: طلب دليفري جديد (قبل فحص المناديب، فالإدارة تعرف حتى لو مفيش مندوب متاح)
            # إشعار «طلب متاح» داخل التطبيق (مش push): نفس أهلية push_targets بلا شرط وجود جهاز، فيظهر في قايمة إشعارات المندوب.
            # best-effort: فشل الإشعار ما يوقفش الإرسال، والتكرار محروس بـNOT EXISTS لكل (مندوب، طلب).
            try: notif.order_available(c, oid, push_targets(c, oid, require_device=False))
            except Exception as e: print("available notification failed:", e, file=sys.stderr)
            targets = push_targets(c, oid)
            if not targets: c.close(); return  # nothing to send: avoid any DB write that could contend with request handlers
            ttl = int(cfg(c, "search_timeout", 300)); gap = float(cfg(c, "push_repeat_secs", 25))
            # كل إيقاظ لمندوب على طلب توصيل بيحمل رقم الطلب ونوعه في بيانات الإشعار،
            # فالتطبيق يفتح الطلب نفسه بدل تاب «متاح» العام. نفس النداء في الجولة الأولى
            # وفي جولات التكرار — مسار واحد مش نسختين.
            def wake(conn, uids, ttl_):
                return _push_to_users(conn, uids, ttl_, oid=oid, oid_kind="delivery")
            n = wake(c, targets, ttl)
            audit(c, None, "push.order", str(oid), {"sent": n}); c.commit(); c.close()
            if gap <= 0: return  # repeating switched off: behaves exactly like phase 10 (one wake-up push)
            gap = max(gap, PUSH_MIN_GAP)
            with _PUSH_LOCK:  # a retry-search while a loop is alive takes the loop over (the old one exits silently)
                st = _PUSH_LOOPS.get(oid)
                if st: st["gen"] += 1; st["evt"].set(); st["evt"] = threading.Event(); st["stop"] = False
                else: st = _PUSH_LOOPS[oid] = {"gen": 0, "notified": set(), "evt": threading.Event(), "stop": False}
                gen, evt = st["gen"], st["evt"]; st["notified"].update(targets)
            rounds = 0
            while rounds < PUSH_MAX_ROUNDS:
                evt.wait(gap)
                with _PUSH_LOCK: superseded = _PUSH_LOOPS.get(oid) is not st or st["gen"] != gen
                if superseded: return
                c = db()
                try:
                    o = c.execute("SELECT status,created_at,search_started_at FROM delivery_orders WHERE id=?", (oid,)).fetchone(); now = int(time.time()); win = int(cfg(c, "search_timeout", 300))
                    if not o: break
                    left = (o["search_started_at"] if o["search_started_at"] > 0 else o["created_at"]) + win - now
                    if o["status"] != "searching" or st["stop"]: break
                    if left <= 0:  # نافذة البحث خلصت ومحدش قبل: إلغاء بحالة + إشعار + تدقيق بدل ما يفضل searching للأبد
                        try: expire_stuck_searches(c, oid)
                        except Exception as e: print("search expiry (loop) failed:", e, file=sys.stderr)
                        break
                    # نداء أهلية واحد لكل جولة: بيرجّع (كل المؤهلين، المؤهلين اللي عندهم جهاز).
                    # الإشعار الداخلي «طلب متاح» بياخد الكل، والإيقاظ والـsweep بياخدوا اللي عندهم جهاز بس —
                    # عشان رقم swept في التدقيق يفضل يعني «مندوب اتبعتله إشعار فعلًا» مش «مندوب مؤهل».
                    tg_all, tg_dev = push_targets(c, oid, split=True)  # re-evaluated every round: a courier who went offline / rejected / ran out of balance is no longer woken
                    try: notif.order_available(c, oid, tg_all)  # الجولة قد توسّع للمناطق المجاورة: المندوب الجديد يشوف «طلب متاح» كمان
                    except Exception as e: print("available notification failed:", e, file=sys.stderr)
                    if tg_dev: wake(c, tg_dev, max(30, left)); st["notified"].update(tg_dev)
                finally: c.close()
                rounds += 1
            c = db()
            try:
                n = _push_to_users(c, sorted(st["notified"]), 60, native=False); audit(c, None, "push.stop", str(oid), {"rounds": rounds, "swept": n}); c.commit()
            finally: c.close()
        except Exception as e: print("PUSH ERR", e, file=sys.stderr)
        finally:
            if st is not None:
                with _PUSH_LOCK:
                    if _PUSH_LOOPS.get(oid) is st and st["gen"] == gen: del _PUSH_LOOPS[oid]
    threading.Thread(target=run, daemon=True).start()
bulk_import.norm_ar, bulk_import.audit = norm_ar, audit  # حقن تطبيع الاسم وسجل التدقيق (المرحلة 23)
# ---- WhatsApp reverse verification: the CUSTOMER sends a message containing a one-time code to Laqino's WhatsApp number; the sender's number (authenticated by WhatsApp) proves ownership. Free: no outbound messages.
WA_CODE_TTL, WA_DONE_TTL, WA_MAX_TRIES = 600, 1800, 5  # code valid 10 min; a verified phone may register/reset within 30 min
def wa_required(): return os.environ.get("LAQINO_WA_VERIFY", "1") == "1"  # ON by default (owner decision #1); dev/tests opt out with LAQINO_WA_VERIFY=0 (run_tests.sh and the CI workflows do)
WA_CODE_CANDIDATES = 5  # سقف مرشحات الكود في رسالة واحدة: كل مرشح يكلّف PBKDF2 كاملًا لكل صف معلق (حماية من استنزاف المعالج)
def wa_ingest(c, wa_from, text):
    """An incoming WhatsApp text from `wa_from`: marks matching pending verifications of THAT sender's number as verified. Returns True if something was verified."""
    ph = wa_to_local(wa_from); codes = list(dict.fromkeys(wa_codes(text)))[:WA_CODE_CANDIDATES]
    if not ph or not codes: return False
    now = int(time.time()); hit = False
    for r in c.execute("SELECT purpose,code,salt FROM phone_verifications WHERE phone=? AND verified_at IS NULL AND expires>? AND attempts<?", (ph, now, WA_MAX_TRIES)).fetchall():
        matched = next((x for x in codes if hmac.compare_digest(_wa_stored(x, r["salt"]), r["code"])), None)
        if matched is not None:
            if c.execute("UPDATE phone_verifications SET verified_at=? WHERE phone=? AND purpose=? AND verified_at IS NULL", (now, ph, r["purpose"])).rowcount: hit = True; audit(c, None, "phone.verified", ph, {"purpose": r["purpose"], "via": "whatsapp"})
        else: c.execute("UPDATE phone_verifications SET attempts=attempts+1 WHERE phone=? AND purpose=?", (ph, r["purpose"]))
    c.commit(); return hit
def wa_ingest_manual(c, ph, purpose, code):
    r = c.execute("SELECT code,salt FROM phone_verifications WHERE phone=? AND purpose=? AND verified_at IS NULL AND expires>? AND attempts<?", (ph, purpose, int(time.time()), WA_MAX_TRIES)).fetchone()
    if not r: return False
    if not hmac.compare_digest(_wa_stored(code, r["salt"]), r["code"]): c.execute("UPDATE phone_verifications SET attempts=attempts+1 WHERE phone=? AND purpose=?", (ph, purpose)); c.commit(); return False
    return bool(c.execute("UPDATE phone_verifications SET verified_at=? WHERE phone=? AND purpose=? AND verified_at IS NULL", (int(time.time()), ph, purpose)).rowcount)
def wa_is_verified(c, ph, purpose): return bool(c.execute("SELECT 1 FROM phone_verifications WHERE phone=? AND purpose=? AND verified_at>?", (ph, purpose, int(time.time()) - WA_DONE_TTL)).fetchone())
# Content-Security-Policy: pages use inline scripts/handlers, so script-src keeps 'unsafe-inline'; the policy still blocks
# foreign script hosts, plugins, base-tag hijack, cross-site form posts, framing and any request leaving our own origin.
CSP = ("default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; "
       "font-src 'self' https://fonts.gstatic.com; img-src 'self' data: blob:; connect-src 'self'; object-src 'none'; "
       "base-uri 'self'; form-action 'self'; frame-ancestors 'none'")
LEGAL_PAGES = {"/privacy": "privacy.html", "/terms": "terms.html", "/delete-account": "delete-account.html", "/contact": "contact.html",
               # نفس الصفحات بامتداد .html (روابط register والفوتر): كانت بتتقدم كملف ساكن من غير استبدال،
               # فالمستخدم كان بيشوف {{UPDATED}} و{{CONTACT_NAME}} على صفحة قانونية (١٢ ديسمبر ٢٠٢٦).
               "/privacy.html": "privacy.html", "/terms.html": "terms.html",
               "/delete-account.html": "delete-account.html", "/contact.html": "contact.html"}
# تاريخ «آخر تحديث»: مصدره وسم <!-- updated: YYYY-MM-DD --> جوه الصفحة نفسها، مش نص ثابت في الكود،
# فمستحيل يتفرّق عن نص الصفحة. لو الوسم مش موجود بنرجع لتاريخ تعديل الملف على القرص.
LEGAL_UPDATED_RE = re.compile(r"<!--\s*updated:\s*(\d{4})-(\d{2})-(\d{2})\s*-->")
AR_MONTHS = ("يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر")
# اسم منفصل عن AR_DIGITS المستورد من core/helpers (اللي بيحوّل العربي لإنجليزي) — ده الاتجاه العكسي للعرض بس.
AR_DIGITS_OUT = str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩")
_LEGAL_UPDATED = {}
def ar_date(d, mo, y): return "%s %s %s" % (str(d).translate(AR_DIGITS_OUT), AR_MONTHS[mo - 1], str(y).translate(AR_DIGITS_OUT))
def legal_updated_parts(fname):
    """(سنة، شهر، يوم) آخر تحديث لصفحة قانونية: من وسم <!-- updated: YYYY-MM-DD --> جوه الملف، وإلا من تاريخ تعديل الملف.
    الكاش مفتاحه (الملف، وقت التعديل) عشان ما نقراش الملف كل طلب وما نعرضش تاريخ قديم بعد تعديل."""
    path = os.path.join(ROOT, fname)
    try: stamp = os.path.getmtime(path)
    except OSError: return None
    key = (fname, stamp)
    if key in _LEGAL_UPDATED: return _LEGAL_UPDATED[key]
    out = None
    try:
        m = LEGAL_UPDATED_RE.search(open(path, encoding="utf-8").read())
        if m and 1 <= int(m.group(2)) <= 12: out = (int(m.group(1)), int(m.group(2)), int(m.group(3)))
    except OSError: pass
    if not out:
        t = time.localtime(stamp); out = (t.tm_year, t.tm_mon, t.tm_mday)
    _LEGAL_UPDATED[key] = out
    return out
def legal_updated(fname):
    """تاريخ آخر تحديث بالعربي (زي ما بيتعرض في الصفحة)."""
    y, mo, d = legal_updated_parts(fname) or (0, 0, 0)
    return ar_date(d, mo, y) if y else ""
def legal_updated_iso(fname):
    """نفس التاريخ بشكل ISO (YYYY-MM-DD) عشان الواجهة الإنجليزية تعرضه بالإنجليزي بدون أسماء شهور عربية في الكود."""
    y, mo, d = legal_updated_parts(fname) or (0, 0, 0)
    return "%04d-%02d-%02d" % (y, mo, d) if y else ""
def LEGAL_VARS(page="privacy.html"):
    digits = re.sub(r"\D", "", WA_NUMBER)
    national = digits[2:] if digits.startswith("20") and len(digits) == 12 else digits.lstrip("0")
    display = "+20 " + (national[:2] + " " + national[2:6] + " " + national[6:] if len(national) == 10 else national)
    return {"CONTACT_NAME": os.environ.get("LAQINO_CONTACT_NAME", "Laqino"), "SUPPORT_EMAIL": os.environ.get("LAQINO_SUPPORT_EMAIL", "Laqino100@gmail.com"), "SUPPORT_WA": WA_NUMBER, "SUPPORT_WA_LINK": "20" + national, "SUPPORT_WA_INTL": display, "UPDATED": legal_updated(page), "UPDATED_ISO": legal_updated_iso(page)}
def _en_name(v):
    """اسم إنجليزي اختياري (nullable) للكيانات: null أو فاضي = مفيش اسم إنجليزي، وإلا نص مشذّب بحد 60 حرفًا.
    ما يمسش الاسم العربي؛ التطبيق بيقع على العربي لو مفيش إنجليزي."""
    if v is None: return None
    t = re.sub(r"\s+", " ", str(v)).strip()
    if not t: return None
    if len(t) > 60: raise E(400, "الاسم الإنجليزي: 60 حرفًا كحد أقصى")
    return t


ACCESS_LOG = os.environ.get("LAQINO_ACCESS_LOG", "0") == "1"
REQUEST_LOG = os.environ.get("LAQINO_REQUEST_LOG", "1") == "1"  # سطر لوج لكل طلب: المسار بلا query + كود الحالة + المدة بالمللي — مقفول بـ LAQINO_REQUEST_LOG=0
def _errlog_write(row):
    """كتابة صف واحد في سجل الأخطاء باتصال مستقل — تُنادى بعد قفل اتصال الطلب فقط."""
    ec = db()
    try:
        errorlog.record(ec, "server", **row); ec.commit()
    finally: ec.close()


def _errlog_defer(handler, row):
    """تأجيل الكتابة لآخر الطلب: الكتابة على اتصال تاني وقت ما اتصال الطلب ماسك قفل الكتابة
    بتستنى 10 ثواني (deadlock) — حصل فعلًا مع 404 بعد UPDATE بصفر صفوف. بنكتب بعد c.close()."""
    pending = getattr(handler, "_errlog_pending", None)
    if pending is None: _errlog_write(row)  # رد خارج route (بلا اتصال مفتوح) — كتابة مباشرة
    else: pending.append(row)


def _errlog_flush(handler):
    rows = getattr(handler, "_errlog_pending", None)
    handler._errlog_pending = None
    for row in (rows or ()):
        try: _errlog_write(row)
        except Exception as _e: print("ERRLOG", _e, file=sys.stderr)  # best effort: ما يكسرش الرد


def _client_kind(handler, att=None):
    """محاولة الدخول جاية من التطبيق ولا من الويب (10 ديسمبر 2026): هيدر صريح لو التطبيق بعته،
    وإلا User-Agent (عملاء Dart/Flutter بيبعتوا Dart/…). الإصدار من X-App-Version أو من جسم الطلب."""
    hd = getattr(handler, "headers", None) or {}
    c = str(hd.get("X-Client") or "").strip().lower()
    if c in ("app", "android", "ios", "flutter", "dart"): kind = "app"
    elif c in ("web", "browser"): kind = "web"
    else:
        ua = str(hd.get("User-Agent") or "")
        kind = "app" if "Dart" in ua else ("web" if "Mozilla" in ua else "other")
    ver = str(hd.get("X-App-Version") or "").strip() or ((att or {}).get("app_version") or None)
    return kind, ver


def _log_event(event, **kw):
    """سطر حدث واحد (دخول فاشل / قفل محاولات / تحديد معدّل) على stdout.
    مفتاح الحدث هو معرّف الحساب (users.id) — ممنوع كلمة المرور أو رقم الهاتف الكامل في أي سطر."""
    try:
        parts = " ".join("%s=%s" % (k, v) for k, v in kw.items() if v is not None)
        print("%s EVENT %s %s" % (time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime()), event, parts), flush=True)
    except Exception:
        pass


def _acct_id(c, phone):
    """معرّف الحساب لسطر اللوج: users.id لو الرقم مسجّل، وإلا '-'. قراءة بس، وأي عطل بيرجع '-'."""
    try:
        r = c.execute("SELECT id FROM users WHERE phone=?", (str(phone or ""),)).fetchone()
        return r["id"] if r else "-"
    except Exception:
        return "-"


def _errlog_response(handler, code, obj):
    """سجل الأخطاء: كل رد 4xx على مسار API يتسجل بكوده ومساره — نقطة واحدة تغطي كل الرفض
    (سواء جه من E أو من وحدة بترجع (status, obj)). 5xx بيتسجل في معالج الاستثناء مع الـstack.
    best effort تمامًا: أي عطل في التسجيل ما يغيّرش الرد ولا يوقفه."""
    try:
        if not (400 <= int(code) < 500): return
        if not str(getattr(handler, "path", "") or "").startswith("/api/"): return
        body = obj if isinstance(obj, dict) else {}
        path = str(handler.path).split("?")[0]
        code_ = str(body.get("code") or err_code(code))
        ent = catalog_entry(code_) or (int(code), None, "error")
        # محاولة دخول فاشلة أو مقفولة: السجل بياخد معرّف الحساب مقنّع + مصدر المحاولة (10 ديسمبر 2026)
        att = getattr(handler, "_login_attempt", None)
        if att is not None: handler._login_attempt = None  # ما يتسرّبش لطلب تالي على نفس الاتصال
        acct = errorlog.acct_mask(att.get("phone")) if att else None
        acct_h = errorlog.acct_hash(att.get("phone")) if att else None
        client, appv = _client_kind(handler, att) if att else (None, None)
        lock = json.dumps({"lock_reason": att.get("reason") or "unknown"}, ensure_ascii=False) if (att and att.get("locked")) else None
        _errlog_defer(handler, dict(path=path, endpoint=path, kind="http", code=code_, http_status=int(code),
                                    method=getattr(handler, "command", None), message=(ent[1] or body.get("error") or body.get("message")),
                                    severity=ent[2], user_id=getattr(handler, "_uid", None), role=getattr(handler, "_role", None),
                                    region_id=getattr(handler, "_region", None),
                                    request_id=(handler.headers.get("Idempotency-Key") if getattr(handler, "headers", None) else None),
                                    acct=acct, acct_hash=acct_h, client=client, app_version=appv, payload=lock))
    except Exception as _e:  # best effort: الرد ما يتأثرش، بس العطل يبان في اللوج مش يتخفي
        print("ERRLOG", _e, file=sys.stderr)


class H(BaseHTTPRequestHandler):
    server_version, sys_version = "Laqino", ""  # do not advertise the Python/BaseHTTP version in the Server header
    timeout = 30  # seconds: an idle/slow-loris connection is dropped instead of holding a thread forever
    def send(self, code, obj, ctype="application/json", raw=None, extra=None):
        self._status = int(code)  # كود الحالة في سطر اللوج
        if raw is None and isinstance(obj, (dict, list)): obj = name_en.localize(obj, ar_first=prefs.wants_ar(self.headers))  # الاسم المترجَم: name = name_en وإلا name_ar (name_en يظهر فقط إن حمله الصف)؛ وX-Lang: ar بيقدّم العربي
        if raw is None and isinstance(obj, dict) and code >= 400 and "code" not in obj and any(isinstance(obj.get(k), str) for k in ("error", "message", "msg")):
            obj = {**obj, "code": err_code(code)}  # كل رد خطأ بيحمل كودًا ثابتًا (رسالة عربية كما هي)
        if raw is None and isinstance(obj, dict) and prefs.wants_en(self.headers):  # X-Lang: en -> رسائل النجاح/الخطأ بالإنجليزي
            for k in ("error", "message", "msg"):
                if isinstance(obj.get(k), str): obj = {**obj, k: prefs.tr(obj[k], "en")}
        _errlog_response(self, code, obj)  # سجل الأخطاء: كل 4xx على /api يتسجل (رسالة عربية من الكتالوج)
        b = raw if raw is not None else json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code); self.send_header("Content-Type", ctype + ("; charset=utf-8" if "json" in ctype or "text" in ctype else ""))
        self.send_header("Content-Length", str(len(b))); self.send_header("X-Content-Type-Options", "nosniff"); self.send_header("X-Frame-Options", "DENY"); self.send_header("Referrer-Policy", "same-origin")
        self.send_header("Content-Security-Policy", CSP)
        if extra:
            for k, v in extra.items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(b)
        _a = getattr(self, "_aud", None)
        if _a and code < 400 and _a[1] not in ("GET", "HEAD"):  # سجل عام لتعديلات الأدمن/الستاف (إضافة للتسجيل المتخصص)
            try:
                _c = db()
                try: staffperms.log_action(_c, _a[0], _a[1], _a[2], code, getattr(self, "_aud_body", None))
                finally: _c.close()
            except Exception: pass
            self._aud = None
        if ACCESS_LOG:  # لوج وصول اختياري (LAQINO_ACCESS_LOG=1): مسار + IP + UA + user id، بلا body ولا توكن
            try:
                ua = re.sub(r"\s+", " ", str(self.headers.get("User-Agent") or ""))[:120]
                print("access %d %s %s %s uid=%s ua=%s" % (int(time.time()), self.command, (self.real_ip() or "-"), self.path.split("?")[0][:200], getattr(self, "_log_uid", None) or "-", ua), flush=True)
            except Exception: pass
        self.log_message()  # سطر الطلب: مسار + كود الحالة + المدة (مرة واحدة لكل طلب)
    def real_ip(self):
        """Client address. X-Forwarded-For is honoured only when the TCP peer is a local/private proxy (Caddy).
        Returns None for a direct loopback connection (local dev/tests): there is no remote client to limit."""
        peer = self.client_address[0]
        try: pip = ipaddress.ip_address(peer)
        except ValueError: return peer
        if not (pip.is_loopback or pip.is_private): return peer
        xff = (self.headers.get("X-Forwarded-For") or "").split(",")[-1].strip()
        try: return str(ipaddress.ip_address(xff)) if xff else (None if pip.is_loopback else peer)
        except ValueError: return peer
    def lip(self):
        """IP used in throttle keys: the real client behind the proxy (XFF from a private peer only), else the TCP peer (local dev/tests)."""
        return self.real_ip() or self.client_address[0]
    def body(self, lim=100_000):
        try: n = int(self.headers.get("Content-Length") or 0)
        except ValueError: raise E(400, "بيانات غير صالحة")
        if n < 0: raise E(400, "بيانات غير صالحة")
        if n > lim: raise E(413, "الطلب كبير جدًا")
        try: d = json.loads(self.rfile.read(n) or b"{}")
        except Exception: raise E(400, "بيانات غير صالحة")
        self._aud_body = d
        if not isinstance(d, dict): raise E(400, "بيانات غير صالحة")  # قائمة/نص/null كانت تسبب خطأ 500 داخل المسارات
        return d
    def user(self, c):
        tok = (self.headers.get("Authorization") or "").removeprefix("Bearer ")
        if not tok: self._log_uid = None; return None
        r = c.execute("SELECT u.* FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token_hash=? AND s.expires>?", (hashlib.sha256(tok.encode()).hexdigest(), int(time.time()))).fetchone()
        self._log_uid = r["id"] if r else None  # معرّف المستخدم في لوج الوصول (لو مفعّل)
        if r and r["status"] != "active": raise E(403, "حسابك موقوف، تواصل مع الدعم", "account_suspended")  # الإيقاف يمنع أي استخدام للتوكنات القائمة
        return r
    def need(self, u, *roles):
        if not u: raise E(401, "سجّل الدخول أولًا")
        if roles and u["role"] not in roles: raise E(403, "ليس لديك صلاحية")
        return u
    def read_image(self):
        d = self.body(6_000_000); self.last_body = d  # last_body: يقرأ منه chat.py حقل text المرافق للصورة (الجسم يُقرأ مرة واحدة)
        try: raw = base64.b64decode(str(d.get("data", "")), validate=True)
        except Exception: raise E(400, "ملف غير صالح")
        mime = "image/jpeg" if raw[:3] == b"\xff\xd8\xff" else "image/png" if raw[:4] == b"\x89PNG" else None
        if not mime: raise E(400, "الصيغة المدعومة: JPG أو PNG")
        if len(raw) > 4_000_000: raise E(413, "الصورة كبيرة (الحد 4 ميجابايت)")
        try: raw = strip_image_metadata(raw)
        except ValueError: raise E(400, "الصورة تالفة أو غير مدعومة، جرّب صورة أخرى")
        return raw, mime
    def route(self, method):
        self._t0 = time.monotonic(); self._logged = False; self._status = None  # قياس مدة الطلب في سطر اللوج
        p = urlparse(self.path); q = parse_qs(p.query); path = p.path
        if not path.startswith("/api/"):
            share_match = re.fullmatch(r"/share/listing/([0-9]+)", path)
            if method == "GET" and share_match:
                listing_id = int(share_match[1])
                c = db()
                try:
                    listing = c.execute(
                        "SELECT id,title,title_en,description,price,status,category_id FROM listings WHERE id=?",
                        (listing_id,)
                    ).fetchone()
                    if not listing or listing["status"] != "approved" or not market.is_visible_category(c, listing["category_id"]):
                        return self.send(404, {"error": "غير موجود"})
                    image_ids = market.images_for(c, [listing_id]).get(listing_id, [])
                    image_url = ("https://laqino.tech/api/listings/%d/images/%d" % (listing_id, image_ids[0])) if image_ids else "https://laqino.tech/assets/icon-512.png"
                    title = html_lib.escape(str(listing["title"] or "إعلان على سوق لاقينو"), quote=True)
                    raw_description = " ".join(str(listing["description"] or "").split())[:220]
                    if listing["price"] is None:
                        price_text = "السعر: تواصل مع البائع"
                    else:
                        amount = float(listing["price"])
                        amount_text = (format(amount, ",.2f").rstrip("0").rstrip(".") if amount % 1 else format(amount, ",.0f"))
                        price_text = "السعر: " + amount_text + " جنيه"
                    description = html_lib.escape(price_text + ((" | " + raw_description) if raw_description else ""), quote=True)
                    canonical = "https://laqino.tech/share/listing/%d" % listing_id
                    listing_url = "/market.html#/l/%d" % listing_id
                    page = """<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>%s — سوق لاقينو</title><meta name="description" content="%s"><link rel="canonical" href="%s">
<meta property="og:type" content="product"><meta property="og:site_name" content="سوق لاقينو">
<meta property="og:title" content="%s"><meta property="og:description" content="%s">
<meta property="og:url" content="%s"><meta property="og:image" content="%s"><meta property="og:image:alt" content="%s">
<meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="%s"><meta name="twitter:description" content="%s"><meta name="twitter:image" content="%s">
<style>body{margin:0;padding:24px;font-family:system-ui,Tahoma,sans-serif;background:#f4f6fb;color:#16213a;text-align:center}.wrap{max-width:620px;margin:6vh auto;background:#fff;border:1px solid #dce4f2;border-radius:20px;padding:20px;box-shadow:0 12px 32px #0f2a5c12}img{display:block;width:100%%;max-height:420px;object-fit:contain;border-radius:14px;background:#f0f3f8}h1{font-size:22px;line-height:1.5}p{line-height:1.8;color:#4c5870}.price{font-size:20px;font-weight:800;color:#0f2a5c}a{display:inline-flex;align-items:center;justify-content:center;min-height:48px;padding:0 22px;border-radius:12px;background:#f28c1b;color:#fff;text-decoration:none;font-weight:800}</style></head>
<body><main class="wrap">%s<h1>%s</h1><p class="price">%s</p><p>%s</p><a href="%s">عرض الإعلان على سوق لاقينو</a></main></body></html>""" % (
                        title, description, canonical, title, description, canonical, image_url, title,
                        title, description, image_url,
                        ('<img src="%s" alt="%s">' % (image_url, title)) if image_ids else "",
                        title, price_text, html_lib.escape(raw_description, quote=True), listing_url
                    )
                    return self.send(200, None, "text/html", page.encode("utf-8"), {"Cache-Control": "public, max-age=300"})
                except Exception as e:
                    print("SHARE PAGE ERR", e, file=sys.stderr)
                    return self.send(500, {"error": "تعذّر تجهيز معاينة الإعلان"})
                finally:
                    c.close()
            if method == "GET" and path in ("/download", "/download/"):
                # تنزيل التطبيق: ملف محلي على السيرفر إن وُجد (LAQINO_APK_PATH أو static/laqino.apk)،
                # وإلا تحويل مباشر لمكان الإصدار. قبل كده كان الملف بيتسحب من GitHub جوه معالج الطلب
                # بمهلة ٦٠ ثانية، فكل زائر بيحتجز خيط سيرفر كامل طول التنزيل (قايمة نقاط التعليق 10 ديسمبر 2026).
                asset_url = "https://github.com/Tarek2024/Laqino/releases/download/android-latest/laqino.apk"
                local_apk = os.environ.get("LAQINO_APK_PATH") or os.path.join(ROOT, "static", "laqino.apk")
                if os.path.isfile(local_apk):
                    try:
                        size = os.path.getsize(local_apk)
                        self.send_response(200)
                        self.send_header("Content-Type", "application/vnd.android.package-archive")
                        self.send_header("Content-Length", str(size))
                        self.send_header("Content-Disposition", 'attachment; filename="laqino.apk"')
                        self.send_header("Cache-Control", "public, max-age=300")
                        self.send_header("X-Content-Type-Options", "nosniff")
                        self.send_header("X-Frame-Options", "DENY")
                        self.send_header("Referrer-Policy", "same-origin")
                        self.send_header("Content-Security-Policy", CSP)
                        self.end_headers()
                        with open(local_apk, "rb") as fh:
                            while True:
                                chunk = fh.read(256 * 1024)
                                if not chunk:
                                    break
                                self.wfile.write(chunk)
                    except (BrokenPipeError, ConnectionResetError, OSError) as exc:
                        print("APK download client disconnected:", repr(exc), file=sys.stderr)
                    return
                # مفيش ملف محلي: البروكسي بيسحب الملف من مكان الإصدار ويسلّمه للزائر مباشرة.
                # قرار ١١ ديسمبر 2026: التحويل 302 لمكان الاستضافة اتشال — /download يفضل بروكسي
                # زي ما كان، والزائر مش بيشوف GitHub. لو السحب فشل، خطأ واضح 503 مش تحويل.
                try:
                    upstream = urlopen(asset_url, timeout=60)
                except (HTTPError, URLError, TimeoutError, OSError) as exc:
                    print("APK download proxy failed:", repr(exc), file=sys.stderr)
                    return self.send(503, {"error": "تعذّر تحميل التطبيق حاليًا، حاول مرة أخرى لاحقًا"})
                with upstream:
                    if getattr(upstream, "status", 200) != 200:
                        return self.send(503, {"error": "ملف التطبيق غير متاح حاليًا، حاول مرة أخرى لاحقًا"})
                    length = upstream.headers.get("Content-Length")
                    self.send_response(200)
                    self.send_header("Content-Type", "application/vnd.android.package-archive")
                    if length and length.isdigit():
                        self.send_header("Content-Length", length)
                    self.send_header("Content-Disposition", 'attachment; filename="laqino.apk"')
                    self.send_header("Cache-Control", "no-store")
                    self.send_header("X-Content-Type-Options", "nosniff")
                    self.send_header("X-Frame-Options", "DENY")
                    self.send_header("Referrer-Policy", "same-origin")
                    self.send_header("Content-Security-Policy", CSP)
                    self.end_headers()
                    try:
                        while True:
                            chunk = upstream.read(64 * 1024)
                            if not chunk:
                                break
                            self.wfile.write(chunk)
                    except (BrokenPipeError, ConnectionResetError, OSError) as exc:
                        print("APK download client disconnected:", repr(exc), file=sys.stderr)
                    return
            if path == "/healthz":
                try: c = db(); c.execute("SELECT 1").fetchone(); c.close()
                except sqlite3.Error: return self.send(503, {"ok": False})
                return self.send(200, {"ok": True})
            if path == "/health":
                # صحّة العملية: uptime وهوية الإقلاع وعدّاد التشغيل — تكشف إعادة تشغيل العملية من غيره
                # قفل أمني (١٢ ديسمبر ٢٠٢٦): التفاصيل دي مكشوفة للعام كانت (boot_id/uptime/pid) — بقت للأدمن بس.
                # /healthz فوق بيفضل مفتوح كفحص حياة بسيط ({ok:true}) للنشر والمراقبة.
                db_ok = True
                _u = None
                try:
                    c = db()
                    c.execute("SELECT 1").fetchone()
                    _u = self.user(c)
                    c.close()
                except sqlite3.Error:
                    db_ok = False
                if not _u or _u["role"] != "admin":
                    return self.send(401, {"error": "سجّل الدخول أولًا"})
                try:
                    boot_count = int(open(os.path.join(DATA_DIR, "boot_count"), encoding="utf-8").read().strip())
                except (OSError, ValueError):
                    boot_count = None
                return self.send(
                    200 if db_ok else 503,
                    {
                        "ok": db_ok,
                        "boot_id": BOOT_ID,
                        "boot_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(BOOT_AT)),
                        "uptime_s": int(time.time() - BOOT_AT),
                        "pid": os.getpid(),
                        "boot_count": boot_count,
                    },
                )
            if path in LEGAL_PAGES:  # صفحات قانونية عامة (Google Play): تُقدَّم بدون تسجيل دخول مع استبدال اسم/إيميل التواصل من الإعدادات
                try: html = open(os.path.join(ROOT, LEGAL_PAGES[path]), encoding="utf-8").read()
                except OSError: return self.send(404, {"error": "غير موجود"})
                for k, v in LEGAL_VARS(LEGAL_PAGES[path]).items(): html = html.replace("{{" + k + "}}", v.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))
                return self.send(200, None, "text/html", html.encode("utf-8"), {"Cache-Control": "no-cache"})
            f = os.path.realpath(os.path.join(ROOT, "index.html" if path == "/" else path.lstrip("/")))
            if os.path.commonpath([f, ROOT]) != ROOT or not os.path.isfile(f): return self.send(404, {"error": "غير موجود"})
            # the service worker and the html shell must always revalidate so updates reach installed apps; assets may be cached briefly
            cc = "no-cache" if f.endswith((".js", ".html", ".css", ".webmanifest")) else "public, max-age=3600"
            return self.send(200, None, MIME.get(os.path.splitext(f)[1]) or mimetypes.guess_type(f)[0] or "application/octet-stream", open(f, "rb").read(), {"Cache-Control": cc})
        c = db(); self._errlog_pending = []  # صفوف سجل الأخطاء بتتكتب بعد c.close() (تجنّب انتظار قفل الكتابة)
        self._login_attempt = None  # معرّف محاولة الدخول الفاشلة (للسجل بس) — بيتصفّر مع كل طلب
        try:
            u = self.user(c); _u0 = u
            self._uid = (u["id"] if u else None); self._role = (u["role"] if u else None); self._region = (u["region_id"] if u else None)  # سجل الأخطاء: مين ضرب الفشل
            u = staffperms.apply(c, u, method, path, E); self._aud = (_u0, method, path); self._aud_body = None  # فتح/قفل تبويب لموظف معيّن (بدون صف = بلا تغيير)
            if staffperms.handle(self, c, u, method, path, q, E, audit) is not False: return
            if push_broadcast.handle(self, c, u, method, path, q): return  # «إشعار عرض»: مسارات البث الإداري + صورة الإشعار العامة
            if client_extras.handle(self, c, u, method, path, q): return  # إضافات تطبيق Flutter (مخزون/موقع مندوب/حجز روشتة): مسارات جديدة فقط
            if notif.handle(self, c, u, method, path, q): return
            if gsearch.handle(self, c, u, method, path, q): return
            if product_orders.handle(self, c, u, method, path, q): return  # م87: قبل products.handle لأنه يردّ 404 على أي مسار تحت /api/medical/pharmacies/
            if products.handle(self, c, u, method, path, q): return
            if provider_delivery.handle(self, c, u, method, path, q): return
            if shop_bulk_import.handle(self, c, u, method, path, q): return
            if shops.handle(self, c, u, method, path, q): return
            if shop_delivery.handle(self, c, u, method, path, q): return
            if cart.handle(self, c, u, method, path, q): return  # السلة متعددة المحلات (/api/cart*)
            if shop_delivery_stats.handle(self, c, u, method, path, q): return  # م79: إحصائيات دليفري المحلات (GET فقط)
            if exchange.handle(self, c, u, method, path, q): return
            if rx.handle(self, c, u, method, path, q): return
            if chat.handle(self, c, u, method, path, q): return
            if overview.handle(self, c, u, method, path, q): return
            if fcm.handle(self, c, u, method, path, q): return
            if lsocial.handle(self, c, u, method, path, q): return
            if bulk_import.handle(self, c, u, method, path, q): return
            if domains.regions.handle(self, c, u, method, path, q): return
            if domains.features.handle(self, c, u, method, path, q): return
            if _community_handle(self, c, u, method, path, q): return  # «الدايرة» (/api/community/* و /api/admin/community/*)
            if method == "POST" and path == "/api/verify/start":  # customer asks for a code to send to Laqino's WhatsApp
                d = self.body(); ph, purpose = str(d.get("phone", "")), str(d.get("purpose", "register"))
                if not PHONE.match(ph) or purpose not in ("register", "reset"): raise E(400, "رقم الهاتف غير صحيح")
                rip = self.real_ip(); ks = ["wav|" + ph] + (["wav|ip|" + rip] if rip is not None else [])
                if throttled(c, ks[0], 5, 3600) or (len(ks) > 1 and throttled(c, ks[1], 20, 3600)):
                    _log_event("rate_limit", scope="verify", account=_acct_id(c, ph))
                    raise E(429, "محاولات كثيرة، حاول لاحقًا")
                if purpose == "register" and c.execute("SELECT 1 FROM users WHERE phone=?", (ph,)).fetchone(): raise E(409, "الرقم مسجّل بالفعل")
                for k in ks: note_fail(c, k)
                code = "%06d" % secrets.randbelow(10 ** 6); now = int(time.time())  # reset: identical answer whether or not the phone has an account (no enumeration)
                sl = secrets.token_hex(16)  # P0: only the PBKDF2 hash of the code reaches the database; the code itself is returned to the user once and never stored
                c.execute("INSERT INTO phone_verifications(phone,purpose,code,salt,expires,attempts,verified_at,created_at) VALUES(?,?,?,?,?,0,NULL,?) ON CONFLICT(phone,purpose) DO UPDATE SET code=excluded.code,salt=excluded.salt,expires=excluded.expires,attempts=0,verified_at=NULL,created_at=excluded.created_at", (ph, purpose, hp(code, sl), sl, now + WA_CODE_TTL, now)); c.commit()
                return self.send(200, {"code": code, "wa_number": WA_NUMBER, "wa_link": wa_link(code), "expires_in": WA_CODE_TTL})
            if method == "POST" and path == "/api/verify/status":
                d = self.body(); ph, purpose = str(d.get("phone", "")), str(d.get("purpose", "register"))
                if not PHONE.match(ph) or purpose not in ("register", "reset"): raise E(400, "رقم الهاتف غير صحيح")
                return self.send(200, {"verified": wa_is_verified(c, ph, purpose)})
            if method == "GET" and path == "/api/wa/webhook":  # Meta Cloud API subscription handshake
                tok = os.environ.get("LAQINO_WA_VERIFY_TOKEN", "")
                if tok and q.get("hub.mode", [""])[0] == "subscribe" and hmac.compare_digest(q.get("hub.verify_token", [""])[0], tok): return self.send(200, None, "text/plain", q.get("hub.challenge", [""])[0].encode())
                raise E(403, "مرفوض")
            if method == "POST" and path == "/api/wa/webhook":  # incoming WhatsApp messages (Meta Cloud API); HMAC-signed with the app secret
                try: n = int(self.headers.get("Content-Length") or 0)
                except ValueError: raise E(400, "بيانات غير صالحة")
                if n < 0 or n > 1_000_000: raise E(413, "الطلب كبير جدًا")
                raw = self.rfile.read(n); sec = os.environ.get("LAQINO_WA_APP_SECRET", "")
                sig = (self.headers.get("X-Hub-Signature-256") or "").removeprefix("sha256=")
                if not sec or not hmac.compare_digest(hmac.new(sec.encode(), raw, hashlib.sha256).hexdigest(), sig): raise E(403, "توقيع غير صحيح")
                try: data = json.loads(raw or b"{}")
                except ValueError: raise E(400, "بيانات غير صالحة")
                for en in data.get("entry", []) if isinstance(data, dict) else []:
                    for ch in en.get("changes", []) if isinstance(en, dict) else []:
                        for m in ((ch.get("value") or {}).get("messages") or []) if isinstance(ch, dict) else []:
                            if isinstance(m, dict) and m.get("type") == "text": wa_ingest(c, m.get("from"), (m.get("text") or {}).get("body"))
                return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/register":
                d = self.body(); ph, nm, pw = str(d.get("phone", "")), str(d.get("name", "")).strip(), str(d.get("password", ""))
                if not PHONE.match(ph): raise E(400, "رقم الهاتف غير صحيح")
                if not nm or len(pw) < 8: raise E(400, "الاسم مطلوب وكلمة المرور 8 أحرف على الأقل")
                if wa_required() and not wa_is_verified(c, ph, "register"): raise E(403, "تحقق من رقمك عبر واتساب أولًا")
                rip = self.real_ip()
                if rip is not None:
                    if throttled(c, "reg|" + rip, REG_PER_IP, REG_PER_IP_WINDOW) or throttled(c, "reg|*", REG_GLOBAL, REG_GLOBAL_WINDOW):
                        _log_event("rate_limit", scope="register", account="-")
                        raise E(429, "محاولات تسجيل كثيرة، حاول لاحقًا")
                    note_fail(c, "reg|" + rip); note_fail(c, "reg|*")
                s = secrets.token_hex(16)
                try: c.execute("INSERT INTO users(phone,name,pw_hash,salt,created_at) VALUES(?,?,?,?,?)", (ph, nm, hpw(pw, s), s, int(time.time())))
                except sqlite3.IntegrityError: raise E(409, "الرقم مسجّل بالفعل")
                c.execute("DELETE FROM phone_verifications WHERE phone=? AND purpose='register'", (ph,)); c.commit(); return self.send(201, {"ok": True})
            if method == "POST" and path == "/api/login":
                d = self.body(); key = "login|%s|%s" % (self.lip(), d.get("phone", "")); gkey = "loginp|" + str(d.get("phone", ""))[:32]  # per-IP+phone limit stops one client; the looser per-phone limit stops distributed guessing without letting one stranger lock a victim out
                rip_ = self.real_ip(); ikey = ("loginip|" + rip_) if rip_ is not None else None  # per-IP cap across ALL phones (password spraying); skipped for direct loopback (dev/tests)
                # نفس شروط القفل بالحرف، بس كل شرط بيتحسب لوحده عشان السجل يعرف سبب القفل
                # (throttled قراءة بس، فالنتيجة والترتيب ما اتغيروش — 10 ديسمبر 2026)
                lock_ip_phone = throttled(c, key); lock_phone = throttled(c, gkey, 25); lock_ip = bool(ikey and throttled(c, ikey, 40))
                if lock_ip_phone or lock_phone or lock_ip:
                    self._login_attempt = dict(phone=d.get("phone", ""), locked=True,
                                               reason="ip+phone" if lock_ip_phone else ("phone" if lock_phone else "ip"),
                                               app_version=d.get("app_version"))  # للسجل بس: مفيش تغيير في رد القفل
                    _log_event("rate_limit", scope="login", account=_acct_id(c, d.get("phone", "")),
                               reason="ip+phone" if lock_ip_phone else ("phone" if lock_phone else "ip"))
                    raise E(429, "محاولات كثيرة، حاول بعد 15 دقيقة")
                r = c.execute("SELECT * FROM users WHERE phone=?", (str(d.get("phone", "")),)).fetchone()
                ok, _rehash = pw_check(str(d.get("password", "")), r["salt"], r["pw_hash"]) if r else (False, False)
                ok = bool(r and ok)
                if not ok:
                    self._login_attempt = dict(phone=d.get("phone", ""), locked=False, reason="", app_version=d.get("app_version"))  # للسجل بس
                    _log_event("login_fail", account=(r["id"] if r else "-"), known=("yes" if r else "no"))  # معرّف الحساب بس: مفيش كلمة مرور ولا رقم كامل
                    note_fail(c, key); note_fail(c, gkey); (ikey and note_fail(c, ikey)); raise E(401, "بيانات الدخول غير صحيحة")
                throttle_reset(c, key); throttle_reset(c, gkey)
                if r["status"] != "active": raise E(403, "حسابك موقوف، تواصل مع الدعم", "account_suspended")  # بعد التحقق من كلمة المرور: مفيش كشف لحالة الحساب لغريب
                tok = secrets.token_urlsafe(32)
                if _rehash:  # هاش قديم (200k) دخل بنجاح: نعيد تخزينه بالتكلفة الحالية (600k) بملح جديد
                    _sl = secrets.token_hex(16)
                    c.execute("UPDATE users SET pw_hash=?,salt=? WHERE id=?", (hpw(str(d.get("password", "")), _sl), _sl, r["id"]))
                c.execute("INSERT INTO sessions VALUES(?,?,?)", (hashlib.sha256(tok.encode()).hexdigest(), r["id"], int(time.time()) + 30 * 86400)); c.commit()
                return self.send(200, {"token": tok})
            if method == "POST" and path == "/api/password/reset":  # public: phone + one-time code issued by an admin after identity check
                d = self.body(); ph, code, npw = str(d.get("phone", "")).strip(), str(d.get("code", "")).strip(), str(d.get("new_password", ""))
                if len(npw) < 8: raise E(400, "كلمة المرور 8 أحرف على الأقل")
                keys = ("pwr|%s|%s" % (self.lip(), ph), "pwr|" + ph)
                if throttled(c, keys[0], 5, 900) or throttled(c, keys[1], 10, 3600):
                    _log_event("rate_limit", scope="password_reset", account=_acct_id(c, ph))
                    raise E(429, "محاولات كثيرة، حاول لاحقًا أو تواصل مع الإدارة")
                bad = E(400, "الكود غير صحيح أو منتهي، اطلب كودًا جديدًا من الإدارة")
                if d.get("wa") in (1, True):  # self-service: the phone proved ownership by messaging Laqino on WhatsApp (admin accounts excluded, as with admin codes)
                    t = c.execute("SELECT u.id FROM users u WHERE u.phone=? AND u.role!='admin' AND EXISTS(SELECT 1 FROM phone_verifications v WHERE v.phone=u.phone AND v.purpose='reset' AND v.verified_at>?)", (ph, int(time.time()) - WA_DONE_TTL)).fetchone()
                    if not t: [note_fail(c, k) for k in keys]; raise E(400, "لم يتم التحقق من الرقم عبر واتساب أو انتهت صلاحيته")
                    sl = secrets.token_hex(16); c.execute("UPDATE users SET pw_hash=?,salt=? WHERE id=?", (hpw(npw, sl), sl, t["id"])); c.execute("DELETE FROM sessions WHERE user_id=?", (t["id"],)); c.execute("DELETE FROM phone_verifications WHERE phone=? AND purpose='reset'", (ph,))
                    audit(c, t["id"], "password.reset", str(t["id"]), {"via": "whatsapp"}); c.commit(); [throttle_reset(c, k) for k in keys]; throttle_reset(c, "login|%s|%s" % (self.lip(), ph)); return self.send(200, {"ok": True})
                r = c.execute("SELECT p.*,u.id uid FROM users u JOIN password_resets p ON p.user_id=u.id WHERE u.phone=?", (ph,)).fetchone()
                if not r: hp(code, "00" * 16); [note_fail(c, k) for k in keys]; raise bad  # dummy hash: same timing whether or not the phone exists
                if r["expires"] < int(time.time()) or r["attempts"] >= 5: c.execute("DELETE FROM password_resets WHERE user_id=?", (r["uid"],)); c.commit(); raise bad
                if not hmac.compare_digest(hp(code, r["salt"]), r["code_hash"]):
                    c.execute("UPDATE password_resets SET attempts=attempts+1 WHERE user_id=?", (r["uid"],)); [note_fail(c, k) for k in keys]; raise bad
                if not c.execute("DELETE FROM password_resets WHERE user_id=? AND code_hash=?", (r["uid"], r["code_hash"])).rowcount: raise bad  # one-time: a concurrent second use loses
                sl = secrets.token_hex(16); c.execute("UPDATE users SET pw_hash=?,salt=? WHERE id=?", (hpw(npw, sl), sl, r["uid"])); c.execute("DELETE FROM sessions WHERE user_id=?", (r["uid"],))
                audit(c, r["uid"], "password.reset", str(r["uid"])); c.commit(); [throttle_reset(c, k) for k in keys]; throttle_reset(c, "login|%s|%s" % (self.lip(), ph)); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/logout":
                self.need(u); c.execute("DELETE FROM sessions WHERE token_hash=?", (hashlib.sha256((self.headers.get("Authorization") or "").removeprefix("Bearer ").encode()).hexdigest(),)); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/me":
                self.need(u); rid = u["region_id"]
                # صف المنطقة ممكن يكون اتمسح (البيانات القديمة مش كلها متولّدة ومعاها قيد): مفيش قيمة ميتة في الرد
                if rid is not None and not c.execute("SELECT 1 FROM regions WHERE id=?", (rid,)).fetchone(): rid = None
                return self.send(200, {"id": u["id"], "name": u["name"], "phone": u["phone"], "role": u["role"], "region_id": rid})
            if path == "/api/me/prefs" and method in ("GET", "POST"):  # تفضيل اللغة/الوضع الداكن للحساب
                self.need(u)
                if method == "GET": return self.send(200, prefs.get(c, u["id"]))
                ok, em = prefs.save(c, u["id"], self.body())
                if not ok: raise E(400, em)
                return self.send(200, {"ok": True, **prefs.get(c, u["id"])})
            if method == "POST" and path == "/api/me/password":
                self.need(u); d = self.body(); key = "chg|%d" % u["id"]
                if throttled(c, key, 5, 900): raise E(429, "محاولات كثيرة، حاول بعد 15 دقيقة")
                old, npw = str(d.get("old_password", "")), str(d.get("new_password", ""))
                if not pw_check(old, u["salt"], u["pw_hash"])[0]: note_fail(c, key); raise E(403, "كلمة المرور الحالية غير صحيحة")
                if len(npw) < 8 or npw == old: raise E(400, "كلمة المرور الجديدة 8 أحرف على الأقل ومختلفة عن الحالية")
                sl = secrets.token_hex(16); cur = hashlib.sha256((self.headers.get("Authorization") or "").removeprefix("Bearer ").encode()).hexdigest()
                c.execute("UPDATE users SET pw_hash=?,salt=? WHERE id=?", (hpw(npw, sl), sl, u["id"])); c.execute("DELETE FROM sessions WHERE user_id=? AND token_hash!=?", (u["id"], cur))  # other devices are logged out
                audit(c, u["id"], "password.change", str(u["id"])); c.commit(); throttle_reset(c, key); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/me/delete":  # حذف الحساب بإخفاء الهوية (يتطلب كلمة المرور)
                self.need(u); d = self.body(); key = "del|%d" % u["id"]
                if throttled(c, key, 5, 900): raise E(429, "محاولات كثيرة، حاول بعد 15 دقيقة")
                if not pw_check(str(d.get("password", "")), u["salt"], u["pw_hash"])[0]: note_fail(c, key); raise E(403, "كلمة المرور غير صحيحة")
                try: account.check_allowed(c, u)
                except account.Blocked as e: raise E(e.code, e.msg)
                paths = account.delete_account(c, u["id"], UP)
                audit(c, u["id"], "account.delete", str(u["id"])); c.commit(); throttle_reset(c, key); account.remove_files(paths)
                return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/me/region":
                self.need(u); rid = self.body().get("region_id")
                # رقم صحيح موجب بس: النص "3" والـfloat 3.0 كانوا بيقبلوا (SQLite بيحوّلهم)، والقوايم كانت بتوقع 500
                if isinstance(rid, bool) or not isinstance(rid, int) or rid <= 0:
                    return self.send(400, {"error": "رقم المنطقة لازم يكون رقم صحيح موجب", "code": "REGION_INVALID"})
                r = c.execute("SELECT level,name_ar,name_en,slug FROM regions WHERE id=? AND is_active=1", (rid,)).fetchone()
                if not r:
                    return self.send(400, {"error": "المنطقة غير مفعّلة", "code": "REGION_INACTIVE"})  # كود ثابت للتطبيق
                if r["level"] == "country":  # صف الدولة = نطاق كل مصر في region_scope، فمينفعش يتحفظ على حساب
                    return self.send(400, {"error": "صف الدولة مش اختيار — اختار محافظة أو مركز", "code": "REGION_LEVEL"})
                # قرار المالك 8 ديسمبر 2026: مناطق التجربة تخرج من كل المسارات، مش من التحديد بالـGPS بس.
                if region_rules.is_test_region(r) or region_rules.is_test_chain(region_rules.load_tree(c), rid):
                    if not _qa_phone_allowed(c, u):  # استثناء حسابات التست من LAQINO_QA_PHONES (12 ديسمبر 2026)
                        return self.send(400, {"error": "دي منطقة تجربة — مش متاحة للحسابات", "code": "REGION_TEST"})
                c.execute("UPDATE users SET region_id=? WHERE id=?", (rid, u["id"])); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/location/resolve":  # بلا تسجيل دخول (التطبيق يطلب الموقع عند الفتح)؛ لا يُخزَّن شيء ولا يُسجَّل في audit_log
                d = self.body(); la, ln = geo_pair(d.get("lat"), d.get("lng"), required=True)
                info = resolve_info(c, la, ln)
                r, dist, state = info["region"], info["distance_km"], info["state"]
                # governorate: المحافظة الحقيقية للنقطة من حدود مصر (core/egy_governorates.py) —
                # بترجع مع حالة 'uncovered' عشان التطبيق يقول «المنطقة دي لسه مش مغطاة» باسمها.
                return self.send(200, {"region": ({"id": r["id"], "name_ar": r["name_ar"], "name_en": r["name_en"], "level": r["level"], "path": region_path(c, r["id"]), "path_objects": region_path_objects(c, r["id"]), "path_en": [x["name_en"] for x in region_path_objects(c, r["id"])]} if r else None), "distance_km": dist, "state": state, "governorate": info.get("governorate")})
            if method == "POST" and re.fullmatch(r"/api/admin/regions/\d+/coords", path):
                self.need(u, "admin"); rid = int(path.split("/")[4]); d = self.body(); la, ln = geo_pair(d.get("lat"), d.get("lng"))  # null/null = مسح الإحداثيات
                mutate(c, "UPDATE regions SET lat=?,lng=? WHERE id=?", (la, ln, rid), "regions", rid)
                audit(c, u["id"], "region.coords", str(rid), {"lat": la, "lng": ln}); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/admin/regions":
                self.need(u, "admin"); d = self.body(); la, ln = geo_pair(d.get("lat"), d.get("lng"))
                if d.get("level") not in REGION_LEVELS: raise E(400, "مستوى المنطقة غير صالح")  # قرار المالك: لا مستوى «قرية»
                try: cur = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,name_en,is_active,lat,lng) VALUES(?,?,?,?,?,?,?,?)", (d.get("parent_id"), d.get("level"), d.get("slug"), d.get("name_ar"), opt_en(d.get("name_en")), int(bool(d.get("is_active"))), la, ln))
                except sqlite3.Error: raise E(400, "بيانات المنطقة غير صالحة")
                audit(c, u["id"], "region.create", str(cur.lastrowid), d); c.commit(); return self.send(201, {"id": cur.lastrowid})
            m = re.fullmatch(r"/api/admin/regions/(\d+)", path)
            if method == "POST" and m:
                self.need(u, "admin"); rid = int(m[1]); d = self.body()
                old = c.execute('SELECT * FROM regions WHERE id=?', (rid,)).fetchone()
                if not old: raise E(404, "المنطقة غير موجودة")
                name = str(d.get('name_ar', old['name_ar'])).strip()
                nen = opt_en(d['name_en']) if 'name_en' in d else old['name_en']
                slug = str(d.get('slug', old['slug'])).strip()
                level = str(d.get('level', old['level']))
                parent = d.get('parent_id', old['parent_id'])
                if not name or not slug: raise E(400, "بيانات المنطقة غير صالحة")
                if level not in REGION_LEVELS and level != old['level']: raise E(400, "مستوى المنطقة غير صالح — المركز آخر مستوى، ومفيش مستوى منطقة/قرية تحت المركز")  # صف قديم يقدر يتعدّل باسمه ومستواه زي ما هو
                if parent is not None:
                    pr = c.execute('SELECT level FROM regions WHERE id=?', (parent,)).fetchone()
                    if not pr or parent == rid: raise E(400, "المنطقة الأب غير صالحة")
                    if level == 'governorate' and pr['level'] != 'country' or level == 'markaz' and pr['level'] != 'governorate': raise E(400, "مستوى المنطقة لا يتوافق مع المنطقة الأب")
                    if c.execute('WITH RECURSIVE tree(id) AS (SELECT ? UNION ALL SELECT r.id FROM regions r JOIN tree t ON r.parent_id=t.id) SELECT 1 FROM tree WHERE id=?', (rid, parent)).fetchone(): raise E(400, "لا يمكن نقل المنطقة إلى أحد فروعها")
                try: c.execute('UPDATE regions SET name_ar=?,name_en=?,slug=?,level=?,parent_id=? WHERE id=?', (name, nen, slug, level, parent, rid))
                except sqlite3.IntegrityError: raise E(409, "المعرّف مستخدم بالفعل")
                audit(c, u['id'], 'region.update', str(rid), {'name_ar':name,'name_en':nen,'slug':slug,'level':level,'parent_id':parent}); c.commit(); return self.send(200, {'ok':True})
            if method == "POST" and re.fullmatch(r"/api/admin/regions/\d+/active", path):
                self.need(u, "admin"); rid = int(path.split("/")[4]); a = int(bool(self.body().get("is_active")))
                if not c.execute("UPDATE regions SET is_active=? WHERE id=?", (a, rid)).rowcount: raise E(404, "المنطقة غير موجودة")  # صف مش موجود = 404 مش 200 صامت
                audit(c, u["id"], "region.active", str(rid), {"is_active": a}); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/categories":
                sec = q.get("section", [None])[0]; allv = q.get("all", ["0"])[0] == "1" and u and u["role"] in ("admin", "staff")
                sql = "SELECT id,parent_id,section,slug,name_ar,name_en,description,icon,display_mode,sort,is_active,image_file_id FROM categories WHERE (?1 IS NULL OR section=?1)" + ("" if allv else " AND is_active=1 AND id IN " + market.VISIBLE_CATEGORIES) + " ORDER BY sort,id"
                rows = [{**dict(r), "image_url": ("/api/medical/categories/%d/image/%d" % (r["id"], r["image_file_id"])) if r["image_file_id"] else None} for r in c.execute(sql, (sec,))]
                if q.get("browse", ["0"])[0] == "1" and not allv:  # browsing view: hide categories with no approved listing (in the user's region if given); posting still sees every active category
                    rid = toint(q.get("region_id", [0])[0])
                    _cscope = region_scope_governorate(c, rid) if rid else []  # كان COVER (نزول فقط): تصنيف إعلاناته على المركز كان بيختفي عن ساكن الحي
                    have = {r[0] for r in c.execute("SELECT DISTINCT l.category_id FROM listings l JOIN regions rg ON rg.id=l.region_id WHERE l.status='approved' AND rg.is_active=1" + (" AND l.region_id IN (%s)" % ",".join("?" * len(_cscope)) if _cscope else ""), tuple(_cscope))}
                    rows = [r for r in rows if r["parent_id"] is None or r["id"] in have]
                return self.send(200, rows)
            m = re.fullmatch(r"/api/categories/(\d+)/fields", path)
            if method == "GET" and m:
                adm = int(bool(u and u["role"] in ("admin", "staff")))  # admins also see the fields of hidden categories
                return self.send(200, [dict(r) for r in c.execute("SELECT f.* FROM category_fields f JOIN categories k ON k.id=f.category_id WHERE f.category_id=? AND (k.is_active=1 OR ?) ORDER BY f.sort,f.id", (int(m[1]), adm))])
            m = re.fullmatch(r"/api/medical/categories/(\d+)/image/(\d+)", path)
            if method == "GET" and m:  # صورة القسم (عقد فلاتر): الملف لازم يكون صورة القسم نفسه، وعامة للقسم المفعّل الظاهر فقط زي صور المنتجات
                r = c.execute("SELECT k.id,k.is_active,f.path,f.mime FROM categories k JOIN files f ON f.id=k.image_file_id WHERE k.id=? AND k.image_file_id=?", (int(m[1]), int(m[2]))).fetchone()
                if not r: raise E(404, "غير موجود")
                public = bool(r["is_active"]) and market.is_visible_category(c, r["id"])
                if not public and not (u and u["role"] in ("admin", "staff")): raise E(404, "غير موجود")
                try: raw = open(os.path.join(UP, r["path"]), "rb").read()
                except OSError: raise E(404, "غير موجود")
                return self.send(200, None, r["mime"], raw, {"Cache-Control": "public, max-age=3600" if public else "private, no-store"})
            if method == "POST" and path == "/api/admin/categories":
                self.need(u, "admin"); d = self.body()
                if d.get("parent_id") is not None:
                    par = c.execute("SELECT section FROM categories WHERE id=?", (d.get("parent_id"),)).fetchone()
                    if not par or par["section"] != d.get("section"): raise E(400, "التصنيف الأب غير موجود أو من قسم مختلف")
                name_en = _en_name(d.get("name_en"))
                try: cur = c.execute("INSERT INTO categories(parent_id,section,slug,name_ar,name_en,description,icon,display_mode,sort,is_active) VALUES(?,?,?,?,?,?,?,?,?,?)", (d.get("parent_id"), d.get("section"), d.get("slug"), d.get("name_ar"), name_en, str(d.get("description") or "")[:500], str(d.get("icon") or "")[:40], d.get("display_mode") if d.get("display_mode") in ("auto","categories","content","both") else "auto", int(d.get("sort") or 0), int(bool(d.get("is_active")))))
                except sqlite3.Error: raise E(400, "بيانات التصنيف غير صالحة")
                audit(c, u["id"], "category.create", str(cur.lastrowid), d); c.commit(); return self.send(201, {"id": cur.lastrowid})
            if method == "GET" and path == "/api/admin/categories/counts":  # عدّ المنتجات والإعلانات لكل قسم — شاشة الأقسام بتستخدمه قبل الحذف
                self.need(u, "admin")
                return self.send(200, {str(r["id"]): {"products": r["products"], "products_all": r["products_all"], "listings": r["listings"]} for r in c.execute("SELECT k.id,(SELECT COUNT(*) FROM product_offers o WHERE o.category_id=k.id AND o.status!='deleted') products,(SELECT COUNT(*) FROM product_offers o WHERE o.category_id=k.id) products_all,(SELECT COUNT(*) FROM listings l WHERE l.category_id=k.id) listings FROM categories k")})
            if method == "POST" and path == "/api/admin/categories/reorder":  # {"ids":[...]} — كلها أبناء أب واحد؛ الترتيب = ترتيب القائمة
                self.need(u, "admin"); ids = self.body().get("ids")
                if not isinstance(ids, list) or not ids or len(set(ids)) != len(ids) or not all(isinstance(i, int) and not isinstance(i, bool) for i in ids): raise E(400, "قائمة الترتيب غير صالحة")
                rows = c.execute("SELECT id,parent_id,section FROM categories WHERE id IN (%s)" % ",".join("?" * len(ids)), ids).fetchall()
                if len(rows) != len(ids): raise E(404, "تصنيف غير موجود")
                if len({(r["parent_id"], r["section"]) for r in rows}) != 1: raise E(400, "الترتيب يكون بين تصنيفات أب واحد فقط")
                for i, cid in enumerate(ids): c.execute("UPDATE categories SET sort=? WHERE id=?", ((i + 1) * 10, cid))
                audit(c, u["id"], "category.reorder", None, {"ids": ids}); c.commit(); return self.send(200, {"ok": True})
            m = re.fullmatch(r"/api/admin/categories/(\d+)/delete", path)
            if method == "POST" and m:  # حذف نهائي محمي: يُرفض (409) إن وُجدت إعلانات (حتى المحذوفة منطقيًا) أو تصنيفات فرعية أو كان جذر قسم
                self.need(u, "admin"); cid = int(m[1]); cat = c.execute("SELECT id,parent_id FROM categories WHERE id=?", (cid,)).fetchone()
                if not cat: raise E(404, "التصنيف غير موجود")
                if cat["parent_id"] is None: raise E(409, "لا يمكن حذف جذر القسم")
                if c.execute("SELECT 1 FROM categories WHERE parent_id=?", (cid,)).fetchone(): raise E(409, "التصنيف فيه تصنيفات فرعية؛ احذفها أو انقلها أولًا")
                offers_all, offers_live = products.offer_counts_in_category(c, cid)  # قرار المالك 8/12: قسم فيه منتجات ما ينحذفش، والرسالة تقول العدد — مفيش حذف منتجات تلقائي
                if offers_all: raise E(409, "القسم فيه %d منتج (%d منها غير محذوف)؛ ما ينحذفش نهائيًا. انقل المنتجات لقسم تاني أو عطّل القسم بدل الحذف" % (offers_all, offers_live))
                live, total = market.listing_counts(c, cid)
                if total: raise E(409, "عليه %d إعلان (%d منها غير محذوف)؛ لا يُحذف نهائيًا، عطّله بدلًا من ذلك" % (total, live))
                img = c.execute("SELECT image_file_id FROM categories WHERE id=?", (cid,)).fetchone()["image_file_id"]
                c.execute("DELETE FROM categories WHERE id=?", (cid,)); audit(c, u["id"], "category.delete", str(cid)); c.commit()
                if img: drop_file(c, img)  # صورة القسم بتتشال مع القسم (ملف إداري مش مستخدم في حاجة تانية)
                return self.send(200, {"ok": True})
            m = re.fullmatch(r"/api/admin/categories/(\d+)", path)
            if method == "POST" and m:
                self.need(u, "admin"); d = self.body(); cid = int(m[1]); ch = {k: d[k] for k in ("name_ar", "name_en", "description", "icon", "display_mode", "sort", "is_active", "image_file_id") if k in d}
                cat = c.execute("SELECT id,parent_id,section FROM categories WHERE id=?", (cid,)).fetchone()
                if not cat: raise E(404, "التصنيف غير موجود")
                if not ch and "parent_id" not in d: raise E(400, "لا توجد تعديلات")
                if "name_en" in ch: ch["name_en"] = _en_name(ch["name_en"])
                if "description" in ch: ch["description"] = str(ch["description"] or "")[:500]
                if "icon" in ch: ch["icon"] = str(ch["icon"] or "")[:40]
                if "image_file_id" in ch and ch["image_file_id"] is not None:  # صورة القسم: ملف رفعه نفس الأدمن، JPG أو PNG، وnull بيشيلها
                    fid = ch["image_file_id"]
                    if isinstance(fid, bool) or not isinstance(fid, int): raise E(400, "الصورة غير صالحة")
                    f = c.execute("SELECT id,owner_id,mime FROM files WHERE id=?", (fid,)).fetchone()
                    if not f or f["owner_id"] != u["id"]: raise E(404, "الصورة غير موجودة")
                    if f["mime"] not in ("image/jpeg", "image/png"): raise E(400, "الصيغة المدعومة: JPG أو PNG")
                if "display_mode" in ch and ch["display_mode"] not in ("auto", "categories", "content", "both"): raise E(400, "طريقة العرض غير صالحة")
                if "name_ar" in ch:
                    ch["name_ar"] = str(ch["name_ar"] or "").strip()
                    if not 2 <= len(ch["name_ar"]) <= 60: raise E(400, "اسم التصنيف من 2 إلى 60 حرفًا")
                if "name_en" in ch: ch["name_en"] = opt_en(ch["name_en"], 60)
                if "sort" in ch:
                    if isinstance(ch["sort"], bool) or not isinstance(ch["sort"], int): raise E(400, "الترتيب رقم صحيح")
                if "is_active" in ch: ch["is_active"] = int(bool(ch["is_active"]))
                if "parent_id" in d:  # نقل: داخل نفس القسم، بلا حلقات، وبقرار صريح (confirm) إن كان فيه إعلانات
                    npar = d["parent_id"]
                    if cat["parent_id"] is None: raise E(400, "لا يُنقل جذر القسم")
                    if isinstance(npar, bool) or not isinstance(npar, int): raise E(400, "التصنيف الأب غير صالح")
                    par = c.execute("SELECT section FROM categories WHERE id=?", (npar,)).fetchone()
                    if not par or par["section"] != cat["section"]: raise E(400, "التصنيف الأب غير موجود أو من قسم مختلف")
                    if npar in market.subtree_ids(c, cid): raise E(400, "لا يمكن نقل التصنيف داخل نفسه أو أحد فروعه")
                    if npar != cat["parent_id"]:
                        live, total = market.listing_counts(c, cid)
                        if live and d.get("confirm") is not True: raise E(409, "في التصنيف %d إعلان؛ أعد الطلب مع confirm=true لتأكيد النقل" % live)
                        ch["parent_id"] = npar
                if not ch: raise E(400, "لا توجد تعديلات")
                old_img = c.execute("SELECT image_file_id FROM categories WHERE id=?", (cid,)).fetchone()["image_file_id"]
                c.execute("UPDATE categories SET " + ",".join(k + "=?" for k in ch) + " WHERE id=?", (*ch.values(), cid))
                live, _ = market.listing_counts(c, cid)
                audit(c, u["id"], "category.update", m[1], ch); c.commit()
                if "image_file_id" in ch and old_img and old_img != ch["image_file_id"]: drop_file(c, old_img)  # الصورة القديمة بتتشال بعد ما التعديل اتسجل (بس لو الصورة نفسها هي اللي اتغيرت)
                return self.send(200, {"ok": True, "affected_listings": live})
            m = re.fullmatch(r"/api/admin/categories/(\d+)/fields", path)
            if method == "POST" and m:
                self.need(u, "admin"); d = self.body()
                if not c.execute("SELECT 1 FROM categories WHERE id=?", (int(m[1]),)).fetchone(): raise E(404, "التصنيف غير موجود")  # حقل لتصنيف مش موجود = 404 مش رسالة "بيانات غير صالحة"
                try:
                    opts = json.dumps(d["options"], ensure_ascii=False) if d.get("options") else None
                    if d.get("type") == "select" and not opts: raise E(400, "حقل الاختيار يحتاج قائمة خيارات")
                    cur = c.execute("INSERT INTO category_fields(category_id,key,label_ar,type,required,searchable,options,sort) VALUES(?,?,?,?,?,?,?,?)", (int(m[1]), d.get("key"), d.get("label_ar"), d.get("type"), int(bool(d.get("required"))), int(bool(d.get("searchable"))), opts, int(d.get("sort") or 0)))
                except sqlite3.Error: raise E(400, "بيانات الحقل غير صالحة أو مكررة")
                audit(c, u["id"], "field.create", str(cur.lastrowid), d); c.commit(); return self.send(201, {"id": cur.lastrowid})
            if method == "POST" and path == "/api/listings":
                self.need(u); d = self.body(); title = str(d.get("title", "")).strip()
                cat = c.execute("SELECT id FROM categories WHERE id=? AND section='souq' AND is_active=1 AND id IN " + market.VISIBLE_CATEGORIES, (d.get("category_id"),)).fetchone()
                if not cat: raise E(400, "التصنيف غير متاح")
                if not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (d.get("region_id"),)).fetchone(): raise E(400, "المنطقة غير مفعّلة")
                if not 3 <= len(title) <= 120: raise E(400, "العنوان من 3 إلى 120 حرفًا")
                title_en = _en_name(d.get("title_en"))
                clean, price = listing_clean_fields(c, cat["id"], d.get("fields") or {})
                if d.get("contact_mode") is not None and d.get("contact_mode") not in chat.MODES: raise E(400, "طريقة التواصل غير صالحة")
                cond, neg = listing_flags(d); img_ids = listing_image_ids(c, u["id"], d.get("image_file_ids"))
                anon = 1 if d.get("anonymous") in (1, True, "1", "true", "yes") else 0
                now = int(time.time())
                cur = c.execute("INSERT INTO listings(user_id,category_id,region_id,title,title_en,description,price,data,created_at,updated_at,condition,negotiable,anonymous) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)", (u["id"], cat["id"], d["region_id"], title, title_en, str(d.get("description", ""))[:2000], price, json.dumps(clean, ensure_ascii=False), now, now, cond, neg, anon))
                for i, fid in enumerate(img_ids): c.execute("INSERT INTO listing_images(listing_id,file_id,position,created_at) VALUES(?,?,?,?)", (cur.lastrowid, fid, i, now))
                chat.set_mode(c, cur.lastrowid, d.get("contact_mode") or "both"); c.commit(); return self.send(201, {"id": cur.lastrowid, "status": "pending", "images": img_ids})
            if method == "POST" and path == "/api/listings/images":  # رفع صورة إعلان: سقف مستقل (MAX_MARKET_UPLOADS) عن سقف الـ20 ملفًا
                self.need(u); raw, mime = self.read_image()
                if u["role"] not in ("admin", "staff") and c.execute("SELECT COUNT(*) FROM market_files WHERE user_id=?", (u["id"],)).fetchone()[0] >= market.MAX_MARKET_UPLOADS: raise E(429, "وصلت للحد الأقصى من صور الإعلانات، احذف صورًا غير مستخدمة")
                os.makedirs(UP, exist_ok=True); name = secrets.token_hex(16); open(os.path.join(UP, name), "wb").write(raw)
                cur = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (u["id"], name, mime, len(raw), int(time.time())))
                c.execute("INSERT INTO market_files(file_id,user_id,created_at) VALUES(?,?,?)", (cur.lastrowid, u["id"], int(time.time()))); c.commit(); return self.send(201, {"id": cur.lastrowid})
            m = re.fullmatch(r"/api/listings/(\d+)/images/(\d+)", path)
            if method == "GET" and m:  # عام للإعلان المنشور فقط؛ غير المنشور لصاحبه والإدارة فقط (404 لغيرهم دون كشف وجوده)
                r = c.execute("SELECT l.status,l.user_id,l.category_id,f.path,f.mime FROM listing_images li JOIN listings l ON l.id=li.listing_id JOIN files f ON f.id=li.file_id WHERE li.listing_id=? AND li.file_id=?", (int(m[1]), int(m[2]))).fetchone()
                if not r: raise E(404, "غير موجود")
                public = r["status"] == "approved" and market.is_visible_category(c, r["category_id"])
                if not public and not (u and (u["id"] == r["user_id"] or u["role"] in ("admin", "staff"))): raise E(404, "غير موجود")
                try: raw = open(os.path.join(UP, r["path"]), "rb").read()
                except OSError: raise E(404, "غير موجود")
                return self.send(200, None, r["mime"], raw, {"Cache-Control": "public, max-age=3600" if public else "private, no-store"})
            m = re.fullmatch(r"/api/listings/(\d+)/edit", path)
            if method == "POST" and m:  # تعديل بواسطة المالك: أي تعديل يعيد الإعلان للمراجعة (pending) ويمسح سبب الرفض
                self.need(u); lid = int(m[1]); r = c.execute("SELECT * FROM listings WHERE id=? AND user_id=? AND status!='deleted'", (lid, u["id"])).fetchone()
                if not r: raise E(404, "غير موجود")
                if r["status"] == "hidden": raise E(409, "الإعلان مخفي بقرار إداري؛ تواصل مع الإدارة")
                d = self.body(); keys = ("title", "description", "region_id", "category_id", "fields", "condition", "negotiable", "image_file_ids", "anonymous")
                if not any(k in d for k in keys): raise E(400, "لا توجد تعديلات")
                cat_id = d["category_id"] if "category_id" in d else r["category_id"]
                if not c.execute("SELECT 1 FROM categories WHERE id=? AND section='souq' AND is_active=1 AND id IN " + market.VISIBLE_CATEGORIES, (cat_id,)).fetchone(): raise E(400, "التصنيف غير متاح")
                region = r["region_id"]
                if "region_id" in d:
                    region = d["region_id"]
                    if not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (region,)).fetchone(): raise E(400, "المنطقة غير مفعّلة")
                title = str(d["title"]).strip() if "title" in d else r["title"]
                if not 3 <= len(title) <= 120: raise E(400, "العنوان من 3 إلى 120 حرفًا")
                title_en = _en_name(d["title_en"]) if "title_en" in d else r["title_en"]
                desc = str(d.get("description", ""))[:2000] if "description" in d else r["description"]
                data, price = r["data"], r["price"]
                if "fields" in d or cat_id != r["category_id"]:
                    clean, price = listing_clean_fields(c, cat_id, d.get("fields") or {}); data = json.dumps(clean, ensure_ascii=False)
                cond, neg = listing_flags(d, r["condition"], r["negotiable"])
                new_imgs = listing_image_ids(c, u["id"], d["image_file_ids"], lid) if "image_file_ids" in d else None
                now = int(time.time()); drop = []
                anon = (1 if d.get("anonymous") in (1, True, "1", "true", "yes") else 0) if "anonymous" in d else r["anonymous"]
                c.execute("UPDATE listings SET category_id=?,region_id=?,title=?,title_en=?,description=?,price=?,data=?,condition=?,negotiable=?,anonymous=?,status='pending',reject_reason=NULL,reviewed_by=NULL,reviewed_at=NULL,updated_at=? WHERE id=?", (cat_id, region, title, title_en, desc, price, data, cond, neg, anon, now, lid))
                if new_imgs is not None:
                    old = market.images_for(c, [lid])[lid]; c.execute("DELETE FROM listing_images WHERE listing_id=?", (lid,))
                    for i, fid in enumerate(new_imgs): c.execute("INSERT INTO listing_images(listing_id,file_id,position,created_at) VALUES(?,?,?,?)", (lid, fid, i, now))
                    for fid in old:  # الصور المزالة فقط، ولا تُحذف إن كانت مستخدمة في مكان آخر
                        if fid in new_imgs or market.file_used_elsewhere(c, fid): continue
                        f = c.execute("SELECT path FROM files WHERE id=? AND owner_id=?", (fid, u["id"])).fetchone()
                        if f: c.execute("DELETE FROM files WHERE id=?", (fid,)); drop.append(f["path"])
                audit(c, u["id"], "listing.edit", str(lid), {k: d[k] for k in keys if k in d and k != "fields"}); c.commit()
                for p_ in drop: rm_upload(p_)
                return self.send(200, {"ok": True, "status": "pending", "images": market.images_for(c, [lid])[lid]})
            m = re.fullmatch(r"/api/my/listings/(\d+)", path)
            if method == "GET" and m:
                self.need(u); r = c.execute("SELECT * FROM listings WHERE id=? AND user_id=? AND status!='deleted'", (int(m[1]), u["id"])).fetchone()
                if not r: raise E(404, "غير موجود")
                out = dict(r); out["images"] = market.images_for(c, [r["id"]])[r["id"]]; return self.send(200, out)
            if method == "GET" and path == "/api/listings":
                sql_w, args, ctes, cargs = ["l.status='approved'", "l.category_id IN " + market.VISIBLE_CATEGORIES], [], [], []
                def num(name):
                    try: v = float(q[name][0])
                    except (TypeError, ValueError): raise E(400, "قيمة غير صحيحة: " + name)
                    if v != v or v in (float("inf"), float("-inf")): raise E(400, "قيمة غير صحيحة: " + name)
                    return v
                # التحقق من البارامترات يسبق فرع «بدون منطقة»: بارامتر غلط = 400 زي main، مش 200 بقايمة فاضية
                for _pn in ("limit", "offset"):
                    if q.get(_pn):
                        if not str(q[_pn][0] or "").strip().isdigit(): raise E(400, "قيمة غير صحيحة: " + _pn)
                if q.get("sort") and q["sort"][0] not in ("newest", "oldest", "price_asc", "price_desc"): raise E(400, "ترتيب غير مدعوم")
                if q.get("min_price"): num("min_price")
                if q.get("max_price"): num("max_price")
                if q.get("condition") and q["condition"][0] not in ("new", "used"): raise E(400, "حالة المنتج: new أو used")
                if q.get("category_id"):  # التصنيف الأب يشمل فروعه
                    ctes.append("s(id) AS (SELECT ? UNION SELECT k.id FROM categories k JOIN s ON k.parent_id=s.id)"); cargs.append(toint(q["category_id"][0])); sql_w.append("l.category_id IN (SELECT id FROM s)")
                # فلترة المنطقة: region_id صريح، وإلا من الإحداثيات (GPS)، وإلا منطقة الحساب؛ وبلا أي منها بلا فلتر (scope=all)
                lrid, lscope = None, "all"
                if q.get("region_id"):
                    _rs = (q["region_id"] or [""])[0]
                    if not str(_rs).strip().isdigit() or len(str(_rs).strip()) > 9: raise E(400, "قيمة الفلتر غير صالحة")
                # نطاق الطالب: منطقة حسابه المحفوظة، أو هيدر X-Region-Id المُتحقَّق منه، أو منطقته كزائر.
                lrid = region_scope.list_region(c, u, q, self.headers)
                if not lrid:
                    _la, _ln = geo_pair(q.get("lat", [None])[0], q.get("lng", [None])[0])
                    if _la is not None:
                        try:
                            _r, _d, _st = resolve_region(c, _la, _ln)
                            if _r: lrid = region_scope.usable(c, int(_r["id"]))
                        except Exception: lrid = None
                if lrid:  # العلاقة: المنطقة + أسلافها + فروعها (نفس منطق الصيدليات والمحلات)
                    _rel = products.related_regions(c, lrid)
                    sql_w.append("l.region_id IN (%s)" % ",".join("?" * len(_rel))); args += _rel; lscope = "region"
                else:  # بلا منطقة معروفة (لا فلتر ولا GPS ولا منطقة حساب): ما نعرضش كل الدولة — العميل يختار منطقته
                    if str((q.get("with_meta", ["0"])[0] or "0")) == "1":
                        return self.send(200, {"items": [], "total": 0, "scope": "none", "region_id": None, "region_name": None, "needs_region": True}, extra={"X-Total-Count": "0"})
                    return self.send(200, [], extra={"X-Total-Count": "0", "X-Laqino-Scope": "none", "X-Laqino-Region": "none"})
                if q.get("q") and q["q"][0].strip():
                    qt = q["q"][0].strip()[:100]
                    t = "%" + qt.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
                    if FTS_OK and len(qt) >= 3: sql_w.append("(l.id IN (SELECT rowid FROM listings_fts WHERE listings_fts MATCH ?) OR COALESCE(l.title_en,'') LIKE ? ESCAPE '\\')"); args += ['"' + qt.replace('"', '""') + '"', t]  # الفهرسة زي ما هي للعربي + الاسم الإنجليزي بباراميتر
                    else:
                        sql_w.append("(l.title LIKE ? ESCAPE '\\' OR COALESCE(l.title_en,'') LIKE ? ESCAPE '\\' OR l.description LIKE ? ESCAPE '\\')"); args += [t, t, t]
                if q.get("min_price"): sql_w.append("l.price>=?"); args.append(num("min_price"))
                if q.get("max_price"): sql_w.append("l.price<=?"); args.append(num("max_price"))
                if q.get("condition"):
                    if q["condition"][0] not in ("new", "used"): raise E(400, "حالة المنتج: new أو used")
                    sql_w.append("l.condition=?"); args.append(q["condition"][0])
                if q.get("negotiable", ["0"])[0] == "1": sql_w.append("l.negotiable=1")
                if q.get("exclude_closed", ["0"])[0] == "1": sql_w.append("l.closed_kind IS NULL")
                only_feat = q.get("featured", ["0"])[0] == "1"
                if only_feat: sql_w.append("l.featured_until>%d" % int(time.time()))  # المرحلة 30: المميز الساري فقط
                ffs = {k[2:]: v[0] for k, v in q.items() if k.startswith("f_")}  # فلتر على حقول التصنيف القابلة للبحث: f_<key>=<value> (يتطلب category_id)
                if ffs:
                    if not q.get("category_id"): raise E(400, "فلاتر الحقول تتطلب category_id")
                    for key, val in ffs.items():
                        fd = c.execute("SELECT type FROM category_fields WHERE key=? AND searchable=1 AND category_id IN (WITH RECURSIVE s(id) AS (SELECT ? UNION SELECT k.id FROM categories k JOIN s ON k.parent_id=s.id) SELECT id FROM s) LIMIT 1", (key, toint(q["category_id"][0]))).fetchone()
                        if not fd: raise E(400, "حقل غير قابل للبحث: " + key)
                        if fd["type"] in ("number", "price"):
                            try: val = float(val)
                            except ValueError: raise E(400, "قيمة غير صحيحة: " + key)
                        sql_w.append("json_extract(l.data, ?)=?"); args += ['$."%s"' % key.replace('"', ""), val]
                SORTS = {"newest": "l.created_at DESC,l.id DESC", "oldest": "l.created_at ASC,l.id ASC", "price_asc": "(l.price IS NULL),l.price ASC,l.id DESC", "price_desc": "(l.price IS NULL),l.price DESC,l.id DESC"}
                srt = q.get("sort", ["newest"])[0]
                if srt not in SORTS: raise E(400, "ترتيب غير مدعوم")
                lim = max(1, min(toint(q.get("limit", ["20"])[0]), 50)); off = max(0, toint(q.get("offset", ["0"])[0]))
                pre = ("WITH RECURSIVE " + ",".join(ctes) + " ") if ctes else ""; where = " AND ".join(sql_w)
                total = c.execute(pre + "SELECT COUNT(*) FROM listings l WHERE " + where, (*cargs, *args)).fetchone()[0]
                rows = [dict(r) for r in c.execute(pre + "SELECT l.id,l.title,l.title_en,l.description,l.price,l.data,l.category_id,l.region_id,l.condition,l.negotiable,l.contact_mode,l.closed_kind,l.created_at,l.anonymous,CASE WHEN l.featured_until>" + str(int(time.time())) + " THEN 1 ELSE 0 END featured,CASE WHEN COALESCE(l.anonymous,0)=1 THEN 'مستخدم مجهول' ELSE u.name END seller FROM listings l JOIN users u ON u.id=l.user_id WHERE " + where + " ORDER BY " + ("l.featured_until DESC,l.id DESC" if only_feat else "CASE WHEN l.featured_until>" + str(int(time.time())) + " THEN 0 ELSE 1 END," + SORTS[srt]) + " LIMIT ? OFFSET ?", (*cargs, *args, lim, off)).fetchall()]
                imgs = market.images_for(c, [r["id"] for r in rows])
                for r in rows: r["images"] = imgs[r["id"]]
                _rnc = {}  # وسم «برّا المنطقة»: بنفس نطاق بوابة التفاصيل (_region_gate) — عضوية في region_scope.scope، مش مقارنة بالحرف
                _scope_ids = set(_rel) if lrid else set()
                for r in rows:
                    _rgn = int(r["region_id"] or 0) or None
                    if _rgn and _rgn not in _rnc:
                        _q = c.execute("SELECT name_ar FROM regions WHERE id=?", (_rgn,)).fetchone()
                        _rnc[_rgn] = _q[0] if _q else None
                    r["region_name"] = _rnc.get(_rgn) if _rgn else None
                    r["out_of_region"] = bool(lrid and _rgn and _rgn not in _scope_ids)
                if str((q.get("with_meta", ["0"])[0] or "0")) == "1":  # الشكل الموسّع الاختياري: القايمة + نطاق الفلترة
                    _rn = c.execute("SELECT name_ar FROM regions WHERE id=?", (lrid,)).fetchone() if lrid else None
                    return self.send(200, {"items": rows, "total": total, "scope": lscope, "region_id": lrid, "region_name": (_rn[0] if _rn else None), "needs_region": not lrid}, extra={"X-Total-Count": str(total)})
                return self.send(200, rows, extra={"X-Total-Count": str(total), "X-Laqino-Scope": lscope, "X-Laqino-Region": str(lrid or "none")})
            m = re.fullmatch(r"/api/listings/(\d+)", path)
            if method == "GET" and m:  # تفاصيل إعلان: عام للمنشور فقط؛ غير ذلك لصاحبه (غير المحذوف) والإدارة؛ 404 لغيرهم
                r = c.execute("SELECT l.*,u.name seller FROM listings l JOIN users u ON u.id=l.user_id WHERE l.id=?", (int(m[1]),)).fetchone()
                if not r: raise E(404, "غير موجود")
                public = r["status"] == "approved" and market.is_visible_category(c, r["category_id"])
                own = bool(u and u["id"] == r["user_id"] and r["status"] != "deleted"); adm = bool(u and u["role"] in ("admin", "staff"))
                if not (public or own or adm): raise E(404, "غير موجود")
                if public and not (own or adm):
                    _g = _region_gate(c, u, r["region_id"], region_scope.request_region(c, q, self.headers))
                    if _g: return self.send(403, _g)
                try: data = json.loads(r["data"] or "{}")
                except ValueError: data = {}
                fields = [{"key": f["key"], "label": f["label_ar"], "type": f["type"], "value": data[f["key"]]} for f in c.execute("SELECT * FROM category_fields WHERE category_id=? ORDER BY sort,id", (r["category_id"],)) if f["key"] in data]
                def chain(table, rid):
                    out = []
                    while rid is not None and len(out) < 10:
                        n = c.execute("SELECT id,parent_id,name_ar,name_en FROM %s WHERE id=?" % table, (rid,)).fetchone()
                        if not n: break
                        # name_en الخام + name المترجَم (إنجليزي لو موجود وإلا عربي)؛ name القديم بيفضل عربي زي ما هو لعدم كسر أي عميل
                        out.append({"id": n["id"], "name": n["name_ar"], "name_ar": n["name_ar"], "name_en": n["name_en"]}); rid = n["parent_id"]
                    return list(reversed(out))
                seller_name = r["seller"] if (own or adm or not r["anonymous"]) else "مستخدم مجهول"
                out = {"id": r["id"], "title": r["title"], "title_en": r["title_en"], "description": r["description"], "price": r["price"], "condition": r["condition"], "negotiable": r["negotiable"],
                       "closed_kind": r["closed_kind"], "created_at": r["created_at"], "updated_at": r["updated_at"], "seller": seller_name, "anonymous": bool(r["anonymous"]), "fields": fields,
                       "category": chain("categories", r["category_id"]), "region": chain("regions", r["region_id"]), "images": market.images_for(c, [r["id"]])[r["id"]], "is_owner": own, "contact_mode": r["contact_mode"], "featured": bool(r["featured_until"] and r["featured_until"] > time.time())}
                if own or adm: out["status"] = r["status"]; out["reject_reason"] = r["reject_reason"] if own else None
                out.update(lsocial.flags(c, u, r["id"]))  # is_favorite / reported للمسجّل فقط
                return self.send(200, out)
            if method == "GET" and path == "/api/my/listings":
                self.need(u); rows = [dict(r) for r in c.execute("SELECT id,title,description,price,status,reject_reason,created_at,contact_mode,anonymous,condition,negotiable,category_id,region_id,data FROM listings WHERE user_id=? AND status!='deleted' ORDER BY id DESC", (u["id"],))]; imgs = market.images_for(c, [r["id"] for r in rows])
                for r in rows: r["images"] = imgs[r["id"]]
                return self.send(200, rows)
            m = re.fullmatch(r"/api/listings/(\d+)/contact", path)
            if method == "GET" and m:
                self.need(u); lid = m[1]
                r = c.execute("SELECT l.user_id,u.name,u.phone FROM listings l JOIN users u ON u.id=l.user_id WHERE l.id=? AND l.status='approved'", (int(lid),)).fetchone()
                if not r: raise E(404, "غير موجود")
                if r["user_id"] != u["id"]: contact_guard(c, u, "listing.contact", lid, "تجاوزت الحد المسموح لعرض أرقام البائعين، حاول لاحقًا")
                return self.send(200, {"seller": ("مستخدم مجهول" if c.execute("SELECT COALESCE(anonymous,0) FROM listings WHERE id=?", (int(lid),)).fetchone()[0] else r["name"]), "phone": r["phone"]})
            m = re.fullmatch(r"/api/listings/(\d+)/delete", path)
            if method == "POST" and m:
                self.need(u); r = c.execute("SELECT user_id FROM listings WHERE id=?", (int(m[1]),)).fetchone()
                if not r or (r["user_id"] != u["id"] and u["role"] != "admin"): raise E(404, "غير موجود")
                c.execute("UPDATE listings SET status='deleted' WHERE id=?", (int(m[1]),)); audit(c, u["id"], "listing.delete", m[1]); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/admin/featured":  # المرحلة 30: المميز الحالي + آخر المنشور القابل للتمييز + الحد الأقصى
                self.need(u, "admin", "staff"); now = int(time.time())
                fe = [dict(r) for r in c.execute("SELECT l.id,l.title,l.featured_until,u.name seller FROM listings l JOIN users u ON u.id=l.user_id WHERE l.status='approved' AND l.featured_until>? ORDER BY l.featured_until DESC", (now,))]
                rc = [dict(r) for r in c.execute("SELECT l.id,l.title,u.name seller FROM listings l JOIN users u ON u.id=l.user_id WHERE l.status='approved' AND l.closed_kind IS NULL AND (l.featured_until IS NULL OR l.featured_until<=?) ORDER BY l.id DESC LIMIT 40", (now,))]
                return self.send(200, {"max": int(cfg(c, "featured_max", 6)), "featured": fe, "recent": rc})
            if method == "POST" and path == "/api/admin/featured/settings":
                self.need(u, "admin")
                try: mx = int(self.body().get("max"))
                except (TypeError, ValueError): raise E(400, "الحد الأقصى غير صالح")
                if not 1 <= mx <= 12: raise E(400, "الحد الأقصى من 1 إلى 12")
                c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("featured_max", str(mx))); audit(c, u["id"], "settings.featured_max", None, {"max": mx}); c.commit(); return self.send(200, {"max": mx})
            m = re.fullmatch(r"/api/admin/listings/(\d+)/feature", path)
            if method == "POST" and m:  # تمييز إعلان منشور لعدد أيام (0 = إلغاء)؛ يُنتهي وحده، بحد أقصى للمميز المتزامن
                self.need(u, "admin", "staff"); lid = int(m[1])
                try: days = int(self.body().get("days"))
                except (TypeError, ValueError): raise E(400, "عدد الأيام غير صالح")
                if not 0 <= days <= 30: raise E(400, "عدد الأيام من 0 إلى 30")
                c.commit(); c.execute("BEGIN IMMEDIATE")
                try:
                    r = c.execute("SELECT status,closed_kind FROM listings WHERE id=?", (lid,)).fetchone(); now = int(time.time())
                    if not r: raise E(404, "غير موجود")
                    if days == 0:
                        c.execute("UPDATE listings SET featured_until=NULL WHERE id=?", (lid,)); audit(c, u["id"], "listing.unfeature", str(lid)); c.commit(); return self.send(200, {"featured": False})
                    if r["status"] != "approved" or r["closed_kind"]: raise E(409, "يمكن تمييز الإعلانات المنشورة المفتوحة فقط")
                    mx = int(cfg(c, "featured_max", 6))
                    if c.execute("SELECT COUNT(*) FROM listings WHERE status='approved' AND featured_until>? AND id!=?", (now, lid)).fetchone()[0] >= mx: raise E(409, "وصلت للحد الأقصى للإعلانات المميزة (%d)" % mx)
                    until = now + days * 86400; c.execute("UPDATE listings SET featured_until=? WHERE id=?", (until, lid)); audit(c, u["id"], "listing.feature", str(lid), {"days": days}); c.commit()
                    return self.send(200, {"featured": True, "featured_until": until})
                except E: c.rollback() if c.in_transaction else None; raise
            if method == "GET" and path == "/api/admin/listings":
                self.need(u, "admin", "staff")
                rows = [dict(r) for r in c.execute("SELECT l.*,u.name seller,u.phone seller_phone,(SELECT name_ar FROM categories WHERE id=l.category_id) category_name,(SELECT name_ar FROM regions WHERE id=l.region_id) region_name FROM listings l JOIN users u ON u.id=l.user_id WHERE l.status=? ORDER BY l.id", (q.get("status", ["pending"])[0],))]
                imgs = market.images_for(c, [r["id"] for r in rows])
                for row in rows: row["images"] = imgs.get(row["id"], [])
                return self.send(200, rows)
            m = re.fullmatch(r"/api/admin/listings/(\d+)/review", path)
            if method == "POST" and m:
                self.need(u, "admin", "staff"); d = self.body(); st = d.get("status")
                if st not in ("approved", "rejected"): raise E(400, "حالة غير صالحة")
                if st == "rejected" and not d.get("reason"): raise E(400, "اذكر سبب الرفض")
                owner = c.execute("SELECT user_id FROM listings WHERE id=? AND status='pending'", (int(m[1]),)).fetchone()
                mutate(c, "UPDATE listings SET status=?,reject_reason=? WHERE id=? AND status='pending'", (st, d.get("reason"), int(m[1])), "listings", int(m[1]), msg_state="الإعلان غير قيد المراجعة")
                audit(c, u["id"], "listing." + st, m[1], d); c.commit()
                if owner: _user_event_push(owner["user_id"], "market", "/market.html")
                return self.send(200, {"ok": True})
            sweep(c)
            NEXT = {"assigned": "heading_pickup", "heading_pickup": "picked_up", "picked_up": "heading_customer", "heading_customer": "arrived", "arrived": "awaiting_confirmation"}
            def ev(oid, frm, to): c.execute("INSERT INTO order_events(order_id,actor_id,from_status,to_status,at) VALUES(?,?,?,?,?)", (oid, u["id"], frm, to, int(time.time())))
            def courier():
                self.need(u); r = c.execute("SELECT * FROM couriers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone()
                if not r: raise E(403, "حساب المندوب غير معتمد")
                return r
            if method == "POST" and path == "/api/couriers/apply":
                self.need(u); d = self.body(); rid = d.get("region_id")
                if not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (rid,)).fetchone(): raise E(400, "المنطقة غير مفعّلة")
                vt = str(d.get("vehicle_type") or "motorcycle").strip()
                if not active_vehicle_type(c, vt): raise E(400, "نوع المركبة غير صالح أو غير مفعّل")
                docs = {}
                for kind, key in (("id_front", "id_front_file_id"), ("id_back", "id_back_file_id"), ("selfie", "selfie_file_id")):
                    if d.get(key) in (None, ""):
                        if kind != "selfie": raise E(400, "صورة البطاقة (الوجه والظهر) مطلوبة")
                        continue
                    fid = toint(d.get(key))
                    if not c.execute("SELECT 1 FROM files WHERE id=? AND owner_id=?", (fid, u["id"])).fetchone(): raise E(400, "ارفع المستند أولًا")
                    docs[kind] = fid
                if len(set(docs.values())) != len(docs): raise E(400, "كل مستند يحتاج صورة مختلفة")
                ex = c.execute("SELECT status,(SELECT COUNT(*) FROM courier_documents WHERE courier_id=couriers.user_id) nd FROM couriers WHERE user_id=?", (u["id"],)).fetchone(); now = int(time.time())
                if ex and not (ex["status"] == "rejected" or (ex["status"] == "pending" and not ex["nd"])): raise E(409, "طلبك مقدّم بالفعل")  # re-submission only after rejection, or to add missing documents to an old pending request
                if ex:
                    c.execute("UPDATE couriers SET status='pending',region_id=?,vehicle_type=?,review_reason=NULL WHERE user_id=?", (rid, vt, u["id"])); c.execute("DELETE FROM courier_documents WHERE courier_id=?", (u["id"],))
                else: c.execute("INSERT INTO couriers(user_id,region_id,vehicle_type,created_at) VALUES(?,?,?,?)", (u["id"], rid, vt, now))
                for kind, fid in docs.items(): c.execute("INSERT INTO courier_documents VALUES(?,?,?,?)", (u["id"], kind, fid, now))
                audit(c, u["id"], "courier.apply", str(u["id"]), {"documents": sorted(docs)}); c.commit(); return self.send(201, {"status": "pending"})
            if method == "GET" and path == "/api/admin/couriers":
                self.need(u, "admin")
                status = q.get("status", ["pending"])[0]
                term = str(q.get("q", [""])[0]).strip().casefold()
                sql = "SELECT c.*,u.name,u.phone,COALESCE(NULLIF(r.name_en,''),r.name_ar) AS region_name FROM couriers c JOIN users u ON u.id=c.user_id LEFT JOIN regions r ON r.id=c.region_id"
                params = ()
                if status != "all":
                    sql += " WHERE c.status=?"; params = (status,)
                sql += " ORDER BY c.created_at DESC"
                rows = [dict(r) for r in c.execute(sql, params)]
                if term:
                    rows = [r for r in rows if term in str(r.get("name") or "").casefold() or term in str(r.get("phone") or "").casefold() or term in str(r.get("user_id") or "")]
                for r in rows:
                    r["documents"] = [dict(x) for x in c.execute("SELECT kind,file_id,created_at FROM courier_documents WHERE courier_id=? ORDER BY kind", (r["user_id"],))]
                return self.send(200, rows)
            m = re.fullmatch(r"/api/admin/couriers/(\d+)/region", path)
            if method == "POST" and m:
                self.need(u, "admin")
                uid = int(m[1]); d = self.body()
                try: rid = int(d.get("region_id"))
                except (TypeError, ValueError): raise E(400, "اختر منطقة صالحة")
                region = c.execute("SELECT id,name_ar FROM regions WHERE id=? AND is_active=1", (rid,)).fetchone()
                if not region: raise E(400, "المنطقة غير موجودة أو غير مفعّلة")
                courier_row = c.execute("SELECT region_id FROM couriers WHERE user_id=?", (uid,)).fetchone()
                if not courier_row: raise E(404, "المندوب غير موجود")
                old_rid = courier_row["region_id"]
                if old_rid != rid:
                    c.execute("UPDATE couriers SET region_id=? WHERE user_id=?", (rid, uid))
                    audit(c, u["id"], "courier.region_update", str(uid), {"old_region_id": old_rid, "new_region_id": rid, "region_name": region["name_ar"]})
                    c.commit()
                return self.send(200, {"ok": True, "region_id": rid, "region_name": region["name_ar"]})
            m = re.fullmatch(r"/api/admin/couriers/(\d+)/vehicle-type", path)
            if method == "POST" and m:
                self.need(u, "admin"); uid = int(m[1]); vt = str(self.body().get("vehicle_type") or "").strip()
                if not active_vehicle_type(c, vt): raise E(400, "نوع المركبة غير صالح أو غير مفعّل")
                old = c.execute("SELECT vehicle_type FROM couriers WHERE user_id=?", (uid,)).fetchone()
                if not old: raise E(404, "المندوب غير موجود")
                if old["vehicle_type"] != vt:
                    c.execute("UPDATE couriers SET vehicle_type=? WHERE user_id=?", (vt, uid))
                    audit(c, u["id"], "courier.vehicle_type_update", str(uid), {"old": old["vehicle_type"], "new": vt}); c.commit()
                return self.send(200, {"ok": True, "vehicle_type": vt})
            if method == "GET" and path == "/api/vehicle-types":
                return self.send(200, [{**dict(r), "name": (r["name_en"] or r["name_ar"])} for r in c.execute("SELECT key,name_ar,name_en FROM vehicle_types WHERE is_active=1 ORDER BY sort")])  # name: الإنجليزي إن وُجد وإلا العربي
            if method == "GET" and path == "/api/admin/vehicle-types":
                self.need(u, "admin"); return self.send(200, [dict(r) for r in c.execute("SELECT * FROM vehicle_types ORDER BY sort")])
            if method == "POST" and path == "/api/admin/vehicle-types":
                self.need(u, "admin"); d = self.body(); vk = str(d.get("key") or "").strip(); vn = str(d.get("name_ar") or "").strip()
                if not re.fullmatch(r"[a-z0-9-]{2,30}", vk): raise E(400, "مفتاح النوع: حروف إنجليزية صغيرة وأرقام وشرطات (2-30)")
                if not vn: raise E(400, "اسم النوع مطلوب")
                if c.execute("SELECT 1 FROM vehicle_types WHERE key=?", (vk,)).fetchone(): raise E(409, "النوع موجود بالفعل")
                ns = c.execute("SELECT COALESCE(MAX(sort),0)+1 FROM vehicle_types").fetchone()[0]
                c.execute("INSERT INTO vehicle_types(key,name_ar,name_en,sort) VALUES(?,?,?,?)", (vk, vn[:80], opt_en(d.get("name_en"), 80), ns))
                audit(c, u["id"], "vehicle_type.add", vk, {"name_ar": vn, "name_en": opt_en(d.get("name_en"), 80)}); c.commit(); return self.send(201, {"ok": True})
            m = re.fullmatch(r"/api/admin/vehicle-types/([a-z0-9-]+)/rename", path)
            if method == "POST" and m:
                self.need(u, "admin"); d = self.body(); vn = str(d.get("name_ar") or "").strip()
                if not vn: raise E(400, "اسم النوع مطلوب")
                nen = opt_en(d.get("name_en"), 80) if "name_en" in d else c.execute("SELECT name_en FROM vehicle_types WHERE key=?", (m[1],)).fetchone()[0]
                if not c.execute("UPDATE vehicle_types SET name_ar=?,name_en=? WHERE key=?", (vn[:80], nen, m[1])).rowcount: raise E(404, "النوع غير موجود")
                audit(c, u["id"], "vehicle_type.rename", m[1], {"name_ar": vn, "name_en": nen}); c.commit(); return self.send(200, {"ok": True})
            m = re.fullmatch(r"/api/admin/vehicle-types/([a-z0-9-]+)/toggle", path)
            if method == "POST" and m:
                self.need(u, "admin")
                trow = c.execute("SELECT is_active FROM vehicle_types WHERE key=?", (m[1],)).fetchone()
                if not trow: raise E(404, "النوع غير موجود")
                if trow["is_active"] and c.execute("SELECT COUNT(*) FROM vehicle_types WHERE is_active=1").fetchone()[0] <= 1: raise E(409, "لا يمكن إيقاف آخر نوع مفعّل")
                nv = 0 if trow["is_active"] else 1
                c.execute("UPDATE vehicle_types SET is_active=? WHERE key=?", (nv, m[1]))
                audit(c, u["id"], "vehicle_type.toggle", m[1], {"is_active": nv}); c.commit(); return self.send(200, {"ok": True, "is_active": nv})
            m = re.fullmatch(r"/api/admin/couriers/(\d+)/review", path)
            if method == "POST" and m:
                self.need(u, "admin"); rd = self.body(); st = rd.get("status")
                if st not in ("approved", "suspended", "rejected"): raise E(400, "حالة غير صالحة")
                if st == "approved" and c.execute("SELECT COUNT(*) FROM courier_documents WHERE courier_id=? AND kind IN('id_front','id_back')", (int(m[1]),)).fetchone()[0] < 2: raise E(409, "لا يمكن الاعتماد قبل رفع صورة البطاقة (الوجه والظهر)")
                why = str(rd.get("reason", "")).strip()[:300] if st in ("rejected", "suspended") else ""  # optional note shown to the courier; cleared on approval
                prev = c.execute("SELECT status,is_available FROM couriers WHERE user_id=?", (int(m[1]),)).fetchone()
                if not c.execute("UPDATE couriers SET status=?,review_reason=? WHERE user_id=?", (st, why or None, int(m[1]))).rowcount: raise E(404, "غير موجود")
                c.execute("UPDATE users SET role=? WHERE id=? AND role IN('customer','courier')", ("courier" if st == "approved" else "customer", int(m[1])))
                det = {"reason": why} if why else {}
                if st == "suspended" and prev and prev["status"] == "approved" and prev["is_available"]:  # الأدمن هو من أوقفه وهو مستقبِل: نسجّل ذلك ليعود مفعّلًا عند إعادة الاعتماد (من ضغط «إيقاف» بنفسه لا يُسجَّل)
                    c.execute("UPDATE couriers SET is_available=0 WHERE user_id=?", (int(m[1]),)); det["was_receiving"] = 1
                if st == "approved" and prev and prev["status"] == "suspended" and not prev["is_available"]:
                    last = c.execute("SELECT detail FROM audit_log WHERE action='courier.suspended' AND target=? ORDER BY id DESC LIMIT 1", (m[1],)).fetchone()
                    try: was = bool(last and json.loads(last["detail"] or "null") and json.loads(last["detail"]).get("was_receiving"))
                    except (ValueError, AttributeError): was = False
                    if was: c.execute("UPDATE couriers SET is_available=1 WHERE user_id=?", (int(m[1]),)); det["receiving_restored"] = 1
                audit(c, u["id"], "courier." + st, m[1], det or None); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/admin/region-fees":
                self.need(u, "admin"); d = self.body()
                try:
                    fee = float(d.get("fee"))
                    if not (0 <= fee <= 100000): raise ValueError  # rejects NaN/inf/negative/absurd values
                    c.execute("INSERT INTO region_fees(region_id,fee) VALUES(?,?) ON CONFLICT(region_id) DO UPDATE SET fee=excluded.fee", (d.get("region_id"), fee))
                except (sqlite3.Error, TypeError, ValueError): raise E(400, "بيانات الرسوم غير صالحة")
                audit(c, u["id"], "fee.set", str(d.get("region_id")), d); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/admin/region-fees/delete":  # additive (قرار 6:02): حذف أجرة افتراضية لمنطقة
                self.need(u, "admin"); d = self.body()
                try: rid = int(d.get("region_id"))
                except (TypeError, ValueError): raise E(400, "بيانات غير صالحة")
                n = c.execute("DELETE FROM region_fees WHERE region_id=?", (rid,)).rowcount
                audit(c, u["id"], "fee.delete", str(rid), d); c.commit(); return self.send(200, {"ok": True, "deleted": n})
            if method == "POST" and path == "/api/delivery/orders":
                self.need(u); d = self.body()
                # قرار المالك 8 ديسمبر 2026 (استثناء صريح من «متلمسش لوجيك الدليفري»): الطلب ما يوصلش لمنطقة مش منطقة العميل.
                # منطقة الحساب هي الحاكمة: مفيش تحويل صامت لمنطقة تانية، ومفيش منطقة افتراضية، وأي اختلاف بيترفض برسالة مفهومة.
                rid = delivery_region_guard(c, u, d.get("region_id"))
                gla, gln = geo_pair(d.get("dropoff_lat"), d.get("dropoff_lng"))  # GPS للتحقق: لازم يكون جوه منطقة الطلب
                if gla is not None:
                    gps_region, _gd, _gs = resolve_region(c, gla, gln)
                    # GPS في منطقة تانية عن منطقة الطلب = رفض. GPS مش متحدد (unspecified/ambiguous) مش دليل اختلاف، فبيمشي.
                    if gps_region and int(gps_region["id"]) not in set(region_scope.scope(c, rid)):
                        raise E(400, "موقعك الجغرافي في منطقة تانية غير منطقة الطلب — الطلب لازم يكون في منطقتك", "DELIVERY_GPS_OUT_OF_REGION")
                vt = str(d.get("vehicle_type") or "motorcycle").strip()
                if not active_vehicle_type(c, vt): raise E(400, "نوع المركبة غير صالح أو غير مفعّل")
                # تحذير مش مانع (نفس مبدأ region_mismatch): مفيش مندوب معتمد بيغطي المنطقة، فالطلب هيفضل مستني.
                coverage_warning = None
                if not couriers_covering(c, rid, vt):
                    _rn = c.execute("SELECT COALESCE(NULLIF(name_en,''),name_ar) FROM regions WHERE id=?", (rid,)).fetchone()
                    coverage_warning = {"code": "NO_COURIER_COVERAGE", "region_id": int(rid), "region_name": _rn[0] if _rn else None}
                    errorlog.record(c, "server", path=path, endpoint=path, kind="warning", code="NO_COURIER_COVERAGE", http_status=201,
                                    method="POST", message=catalog_entry("NO_COURIER_COVERAGE")[1], severity="warning",
                                    user_id=u["id"], role=u["role"], region_id=int(rid), request_id=str(d.get("request_key") or "")[:64] or None)  # تحذير 2xx يتسجل بكوده (كان بيضيع)
                pk, dr = str(d.get("pickup_text", "")).strip(), str(d.get("dropoff_text", "")).strip()
                if len(pk) < 3 or len(dr) < 3: raise E(400, "عنوان الاستلام والتسليم مطلوبان")
                check_limit(c, "orders", u["id"], "لديك طلبات توصيل مفتوحة كثيرة، أكمل أو ألغِ بعضها أولًا")
                of = d.get("offer_fee")  # المرحلة 27: أجرة مقترحة من العميل — اختيارية؛ فارغ = التدفق القديم (المندوب يقترح بعد القبول)
                if of is None or (isinstance(of, str) and not of.strip()): of = None
                else:
                    try: of = round(float(of), 2)
                    except (TypeError, ValueError): raise E(400, "أجرة غير صالحة")
                    if not (0 < of <= 100000): raise E(400, "أجرة غير صالحة")  # يرفض NaN/inf/صفر/سالب/مبالغ فيه
                now = int(time.time()); cm = {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}; comm = float(cm.get("commission_value", 0)) * ((of if of is not None else 0) / 100 if cm.get("commission_type") == "percent" else 1)  # بلا أجرة افتراضية: العمولة النسبية تُحسب عند اقتراح الأجرة
                det = str(d.get("details", ""))[:1000]
                _hk = (self.headers.get("Idempotency-Key") or "").strip()
                if _hk and len(_hk) < idempotency.MIN_KEY: raise E(400, "Idempotency-Key لازم 8 حروف على الأقل")
                rk = str(d.get("request_key") or _hk or "").strip()[:64] or None  # client-generated per form submit: a retry or double-tap with the same key returns the same order (كمان هيدر Idempotency-Key الموحد)
                code = "%06d" % secrets.randbelow(10 ** 6); dla, dln = geo_pair(d.get("dropoff_lat"), d.get("dropoff_lng"))  # موقع التسليم اختياري (من GPS)؛ يراه المندوب بعد قبول الطلب فقط
                if rk:
                    dup = c.execute("SELECT id,status,delivery_code,pickup_text,dropoff_text,details,offer_fee,vehicle_type,dropoff_lat,dropoff_lng FROM delivery_orders WHERE customer_id=? AND request_key=?", (u["id"], rk)).fetchone()
                    if dup:
                        # نفس القاعدة في كل مسارات الإنشاء: نفس المحتوى = نفس الطلب، محتوى مختلف = 409 يحمل الطلب الأول
                        if _delivery_sig(pk, dr, det, of, vt, dla, dln) != _delivery_sig(dup["pickup_text"], dup["dropoff_text"], dup["details"], dup["offer_fee"], dup["vehicle_type"], dup["dropoff_lat"], dup["dropoff_lng"]):
                            return self.send(409, {"error": "طلبك الأول اتبعت فعلًا برقم %d (الحالة: %s). التفاصيل اللي بعتها دلوقتي مختلفة عنه، فماعملناش طلب جديد. لو عايز تعدّل، افتح الطلب رقم %d." % (dup["id"], _ORDER_STATUS_AR.get(dup["status"], dup["status"]), dup["id"]), "existing": {"id": dup["id"], "status": dup["status"], "delivery_code": dup["delivery_code"]}})
                        return self.send(200, {"id": dup["id"], "status": dup["status"], "delivery_code": dup["delivery_code"], "duplicate": True})
                cur = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,details,fee,commission,created_at,updated_at,search_started_at,delivery_code,request_key,dropoff_lat,dropoff_lng,fare_status,vehicle_type) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,'none',?)", (u["id"], rid, pk, dr, det, of if of is not None else 0, round(comm, 2), now, now, now, code, rk, dla, dln, vt))
                c.execute("UPDATE delivery_orders SET comm_type=?,comm_value=?,offer_fee=? WHERE id=?", (cm.get("commission_type", "fixed"), float(cm.get("commission_value", 0)), of, cur.lastrowid))
                ev(cur.lastrowid, None, "searching"); c.commit(); push_new_order(cur.lastrowid); return self.send(201, {"id": cur.lastrowid, "status": "searching", "delivery_code": code, **({"courier_coverage": coverage_warning} if coverage_warning else {})})  # لا سعر للعميل: الأجرة يقترحها المندوب بعد القبول
            if method == "GET" and path == "/api/delivery/orders":
                self.need(u); win = int(cfg(c, "search_timeout", 300)); rows = [dict(r, search_window=win) for r in c.execute("SELECT o.id,o.pickup_text,o.dropoff_text,CASE WHEN o.fare_status IN('proposed','approved') THEN o.fee END fee,o.offer_fee,o.fare_status,o.status,o.created_at,CASE WHEN o.search_started_at>0 THEN o.search_started_at ELSE o.created_at END search_started_at,CASE WHEN o.status IN " + ACTIVE + " THEN o.delivery_code END delivery_code,CASE WHEN o.fare_status IN('proposed','approved') THEN o.courier_id END courier_id,CASE WHEN o.fare_status IN('proposed','approved') OR (o.origin_type IN (?,?) AND o.status IN " + ACTIVE + ") THEN cu.name END courier_name,CASE WHEN o.status IN " + ACTIVE + " AND (o.fare_status='approved' OR o.origin_type IN (?,?)) THEN cu.phone END courier_phone,EXISTS(SELECT 1 FROM ratings r WHERE r.order_id=o.id) rated,COALESCE(sl.shop_status,po.status) shop_status,COALESCE(sl.shop_accepted_at,po.accepted_at) shop_accepted_at,COALESCE(sl.shop_ready_at,po.ready_at) shop_ready_at,COALESCE(sl.items_json,po.items_json) items_json,COALESCE(sl.items_total,po.items_total) items_total,COALESCE(sl.note,po.note) shop_note,COALESCE(sh.name_ar,pp.name_ar) shop_name,CASE WHEN po.id IS NOT NULL THEN 'pharmacy' END place_kind FROM delivery_orders o LEFT JOIN users cu ON cu.id=o.courier_id LEFT JOIN shop_delivery_links sl ON sl.order_id=o.id AND sl.kind='shop_order' LEFT JOIN shops sh ON sh.id=sl.shop_id LEFT JOIN product_orders po ON po.order_id=o.id LEFT JOIN providers pp ON pp.user_id=po.provider_id WHERE o.customer_id=? ORDER BY o.id DESC", (shop_delivery.ORDER, product_orders.ORIGIN, shop_delivery.ORDER, product_orders.ORIGIN, u["id"]))]
                for r in rows:  # م85: مراحل المحل لأوردرات المحلات فقط؛ باقي الأنواع لا تظهر لها هذه الحقول أصلًا
                    raw = r.pop("items_json"); sf = ("shop_status", "shop_accepted_at", "shop_ready_at", "items_total", "shop_note", "shop_name")
                    if r["shop_status"] is None:
                        for k in sf: r.pop(k)
                        r.pop("place_kind", None)
                        continue
                    try: its = json.loads(raw or "[]")
                    except ValueError: its = []
                    r["shop_items"] = [{"name": i.get("name"), "price": i.get("price"), "qty": i.get("qty"), "line_total": round(float(i.get("price") or 0) * int(i.get("qty") or 0), 2)} for i in its if isinstance(i, dict)]  # م86: أصناف الطلب وكمياتها وأثمانها (لقطة وقت الطلب)
                    r["delivery_fee"] = r["fee"]  # الأجرة تظهر فقط بعد اقتراح المندوب (نفس قاعدة fee)
                for r in rows:
                    if r.get("place_kind") is None: r.pop("place_kind", None)  # م87: «pharmacy» فقط لطلبات المنتجات من الصيدلية؛ لا يظهر في باقي الأنواع
                    if "items_total" in r: r["grand_total"] = round(float(r["items_total"] or 0) + float(r["fee"]), 2) if r["fee"] is not None else None
                return self.send(200, rows)  # م84: في أوردر المحل (shop_order) يظهر اسم المندوب ورقمه للعميل فور القبول (قبل موافقته على الأجرة)؛ باقي الأنواع كما هي
            m = re.fullmatch(r"/api/delivery/orders/(\d+)/fare/(approve|reject)", path)
            if method == "POST" and m:  # موافقة العميل على أجرة المندوب (شرط لبدء التوصيل) أو رفضها (يعود الطلب لباقي المناديب ولا يُعرض مجددًا لهذا المندوب)
                self.need(u); oid, act = int(m[1]), m[2]; d = self.body(); c.commit(); c.execute("BEGIN IMMEDIATE"); now = int(time.time())
                try:
                    o = c.execute("SELECT status,fare_status,fee,courier_id FROM delivery_orders WHERE id=? AND customer_id=?", (oid, u["id"])).fetchone()
                    if not o: raise E(404, "غير موجود")
                    if o["status"] != "assigned" or o["fare_status"] != "proposed": raise E(409, "لا توجد أجرة مقترحة بانتظار ردّك")
                    if act == "approve":
                        try: seen = float(d.get("fee"))
                        except (TypeError, ValueError): raise E(400, "أرسل الأجرة التي وافقت عليها")
                        if not math.isfinite(seen): raise E(400, "أجرة غير صالحة")
                        if abs(seen - o["fee"]) > 0.001: raise E(409, "تغيّرت الأجرة المقترحة، راجعها ثم وافق من جديد")  # المندوب عدّلها أثناء مراجعتك
                        if not c.execute("UPDATE delivery_orders SET fare_status='approved',updated_at=? WHERE id=? AND customer_id=? AND status='assigned' AND fare_status='proposed' AND fee=?", (now, oid, u["id"], o["fee"])).rowcount: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                        # الموافقة على الأجرة الأصلية تقفل أي قاومة مفتوحة على نفس الطلب (قرار المالك): القاومة ما تفضلش معلّقة
                        _ctr = c.execute("SELECT id,amount FROM fare_counters WHERE kind='delivery' AND order_id=? AND status='pending'", (oid,)).fetchone()
                        if _ctr: c.execute("UPDATE fare_counters SET status='declined' WHERE id=?", (_ctr["id"],))
                        if o["courier_id"]: shop_delivery._note(c, o["courier_id"], "order.fare_approved", "العميل وافق على الأجرة الأصلية", "الأجرة النهائية %s ج" % o["fee"], None, oid)  # نفس رسالة مسار الكارت: المندوب يشوف الأجرة النهائية في الإشعار مش بس تغيير حالة
                        audit(c, u["id"], "order.fare_approved", str(oid), {"fee": o["fee"], "courier_id": o["courier_id"], "closed_counter": (_ctr["id"] if _ctr else None), "counter_amount": (_ctr["amount"] if _ctr else None)}); c.commit()
                        if o["courier_id"]: order_update_push(o["courier_id"], oid)  # المندوب يعرف إن العميل وافق على السعر الأصلي ويشوف الأجرة النهائية
                        return self.send(200, {"fare_status": "approved", "fee": o["fee"]})
                    cid_ = o["courier_id"]
                    if not c.execute("UPDATE delivery_orders SET status='searching',courier_id=NULL," + fare_reset_sql(c, oid) + ",updated_at=?,search_started_at=? WHERE id=? AND customer_id=? AND status='assigned' AND fare_status='proposed'", (now, now, oid, u["id"])).rowcount: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                    c.execute("UPDATE order_offers SET status='rejected',responded_at=? WHERE order_id=? AND courier_id=?", (now, oid, cid_))  # يستبعده من كل مسارات العرض والتنبيه
                    c.execute("DELETE FROM order_offers WHERE order_id=? AND courier_id!=? AND status IN('lost','offered','expired')", (oid, cid_))  # باقي المناديب يرون الطلب من جديد
                    ev(oid, "assigned", "searching"); audit(c, u["id"], "order.fare_rejected", str(oid), {"fee": o["fee"], "courier_id": cid_}); c.commit(); push_new_order(oid); return self.send(200, {"status": "searching"})
                except E: c.rollback() if c.in_transaction else None; raise
            m = re.fullmatch(r"/api/delivery/orders/(\d+)/(cancel|confirm)", path)
            if method == "POST" and m:
                self.need(u); oid, act = int(m[1]), m[2]; o = c.execute("SELECT * FROM delivery_orders WHERE id=? AND customer_id=?", (oid, u["id"])).fetchone()
                if not o: raise E(404, "غير موجود")
                ok_from, to = (("searching", "assigned", "heading_pickup"), "cancelled") if act == "cancel" else (("awaiting_confirmation",), "completed")
                if not c.execute("UPDATE delivery_orders SET status=?,updated_at=? WHERE id=? AND status IN (%s)" % ",".join("?" * len(ok_from)), (to, int(time.time()), oid, *ok_from)).rowcount: raise E(409, "لا يمكن تنفيذ ذلك في الحالة الحالية")
                ev(oid, o["status"], to)
                if act == "confirm" and o["commission"] > 0: c.execute("INSERT OR IGNORE INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (o["courier_id"], "commission", -o["commission"], "order", oid, int(time.time())))
                pid_ = provider_delivery.on_completed(c, oid) if act == "confirm" else None  # إشعار الصيدلية صاحبة الطلب + إغلاق الروشتة (كل مسارات الإتمام)
                c.commit();
                if act == "cancel": push_stop_order(oid)
                elif pid_: provider_delivery.after_completed(pid_, oid)
                return self.send(200, {"status": to})
            if method == "POST" and path in ("/api/courier/heartbeat", "/api/courier/online"):
                cr = courier(); now = int(time.time()); bd = self.body(); on = bd.get("online") if path.endswith("online") else None
                if path.endswith("online") and not isinstance(on, bool): raise E(400, "حدد الاتصال true أو false")
                # {"resume": true} (panel just opened, e.g. from a push) is the same as a plain heartbeat: it refreshes last_seen (the technical connection) whatever its age. is_available (the standing "receiving orders" choice) is never changed here: only /courier/online writes it.
                if on is None: c.execute("UPDATE couriers SET last_seen=? WHERE user_id=? AND is_available=1", (now, u["id"]))  # الاتصال التقني يتجدد لمن استقباله مفعّل فقط؛ المتوقف لا يُلمس
                else:
                    c.execute("UPDATE couriers SET is_available=?,last_seen=? WHERE user_id=?", (1 if on else 0, now, u["id"]))
                    if not on: c.execute("UPDATE order_offers SET status='expired',responded_at=? WHERE courier_id=? AND status='offered'", (now, u["id"]))
                    audit(c, u["id"], "courier.online" if on else "courier.offline", str(u["id"]))
                cr = c.execute("SELECT * FROM couriers WHERE user_id=?", (u["id"],)).fetchone()
                c.commit(); return self.send(200, {"online": is_online(c, cr), "receiving": bool(cr["is_available"])})
            if method == "POST" and path == "/api/push/state":  # public on purpose: sw.js cannot read the login token. Keyed by the device's own push endpoint; answers with a COUNT only
                ep = str(self.body().get("endpoint", "")).strip(); r = c.execute("SELECT user_id FROM push_subs WHERE endpoint=?", (ep,)).fetchone() if 0 < len(ep) <= 600 else None
                # رد الصيدلية على استفسار دواء (kind='medical.inquiry') بقى بيوقّظ الجهاز كمان — لازم يتعدّ هنا، وإلا sw.js ما يلاقيش حاجة فيعرض «لا توجد طلبات متاحة الآن» بدل تنبيه طبي.
                # قائمة أنواع صريحة (مش 'medical.%'): أي نوع طبي جديد ما يتحسبش تلقائي فيعدّ/يزعج من غير قرار.
                medical = c.execute("SELECT COUNT(*) FROM notifications WHERE user_id=? AND read_at IS NULL AND (kind LIKE 'rx.%' OR kind IN ('medical.inquiry'))", (r["user_id"],)).fetchone()[0] if r else 0
                orders = c.execute("SELECT COUNT(*) FROM notifications WHERE user_id=? AND read_at IS NULL AND kind='provider.product_order'", (r["user_id"],)).fetchone()[0] if r else 0  # م87: طلبات منتجات جديدة عند الصيدلية (عدد فقط)
                rx_row = c.execute("SELECT ref_id FROM notifications WHERE user_id=? AND read_at IS NULL AND kind LIKE 'rx.%' AND ref_type='prescription' AND ref_id IS NOT NULL ORDER BY id DESC LIMIT 1", (r["user_id"],)).fetchone() if r else None
                rx_url = ("/pharmacy.html#rx=%d" % int(rx_row[0])) if (rx_row and c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (r["user_id"],)).fetchone()) else None  # لينك بناء للسيرفر: الإشعار يفتح الروشتة نفسها (البوش نفسه يفضل بلا بيانات)
                return self.send(200, {"pending": push_pending(c, r["user_id"]) if r else 0, "chat": chat.unread_total(c, r["user_id"]) if r else 0,
                                       "medical": medical, "orders": orders, "rx_url": rx_url, "courier": bool(r and c.execute("SELECT 1 FROM couriers WHERE user_id=? AND status='approved'", (r["user_id"],)).fetchone())})  # counts/flags only, never data
            if method == "GET" and path == "/api/push/key":  # Phase 4: any logged-in user (chat wake-ups); same VAPID key as the courier route
                self.need(u); return self.send(200, {"key": vapid_keys(c)[1]})
            if method == "POST" and path == "/api/push/subscribe":
                self.need(u); ep = str(self.body().get("endpoint", "")).strip()
                if not push_endpoint_ok(ep): raise E(400, "عنوان الإشعارات غير صالح")
                if c.execute("SELECT COUNT(*) FROM push_subs WHERE user_id=? AND endpoint!=?", (u["id"], ep)).fetchone()[0] >= 5: raise E(400, "عدد الأجهزة المسجلة للإشعارات كبير")
                c.execute("INSERT INTO push_subs VALUES(?,?,?) ON CONFLICT(endpoint) DO UPDATE SET user_id=excluded.user_id", (ep, u["id"], int(time.time()))); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/push/unsubscribe":
                self.need(u); c.execute("DELETE FROM push_subs WHERE endpoint=? AND user_id=?", (str(self.body().get("endpoint", "")), u["id"])); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/courier/push/key":
                courier(); return self.send(200, {"key": vapid_keys(c)[1]})
            if method == "POST" and path == "/api/courier/push/subscribe":
                courier(); ep = str(self.body().get("endpoint", "")).strip()
                if not push_endpoint_ok(ep): raise E(400, "عنوان الإشعارات غير صالح")
                if c.execute("SELECT COUNT(*) FROM push_subs WHERE user_id=? AND endpoint!=?", (u["id"], ep)).fetchone()[0] >= 5: raise E(400, "عدد الأجهزة المسجلة للإشعارات كبير")
                c.execute("INSERT INTO push_subs VALUES(?,?,?) ON CONFLICT(endpoint) DO UPDATE SET user_id=excluded.user_id", (ep, u["id"], int(time.time()))); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/courier/push/unsubscribe":
                courier(); c.execute("DELETE FROM push_subs WHERE endpoint=? AND user_id=?", (str(self.body().get("endpoint", "")), u["id"])); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/courier/status":
                self.need(u); cr = c.execute("SELECT * FROM couriers WHERE user_id=?", (u["id"],)).fetchone()
                if not cr: raise E(404, "لا يوجد طلب انضمام")
                bal, free = wallet_free(c, u["id"]); why = []
                if cr["status"] != "approved": why.append({"pending": "حسابك قيد المراجعة", "suspended": "حسابك موقوف", "rejected": "طلب انضمامك مرفوض"}[cr["status"]])
                else:
                    if not cr["is_available"]: why.append("استقبال الطلبات متوقف")
                    elif not is_online(c, cr): why.append("لا توجد إشارة اتصال حديثة من التطبيق")
                    cs = {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}; need = float(cs.get("commission_value", 0)) if cs.get("commission_type") != "percent" else 0
                    if need > 0 and free < need: why.append("رصيدك غير كافٍ لعمولة الطلبات")
                    if not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (cr["region_id"],)).fetchone(): why.append("منطقة تغطيتك غير مفعّلة")
                return self.send(200, {"status": cr["status"], "online": cr["status"] == "approved" and is_online(c, cr), "receiving": bool(cr["is_available"]), "balance": bal, "available_balance": free, "reasons": why, "region_id": cr["region_id"],
                    "review_reason": cr["review_reason"] if cr["status"] in ("rejected", "suspended") else None, "user_id": u["id"], "has_avatar": bool(cr["avatar_file_id"]),
                    "has_documents": c.execute("SELECT COUNT(*) FROM courier_documents WHERE courier_id=? AND kind IN('id_front','id_back')", (u["id"],)).fetchone()[0] >= 2})
            if method == "GET" and path == "/api/courier/available":
                cr = courier(); now = int(time.time())
                # قرار المالك (7 ديسمبر 2026): النبضة/آخر ظهور مؤشر للوحة الإدارة إن المندوب فاتح التطبيق — مش بوابة لاستقبال الطلبات.
                # نفس القرار مطبَّق في مسار السلة (cart.py:827-833): البوابة الباقية هي is_available + الاعتماد (courier() فوق) + المنطقة + الرصيد.
                # القبول لسه بيشترط presence عبر offline_reason في /courier/orders/<id>/accept — العرض بيتعمل للمتاح، والقبول محتاج فتح التطبيق.
                if not cr["is_available"]:
                    c.commit(); rs_ = offline_reason(c, cr)
                    if q.get("why", [""])[0] == "1": return self.send(200, {"items": [], "reason": rs_[0], "message": rs_[1]})  # opt-in (?why=1): old clients keep getting a bare []
                    return self.send(200, [])
                ttl, win = int(cfg(c, "offer_timeout", 30)), int(cfg(c, "search_timeout", 300)); fresh = "(CASE WHEN o.search_started_at>0 THEN o.search_started_at ELSE o.created_at END)>?"
                c.execute("UPDATE order_offers SET status='expired',responded_at=? WHERE status='offered' AND offered_at<=?", (now, now - ttl))
                c.execute("UPDATE order_offers SET status='offered',offered_at=?,responded_at=NULL,rounds=rounds+1 WHERE courier_id=? AND status='expired' AND order_id IN (SELECT o.id FROM delivery_orders o WHERE o.status='searching' AND " + fresh + " AND o.vehicle_type=?)", (now, u["id"], now - win, cr["vehicle_type"]))  # re-search: unanswered offers are re-offered until the search window ends
                bal, free = wallet_free(c, u["id"])
                for o in c.execute("SELECT o.id,o.commission FROM delivery_orders o WHERE o.status='searching' AND o.customer_id!=? AND o.vehicle_type=? AND (o.region_id IN " + COVER + " OR o.region_id IN " + COVER_REV + ") AND " + fresh + " AND o.id NOT IN (SELECT order_id FROM order_offers WHERE courier_id=?)", (u["id"], cr["vehicle_type"], cr["region_id"], cr["region_id"], now - win, u["id"])).fetchall():
                    if free >= o["commission"]: c.execute("INSERT OR IGNORE INTO order_offers(order_id,courier_id,status,offered_at) VALUES(?,?,'offered',?)", (o["id"], u["id"], now))
                for o in c.execute("SELECT o.id,o.commission,o.region_id,o.search_started_at,o.created_at FROM delivery_orders o WHERE o.status='searching' AND o.courier_id IS NULL AND o.customer_id!=? AND o.vehicle_type=? AND " + fresh + " AND o.id NOT IN (SELECT order_id FROM order_offers WHERE courier_id=?)", (u["id"], cr["vehicle_type"], now - win, u["id"])).fetchall():  # المرحلة 64: التوسّع للمناطق المجاورة
                    if free >= o["commission"] and can_extend(c, cr["region_id"], o, now): c.execute("INSERT OR IGNORE INTO order_offers(order_id,courier_id,status,offered_at) VALUES(?,?,'offered',?)", (o["id"], u["id"], now))
                c.commit()
                # قايمة العروض بنفس شرط القبول بالظبط: منطقة تغطية المندوب (هو + آباؤه + أبناؤه) أو توسّع للمجاورة.
                # كان الاستعلام بلا شرط منطقة خالص: مندوب اتنقل من منطقة 3 لـ23 فضل شايف عرض منطقة 3 في القايمة والقبول بيرجّع 409 «لم يعد متاحًا».
                _cov = {r[0] for r in c.execute("SELECT id FROM " + COVER, (cr["region_id"],))} | {r[0] for r in c.execute("SELECT id FROM " + COVER_REV, (cr["region_id"],))}
                def _in_scope(o): return o["region_id"] in _cov or can_extend(c, cr["region_id"], o, now)
                rows = []
                for _r in [dict(r) for r in c.execute("SELECT o.id,o.origin_type,o.region_id,COALESCE(NULLIF(rg.name_en,''),rg.name_ar) region_name,o.offer_fee,o.created_at,o.vehicle_type,o.search_started_at,f.offered_at+? - ? expires_in,0 taken FROM order_offers f JOIN delivery_orders o ON o.id=f.order_id JOIN regions rg ON rg.id=o.region_id WHERE f.courier_id=? AND f.status='offered' AND o.status='searching' ORDER BY o.id", (ttl, now, u["id"]))]:
                    if not _in_scope(_r): continue  # عرض من منطقة المندوب سابها: ما يظهرش أصلًا بدل ما القبول يفشل بـ409
                    _r.pop("search_started_at", None); rows.append(_r)
                for _r in [dict(r) for r in c.execute("SELECT o.id,o.region_id,COALESCE(NULLIF(rg.name_en,''),rg.name_ar) region_name,NULL offer_fee,o.created_at,o.search_started_at,0 expires_in,1 taken FROM order_offers f JOIN delivery_orders o ON o.id=f.order_id JOIN regions rg ON rg.id=o.region_id WHERE f.courier_id=? AND f.status='lost' AND f.responded_at>?", (u["id"], now - 60))]:
                    if not _in_scope(_r): continue  # «اتأخد» لعرض خارج تغطيته الحالية = معلومة غلط
                    _r.pop("search_started_at", None); rows.append(_r)
                for r in rows:
                    if r.get("origin_type") is None: r.pop("origin_type", None)
                return self.send(200, rows)
            m = re.fullmatch(r"/api/courier/orders/(\d+)/accept", path)
            if method == "POST" and m:
                courier(); oid = int(m[1]); d_acc = self.body(); counter = bool(d_acc.get("counter")); c.commit(); c.execute("BEGIN IMMEDIATE"); now = int(time.time())  # one writer at a time: the first successful UPDATE wins
                try:
                    cr = c.execute("SELECT * FROM couriers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone()  # re-checked inside the lock
                    if not cr: raise E(403, "حساب المندوب غير معتمد")
                    rs_ = offline_reason(c, cr)
                    if rs_: raise E(403, rs_[1])  # still 403, but the message now says which of the two causes it is
                    bal, free = wallet_free(c, u["id"])
                    need_ = c.execute("SELECT fee,commission,customer_id,region_id,comm_type,comm_value,offer_fee,origin_type,search_started_at,created_at,vehicle_type,fare_status FROM delivery_orders WHERE id=?", (oid,)).fetchone()
                    if not need_: raise E(404, "غير موجود")
                    ext_ = 1 if can_extend(c, cr["region_id"], need_, now) else 0  # المرحلة 64: مندوب منطقة مجاورة بعد التوسّع
                    dflt = None; cm_ = need_["commission"]  # قرار 6:02: بلا أجرة افتراضية من المنطقة — الأجرة تظهر فقط لو العميل حددها أو المندوب اقترحها
                    if need_["offer_fee"] is not None: dflt = {"fee": need_["offer_fee"]}; cm_ = commission_for(c, need_["offer_fee"], need_["comm_type"], need_["comm_value"])  # المرحلة 27: السعر المرجعي هو سعر العميل لا الافتراضي  # الأجرة الافتراضية الحالية للمنطقة (الإدارة قد تكون عدّلتها بعد إنشاء الطلب)
                    pk_ = need_["origin_type"] in PICKUP_KINDS
                    if pk_: dflt = None; cm_ = need_["commission"]
                    if need_["customer_id"] == u["id"]: raise E(403, "لا يمكنك قبول طلب أنشأته بنفسك")
                    if need_["vehicle_type"] != cr["vehicle_type"]: raise E(409, "هذا الطلب يحتاج نوع مركبة مختلف عن مركبتك")
                    if free < cm_: raise E(402, "رصيدك غير كافٍ لقبول هذا الطلب")
                    mine = c.execute("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", (oid, u["id"])).fetchone()
                    if mine and mine[0] == "rejected": raise E(409, "رفضت هذا الطلب سابقًا")
                    n = c.execute("UPDATE delivery_orders SET status='assigned',courier_id=?,updated_at=? WHERE id=? AND status='searching' AND courier_id IS NULL AND vehicle_type=? AND (region_id IN " + COVER + " OR region_id IN " + COVER_REV + " OR ?=1)", (u["id"], now, oid, cr["vehicle_type"], cr["region_id"], cr["region_id"], ext_)).rowcount
                    if not n:
                        c.execute("UPDATE order_offers SET status='lost',responded_at=? WHERE order_id=? AND courier_id=? AND status IN('offered','expired')", (now, oid, u["id"])); c.commit(); raise E(409, "الطلب لم يعد متاحًا")
                    c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at,responded_at) VALUES(?,?,'accepted',?,?) ON CONFLICT(order_id,courier_id) DO UPDATE SET status='accepted',responded_at=excluded.responded_at", (oid, u["id"], now, now))
                    c.execute("UPDATE order_offers SET status='lost',responded_at=? WHERE order_id=? AND courier_id!=? AND status IN('offered','expired')", (now, oid, u["id"]))
                    if dflt: c.execute("UPDATE delivery_orders SET fee=?,commission=? WHERE id=?", (dflt["fee"], cm_, oid))
                    direct = need_["fare_status"] == "approved" or pk_ or (need_["offer_fee"] is not None and not counter)  # الأجرة محسومة سلفًا (العميل حددها أو طلب استلام) ← قبول مباشر؛ غير كده: المندوب يقترح والعميل يوافق
                    c.execute("UPDATE delivery_orders SET fare_status=? WHERE id=?", ("approved" if direct else "draft", oid))  # draft: المندوب يرى الأجرة المرجعية ويعدّلها ثم يرسلها للعميل
                    if direct: audit(c, u["id"], "order.fare_accepted_offer", str(oid), {"fee": need_["offer_fee"]})
                    ev(oid, "searching", "assigned"); c.commit(); push_stop_order(oid); order_update_push(need_["customer_id"], oid); return self.send(200, {"ok": True, "fee": dflt["fee"] if dflt else None, "fare_status": "approved" if direct else "draft"})
                except E: c.rollback() if c.in_transaction else None; raise
            m = re.fullmatch(r"/api/courier/orders/(\d+)/reject", path)
            if method == "POST" and m:
                courier(); oid = int(m[1]); now = int(time.time())
                if not c.execute("SELECT 1 FROM delivery_orders WHERE id=? AND status='searching'", (oid,)).fetchone(): raise E(409, "الطلب لم يعد متاحًا")
                c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at,responded_at) VALUES(?,?,'rejected',?,?) ON CONFLICT(order_id,courier_id) DO UPDATE SET status='rejected',responded_at=excluded.responded_at WHERE status IN('offered','expired')", (oid, u["id"], now, now))
                c.commit(); return self.send(200, {"ok": True})  # the order stays searching for every other eligible courier
            m = re.fullmatch(r"/api/courier/orders/(\d+)/handover", path)
            if method == "POST" and m:
                courier(); oid = int(m[1]); o = c.execute("SELECT status,delivery_code,customer_id FROM delivery_orders WHERE id=? AND courier_id=?", (oid, u["id"])).fetchone()
                if not o: raise E(404, "غير موجود")
                if o["status"] != "awaiting_confirmation": raise E(409, "الطلب ليس بانتظار التأكيد")
                key = "otp|%d" % oid
                if throttled(c, key, 5, 900): raise E(429, "محاولات كثيرة، اطلب من العميل التأكيد من تطبيقه")
                if not o["delivery_code"] or not secrets.compare_digest(str(self.body().get("code", "")).strip(), o["delivery_code"]): note_fail(c, key); raise E(403, "رمز التسليم غير صحيح")
                if not c.execute("UPDATE delivery_orders SET status='completed',updated_at=? WHERE id=? AND status='awaiting_confirmation'", (int(time.time()), oid)).rowcount: raise E(409, "تم إغلاق الطلب")
                ev(oid, "awaiting_confirmation", "completed"); charge_commission(c, oid); audit(c, u["id"], "order.otp_complete", str(oid)); pid_ = provider_delivery.on_completed(c, oid); c.commit(); order_update_push(o["customer_id"], oid); provider_delivery.after_completed(pid_, oid); return self.send(200, {"status": "completed"})
            m = re.fullmatch(r"/api/delivery/orders/(\d+)/retry", path)
            if method == "POST" and m:
                self.need(u); oid = int(m[1]); now = int(time.time())
                if not c.execute("UPDATE delivery_orders SET search_started_at=?,updated_at=? WHERE id=? AND customer_id=? AND status='searching'", (now, now, oid, u["id"])).rowcount: raise E(409, "لا يمكن إعادة البحث لهذا الطلب")
                c.execute("DELETE FROM order_offers WHERE order_id=?", (oid,)); audit(c, u["id"], "order.retry_search", str(oid)); c.commit(); push_new_order(oid); return self.send(200, {"status": "searching"})
            if method == "GET" and path == "/api/courier/orders":
                courier(); rows = [dict(r) for r in c.execute("SELECT o.origin_type,o.region_id,o.fare_status,o.offer_fee,o.id,o.pickup_text,o.dropoff_text,o.details,o.fee,o.status,CASE WHEN o.status IN " + ACTIVE + " THEN cu.name END customer_name,CASE WHEN o.status IN " + ACTIVE + " THEN cu.phone END customer_phone,CASE WHEN o.status IN " + ACTIVE + " THEN o.dropoff_lat END dropoff_lat,CASE WHEN o.status IN " + ACTIVE + " THEN o.dropoff_lng END dropoff_lng,CASE WHEN o.status IN " + ACTIVE + " AND o.origin_type IN (?,?) THEN o.pd_cust_phone END pd_cust_phone,CASE WHEN o.status IN " + ACTIVE + " AND o.origin_type IN (?,?) THEN o.pd_price END pd_price,CASE WHEN o.status IN " + ACTIVE + " AND o.origin_type IN (?,?) THEN o.pd_note END pd_note FROM delivery_orders o JOIN users cu ON cu.id=o.customer_id WHERE o.courier_id=? ORDER BY o.id DESC", (*PICKUP_KINDS, *PICKUP_KINDS, *PICKUP_KINDS, u["id"]))]  # phase-74: تفاصيل طلب الصيدلية (رقم العميل/السعر/ملاحظة) للمندوب المقبول فقط وطالما الطلب نشط
                for r in rows:
                    if r.get("origin_type") is None: r.pop("origin_type", None)
                    if r["fare_status"] != "approved": r["pd_cust_phone"] = r["pd_price"] = r["pd_note"] = None
                    for k_ in ("pd_cust_phone", "pd_price", "pd_note"):
                        if r.get(k_) is None: r.pop(k_, None)  # الطلبات العادية والبيانات الفارغة: نفس شكل الاستجابة القديم
                    f = region_fee(c, r.pop("region_id"))
                    if r["fare_status"] not in ("proposed", "approved"): r["fee"] = r["offer_fee"]  # أجرة العميل المقترحة تظهر للمندوب كمرجع (offer_fee)؛ وبلا اقتراح = بلا رقم (قرار 6:02: لا أجرة افتراضية)
                    if r["fare_status"] != "approved": r["customer_name"] = r["customer_phone"] = r["dropoff_lat"] = r["dropoff_lng"] = None  # بيانات العميل لا تُكشف قبل موافقته على الأجرة
                return self.send(200, rows)
            m = re.fullmatch(r"/api/courier/orders/(\d+)/fare", path)
            if method == "POST" and m:  # المندوب يرسل الأجرة للعميل (الافتراضية أو معدّلة ضمن حدّي المنطقة). الحدود تُفحص هنا على الخادم دائمًا.
                courier(); oid = int(m[1]); d = self.body()
                try: fee = round(float(d.get("fee")), 2)
                except (TypeError, ValueError): raise E(400, "أجرة غير صالحة")
                if not math.isfinite(fee): raise E(400, "أجرة غير صالحة")
                c.commit(); c.execute("BEGIN IMMEDIATE")
                try:
                    o = c.execute("SELECT region_id,status,fare_status,commission,comm_type,comm_value,customer_id FROM delivery_orders WHERE id=? AND courier_id=?", (oid, u["id"])).fetchone()
                    if not o: raise E(404, "غير موجود")
                    if o["status"] != "assigned" or o["fare_status"] not in ("draft", "proposed"): raise E(409, "لا يمكن تعديل الأجرة في الحالة الحالية")
                    if not (0 < fee <= 100000): raise E(400, "أجرة غير صالحة")  # بلا حدود أدنى/أقصى لكل منطقة (مناطق غير مضافة)؛ العميل هو من يوافق أو يرفض
                    comm = commission_for(c, fee, o["comm_type"], o["comm_value"]); free = wallet_free(c, u["id"])[1]  # free يخصم عمولة هذا الطلب القديمة المحجوزة، فنضيفها قبل المقارنة
                    if free + o["commission"] < comm:
                        if o["fare_status"] == "proposed": raise E(402, "رصيدك غير كافٍ لعمولة هذه الأجرة الجديدة؛ أجرتك السابقة ما زالت قائمة عند العميل")  # a fare is already with the customer: refuse the raise, keep it
                        # first fare (draft) refused for balance: the order must not sit assigned to him with no fare. Release it back to searching and don't re-offer it to him.
                        now_ = int(time.time())
                        if not c.execute("UPDATE delivery_orders SET status='searching',courier_id=NULL,fare_status='none',updated_at=?,search_started_at=? WHERE id=? AND courier_id=? AND status='assigned' AND fare_status='draft'", (now_, now_, oid, u["id"])).rowcount: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                        c.execute("DELETE FROM order_offers WHERE order_id=?", (oid,)); c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at,responded_at) VALUES(?,?,'rejected',?,?)", (oid, u["id"], now_, now_))
                        audit(c, u["id"], "order.fare_refused_balance", str(oid), {"fee": fee, "commission": comm}); ev(oid, "assigned", "searching"); c.commit(); push_new_order(oid)
                        return self.send(402, {"error": "رصيدك غير كافٍ لعمولة هذه الأجرة (العمولة %s ج). تم تحرير الطلب وعاد للبحث عن مندوب آخر" % comm, "released": True, "commission": comm})
                    if not c.execute("UPDATE delivery_orders SET fee=?,commission=?,fare_status='proposed',updated_at=? WHERE id=? AND courier_id=? AND status='assigned' AND fare_status IN('draft','proposed')", (fee, comm, int(time.time()), oid, u["id"])).rowcount: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                    audit(c, u["id"], "order.fare_propose", str(oid), {"fee": fee}); c.commit(); order_update_push(o["customer_id"], oid); return self.send(200, {"fee": fee, "fare_status": "proposed"})
                except E: c.rollback() if c.in_transaction else None; raise
            m = re.fullmatch(r"/api/courier/orders/(\d+)/(status|release)", path)
            if method == "POST" and m:
                courier(); oid = int(m[1]); o = c.execute("SELECT status,fare_status,origin_type,customer_id FROM delivery_orders WHERE id=? AND courier_id=?", (oid, u["id"])).fetchone()
                if not o: raise E(404, "غير موجود")
                if m[2] == "release":
                    if o["status"] not in ("assigned", "heading_pickup"): raise E(409, "لا يمكن التخلي عن الطلب بعد الاستلام")
                    now = int(time.time())
                    if not c.execute("UPDATE delivery_orders SET status='searching',courier_id=NULL,fare_status='none',updated_at=?,search_started_at=? WHERE id=? AND courier_id=? AND status IN('assigned','heading_pickup')", (now, now, oid, u["id"])).rowcount: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")  # لا نُحيي طلبًا ألغاه العميل في نفس اللحظة
                    c.execute("DELETE FROM order_offers WHERE order_id=?", (oid,)); ev(oid, o["status"], "searching"); c.commit(); push_new_order(oid); return self.send(200, {"status": "searching"})  # push: وإلا لا يعلم بقية المناديب بالطلب المُعاد
                to = (provider_delivery.NEXT if o["origin_type"] in PICKUP_KINDS else NEXT).get(o["status"])
                if not to or self.body().get("to") != to: raise E(409, "انتقال غير مسموح")
                if o["fare_status"] != "approved": raise E(409, "لا يمكن بدء التوصيل قبل موافقة العميل على الأجرة")
                if not c.execute("UPDATE delivery_orders SET status=?,updated_at=? WHERE id=? AND courier_id=? AND status=?", (to, int(time.time()), oid, u["id"], o["status"])).rowcount: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")  # لا نكتب فوق إلغاء/اعتراض حدث بالتوازي
                ev(oid, o["status"], to)
                if to in ("awaiting_confirmation", "completed") or (to == "picked_up" and o["origin_type"] in PICKUP_KINDS): charge_commission(c, oid)  # الطلبات العادية تُحصّل عند التأكيد؛ طلب الصيدلية عند الاستلام من الصيدلية (picked_up) — م2: التسليم للعميل بعدها لا يعيد التحصيل (charge_commission idempotent)
                c.commit(); order_update_push(o["customer_id"], oid); return self.send(200, {"status": to})
            if method == "POST" and path == "/api/admin/features":
                self.need(u, "admin"); d = self.body()
                if "products" in d and not isinstance(d.get("products"), bool): raise E(400, "قيمة غير صالحة")
                if "labs" in d and not isinstance(d.get("labs"), bool): raise E(400, "قيمة غير صالحة")
                if "products_global_list" in d and not isinstance(d.get("products_global_list"), bool): raise E(400, "قيمة غير صالحة")
                if "products" not in d and "labs" not in d and "products_global_list" not in d: raise E(400, "لا يوجد ما يُحفظ")
                if "products_global_list" in d:
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("products_global_list", "1" if d["products_global_list"] else "0"))
                    audit(c, u["id"], "settings.products_global_list", None, {"products_global_list": d["products_global_list"]})
                if "products" in d:
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("products_enabled", "1" if d["products"] else "0"))
                    audit(c, u["id"], "settings.products_enabled", None, {"products": d["products"]})
                if "labs" in d:
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("labs_enabled", "1" if d["labs"] else "0"))
                    audit(c, u["id"], "settings.labs_enabled", None, {"labs": d["labs"]})
                c.commit(); r = c.execute("SELECT value FROM settings WHERE key='labs_enabled'").fetchone()
                return self.send(200, {"products": bool(c.execute("SELECT 1 FROM settings WHERE key='products_enabled' AND value='1'").fetchone()), "labs": True if r is None else str(r[0]) == "1", "products_global_list": bool(c.execute("SELECT 1 FROM settings WHERE key='products_global_list' AND value='1'").fetchone())})

            if path == "/api/home-campaigns" and method == "GET":
                today = home_campaign_today().isoformat()
                # فلترة المنطقة: region_id صريح، وإلا من الإحداثيات (GPS)، وإلا منطقة الحساب؛
                # بلا منطقة معروفة = الإعلانات العامة بس (region_id NULL)، ما نعرضش إعلانات مناطق تانية.
                if q.get("region_id"):
                    _rs = (q.get("region_id") or [""])[0]
                    if not str(_rs).strip().isdigit() or len(str(_rs).strip()) > 9: raise E(400, "قيمة الفلتر غير صالحة")
                brid = region_scope.list_region(c, u, q, self.headers)  # منطقة الحساب، أو الهيدر المُتحقَّق منه، أو منطقة الزائر
                if not brid:
                    _la, _ln = geo_pair(q.get("lat", [None])[0], q.get("lng", [None])[0])
                    if _la is not None:
                        try:
                            _rr, _dd, _ss = resolve_region(c, _la, _ln)
                            if _rr: brid = region_scope.usable(c, int(_rr["id"]))
                        except Exception: brid = None
                _brel = products.related_regions(c, brid) if brid else []
                _bw = "is_active=1 AND (start_date IS NULL OR start_date='' OR start_date<=?) AND (end_date IS NULL OR end_date='' OR end_date>=?)"
                if _brel:
                    _bw += " AND (region_id IS NULL OR region_id IN (%s))" % ",".join("?" * len(_brel))
                    _ba = (today, today) + tuple(_brel)
                else:
                    _bw += " AND region_id IS NULL"; _ba = (today, today)
                rows = c.execute("SELECT * FROM home_campaigns WHERE " + _bw + " ORDER BY sort_order,id DESC LIMIT 8", _ba).fetchall()
                out=[]
                for r in rows:
                    typ,val=r["destination_type"],r["destination_value"]
                    href={"home":"/","medical":"/?section=medical","market":"/market.html","services":"/?section=services","delivery":"/?section=delivery","shops":"/shops.html","pharmacy":"/pharmacy.html","contact":"/contact"}.get(typ,"")
                    if typ=="screen": href=HOME_CAMPAIGN_SCREENS.get(val,{}).get("href","")
                    if typ=="listing": href="/market.html#/l/%d" % int(val)
                    elif typ=="external": href=val
                    elif typ=="whatsapp": href="https://wa.me/"+re.sub(r"\D","",val)
                    out.append({"id":r["id"],"title":r["title"],"description":r["description"],"image_url":("/api/home-campaigns/%d/image"%r["id"]) if r["image_file_id"] else None,"href":href,"external":typ in ("external","whatsapp"),"cta_label":(r["cta_label"] or "")})
                return self.send(200,out)
            m=re.fullmatch(r"/api/home-campaigns/(\d+)/image",path)
            if method=="GET" and m:
                today = home_campaign_today().isoformat()
                row=c.execute("SELECT f.path,f.mime FROM home_campaigns h JOIN files f ON f.id=h.image_file_id WHERE h.id=? AND h.is_active=1 AND (h.start_date IS NULL OR h.start_date='' OR h.start_date<=?) AND (h.end_date IS NULL OR h.end_date='' OR h.end_date>=?)",(int(m[1]),today,today)).fetchone()
                if not row: raise E(404,"الصورة غير موجودة")
                return self.send(200,None,row["mime"],open(os.path.join(UP,row["path"]),"rb").read(),{"Cache-Control":"public, max-age=300"})
            if path == "/api/admin/home-campaign-targets" and method == "GET":
                self.need(u,"admin")
                return self.send(200,[{"key":key,"label":item["label"]} for key,item in HOME_CAMPAIGN_SCREENS.items()])
            if path == "/api/admin/home-campaigns":
                self.need(u,"admin")
                if method=="GET":
                    rows=c.execute("SELECT * FROM home_campaigns ORDER BY sort_order,id DESC").fetchall()
                    return self.send(200,[{**dict(r),"image_url":("/api/files/%d"%r["image_file_id"]) if r["image_file_id"] else None} for r in rows])
                if method=="POST":
                    d=self.body(); cid=None
                else: raise E(405,"طريقة غير مدعومة")
            m=re.fullmatch(r"/api/admin/home-campaigns/(\d+)(/delete)?",path)
            if m:
                self.need(u,"admin"); cid=int(m[1])
                old=c.execute("SELECT * FROM home_campaigns WHERE id=?",(cid,)).fetchone()
                if not old: raise E(404,"الإعلان غير موجود")
                if method=="POST" and m[2]:
                    c.execute("DELETE FROM home_campaigns WHERE id=?",(cid,)); audit(c,u["id"],"home_campaign.delete",str(cid),{"title":old["title"]}); c.commit()
                    return self.send(200,{"ok":True})
                if method!="POST": raise E(405,"طريقة غير مدعومة")
            if (path=="/api/admin/home-campaigns" and method=="POST") or (re.fullmatch(r"/api/admin/home-campaigns/\d+",path) and method=="POST"):
                self.need(u,"admin")
                if path!="/api/admin/home-campaigns": d=self.body()
                title=str(d.get("title","")).strip(); desc=str(d.get("description","")).strip()
                cta_label=str(d.get("cta_label") or "").strip()
                typ=str(d.get("destination_type","")); val=str(d.get("destination_value","")).strip()
                if not 2<=len(title)<=80 or len(desc)>180: raise E(400,"العنوان مطلوب (2–80 حرفًا) والوصف حتى 180 حرفًا")
                if len(cta_label)>40: raise E(400,"نص الزرار حتى 40 حرفًا")
                if typ not in ("home","medical","market","services","delivery","shops","pharmacy","contact","listing","external","whatsapp","screen"): raise E(400,"وجهة الإعلان غير صالحة")
                if typ in ("home","medical","market","services","delivery","shops","pharmacy","contact"): val=""
                elif typ=="screen":
                    if val not in HOME_CAMPAIGN_SCREENS: raise E(400,"الشاشة المطلوبة غير متاحة")
                elif typ=="listing":
                    if not val.isdigit() or int(val)<1: raise E(400,"رقم إعلان السوق غير صالح")
                    val=str(int(val))
                    listing=c.execute("SELECT id,category_id,status FROM listings WHERE id=?",(int(val),)).fetchone()
                    if not listing or listing["status"]!="approved" or not market.is_visible_category(c,listing["category_id"]): raise E(400,"الإعلان غير منشور أو غير متاح في السوق")
                elif typ=="external":
                    parsed=urlparse(val)
                    if parsed.scheme!="https" or not parsed.netloc or parsed.username or parsed.password or len(val)>500: raise E(400,"الرابط الخارجي يجب أن يبدأ بـ https://")
                elif typ=="whatsapp":
                    val=re.sub(r"\D","",val)
                    if not 8<=len(val)<=15: raise E(400,"رقم واتساب غير صالح")
                image_id=d.get("image_file_id")
                if image_id not in (None,""):
                    try: image_id=int(image_id)
                    except (TypeError,ValueError): raise E(400,"الصورة غير صالحة")
                    if not c.execute("SELECT id FROM files WHERE id=? AND owner_id=?",(image_id,u["id"])).fetchone(): raise E(400,"ارفع صورة الإعلان من حساب الإدارة أولًا")
                    # صورة صغيرة = كارت مبكسّل. بنرفض الصورة الجديدة بس؛ إعلان قديم
                    # صورته صغيرة بيفضل قابل للتعديل من غير ما نكسر شغله.
                    _dims = campaign_image_dims(c, image_id)
                    _prev = None
                    _mm = re.fullmatch(r"/api/admin/home-campaigns/(\d+)", path)
                    if _mm:
                        _row = c.execute("SELECT image_file_id FROM home_campaigns WHERE id=?", (int(_mm[1]),)).fetchone()
                        _prev = _row["image_file_id"] if _row else None
                    if _dims and image_id != _prev and (max(_dims) < CAMPAIGN_MIN_IMAGE[0] or min(_dims) < CAMPAIGN_MIN_IMAGE[1]):
                        raise E(400, "صورة الإعلان %d×%d صغيرة — الحد الأدنى %d×%d عشان تبان واضحة" % (_dims[0], _dims[1], CAMPAIGN_MIN_IMAGE[0], CAMPAIGN_MIN_IMAGE[1]))
                else: image_id=None
                region_id=d.get("region_id")
                if region_id in (None,"",0,"0"): region_id=None
                else:
                    try: region_id=int(region_id)
                    except (TypeError,ValueError): raise E(400,"المنطقة غير صالحة")
                    if not c.execute("SELECT 1 FROM regions WHERE id=?",(region_id,)).fetchone(): raise E(400,"المنطقة غير صالحة")
                start=str(d.get("start_date") or "").strip() or None; end=str(d.get("end_date") or "").strip() or None
                for dv in (start,end):
                    if dv:
                        try: time.strptime(dv,"%Y-%m-%d")
                        except ValueError: raise E(400,"صيغة التاريخ غير صحيحة")
                if start and end and start>end: raise E(400,"تاريخ النهاية يجب أن يكون بعد البداية")
                try: order=int(d.get("sort_order",1))
                except (TypeError,ValueError): raise E(400,"الترتيب غير صالح")
                if not 1<=order<=100: raise E(400,"الترتيب من 1 إلى 100")
                active=1 if d.get("is_active") is True else 0; now=int(time.time())
                values=(title,desc,cta_label,image_id,typ,val,start,end,order,active,region_id,now)
                if path=="/api/admin/home-campaigns":
                    cur=c.execute("INSERT INTO home_campaigns(title,description,cta_label,image_file_id,destination_type,destination_value,start_date,end_date,sort_order,is_active,region_id,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",values+(now,))
                    cid=cur.lastrowid; action="create"
                else:
                    cid=int(re.fullmatch(r"/api/admin/home-campaigns/(\d+)",path)[1])
                    c.execute("UPDATE home_campaigns SET title=?,description=?,cta_label=?,image_file_id=?,destination_type=?,destination_value=?,start_date=?,end_date=?,sort_order=?,is_active=?,region_id=?,updated_at=? WHERE id=?",values+(cid,)); action="update"
                audit(c,u["id"],"home_campaign."+action,str(cid),{"title":title,"destination_type":typ,"region_id":region_id}); c.commit()
                return self.send(201 if action=="create" else 200,{"ok":True,"id":cid})
            if path == "/api/home-sections":
                defaults = [
                    {"key":"med","name":"الخدمات الطبية","description":"أدوية وصيدليات وأطباء ومعامل","visible":True,"order":1},
                    {"key":"souq","name":"سوق لاقينو","description":"بيع واشتري جنب بيتك","visible":True,"order":2},
                    {"key":"dlv","name":"التوصيل","description":"ابعت أي حاجة والمندوب يوصلها","visible":True,"order":4},
                ]
                row = c.execute("SELECT value FROM settings WHERE key='home_sections_v1'").fetchone()
                try:
                    saved = json.loads(row[0]) if row else None
                except (ValueError, TypeError):
                    saved = None
                # لا تُرجع الإعدادات الافتراضية القديمة للزائر؛ هذا كان يتجاوز تحكم الإدارة
                # ويحوّل غياب الإعداد/فساده إلى أقسام ثابتة تبدو كأنها إعداد حقيقي.
                if not isinstance(saved, list) or not saved:
                    if not u or u["role"] != "admin":
                        return self.send(503, {"error": "home_sections_not_configured"})
                    saved = defaults
                by_key = {x.get('key'): x for x in saved if isinstance(x, dict)} if isinstance(saved, list) else {}
                sections = [{**d, **{k: by_key.get(d['key'], {}).get(k, d[k]) for k in ('name','description','visible','order')}} for d in defaults]
                # Older settings included a standalone products card. Ignore that legacy key
                # and compact the remaining order values so the four current cards remain valid.
                sections = sorted(sections, key=lambda x: (int(x['order']) if str(x['order']).isdigit() else 999, x['key']))
                for index, section in enumerate(sections, 1):
                    section['order'] = index
                if method == "GET":
                    return self.send(200, sections)
                if method == "POST":
                    self.need(u, "admin")
                    data = self.body().get('sections')
                    if not isinstance(data, list) or len(data) != len(defaults): raise E(400, "إعدادات الأقسام غير مكتملة")
                    allowed = {x['key'] for x in defaults}; normalized=[]; seen=set()
                    for item in data:
                        if not isinstance(item, dict) or item.get('key') not in allowed or item['key'] in seen: raise E(400, "معرّف قسم غير صالح أو مكرر")
                        seen.add(item['key']); name=str(item.get('name','')).strip(); desc=str(item.get('description','')).strip()
                        if not name or len(name)>60 or len(desc)>160: raise E(400, "تحقق من الاسم والوصف (الاسم حتى 60 حرفًا والوصف حتى 160)")
                        try: order=int(item.get('order'))
                        except (ValueError, TypeError): raise E(400, "ترتيب القسم غير صالح")
                        if not 1<=order<=20: raise E(400, "الترتيب يجب أن يكون بين 1 و20")
                        normalized.append({"key":item['key'],"name":name,"description":desc,"visible":bool(item.get('visible')),"order":order})
                    if len({x['order'] for x in normalized}) != len(normalized): raise E(400, "لا تكرر رقم الترتيب")
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("home_sections_v1", json.dumps(normalized, ensure_ascii=False)))
                    audit(c, u['id'], "settings.home_sections", None, {"count":len(normalized)}); c.commit()
                    return self.send(200, {"ok":True,"sections":sorted(normalized,key=lambda x:x['order'])})
                raise E(405, "طريقة غير مدعومة")
            if method == "POST" and path == "/api/admin/settings":
                self.need(u, "admin"); d = self.body()
                if "qa_phones" in d:  # قرار المالك 12 ديسمبر 2026: أرقام الـQA تتضبط من اللوحة (مفيش وصول لـ.env على السيرفر)
                    raw = d.get("qa_phones")
                    if raw is None:
                        raw = []
                    if not isinstance(raw, (str, list)):
                        raise E(400, "قيمة المفتاح غير صالحة")
                    nums = []
                    for x in (raw if isinstance(raw, list) else str(raw).split(",")):
                        dg = re.sub(r"\D", "", str(x or ""))
                        if not dg:
                            continue
                        if len(dg) < 10:
                            raise E(400, "رقم غير صالح: " + str(x))
                        n = dg[-10:]
                        if n not in nums:
                            nums.append(n)
                    val = ",".join(nums)
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("qa_phones", val))
                    audit(c, u["id"], "settings.qa_phones", None, {"count": len(nums), "phones": nums}); c.commit()
                    return self.send(200, {"ok": True, "qa_phones": val, "count": len(nums)})
                if "rx_partial_delivery" in d:
                    fv = d.get("rx_partial_delivery")
                    if fv not in (True, False, 0, 1): raise E(400, "قيمة المفتاح غير صالحة")
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("rx_partial_delivery", "1" if fv else "0"))
                    audit(c, u["id"], "settings.rx_partial_delivery", None, {"value": bool(fv)}); c.commit(); return self.send(200, {"ok": True, "rx_partial_delivery": bool(fv)})
                if d.get("commission_type") not in ("fixed", "percent"): raise E(400, "نوع العمولة غير صالح")
                try: v = float(d.get("commission_value"))
                except (TypeError, ValueError): raise E(400, "قيمة العمولة غير صالحة")
                if not math.isfinite(v): raise E(400, "قيمة العمولة غير صالحة")
                if v < 0 or (d["commission_type"] == "percent" and v > 100): raise E(400, "قيمة العمولة غير صالحة")
                for k, x in (("commission_type", d["commission_type"]), ("commission_value", v)): c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, str(x)))
                audit(c, u["id"], "settings.commission", None, d); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/courier/topups":
                courier(); d = self.body(); ref = str(d.get("transfer_ref", "")).strip()
                _ik, _src = idempotency.key_of(self, d)  # مفتاح اختياري: نفس المفتاح = نفس الرد بلا طلب شحن جديد
                if _ik and len(_ik) < idempotency.MIN_KEY: raise E(400, "Idempotency-Key لازم 8 حروف على الأقل")
                _k, _saved = idempotency.begin(c, u, "/api/courier/topups", _ik, idempotency.body_hash(d))
                if _k == "replay": return self.send(_saved[0], _saved[1])
                if _k == "busy": raise E(409, "طلب الشحن ده بيتنفذ، استنى لحظة")
                if _k == "mismatch": raise E(422, "نفس المفتاح اتستخدم قبل كده ببيانات مختلفة")
                try:  # أي رفض بعد begin يحرر الحجز فورًا، فالمندوب يصحح ويعيد بدون 409 مضللة
                    try: amt = float(d.get("amount"))
                    except (TypeError, ValueError): amt = 0
                    if not math.isfinite(amt) or amt <= 0 or amt > 1000000 or len(ref) < 4: raise E(400, "المبلغ ومرجع التحويل مطلوبان")
                    if c.execute("SELECT COUNT(*) FROM topup_requests WHERE courier_id=? AND status='pending'", (u["id"],)).fetchone()[0] >= int(cfg(c, "topup_max_pending", 3)): raise E(429, "لديك طلبات شحن قيد المراجعة كثيرة، انتظر مراجعتها أولًا")
                    tk = "topup|%d" % u["id"]
                    if throttled(c, tk, 10, 3600): raise E(429, "محاولات شحن كثيرة، حاول لاحقًا")
                    note_fail(c, tk)
                    try: cur = c.execute("INSERT INTO topup_requests(courier_id,amount,transfer_ref,note,created_at) VALUES(?,?,?,?,?)", (u["id"], amt, ref, str(d.get("note", ""))[:300], int(time.time())))
                    except sqlite3.IntegrityError: raise E(409, "مرجع التحويل مستخدم من قبل")
                    c.commit(); _body = {"id": cur.lastrowid, "status": "pending"}
                    idempotency.finish(c, u, "/api/courier/topups", _ik, 201, _body)
                    return self.send(201, _body)
                except Exception:
                    idempotency.release(c, u, "/api/courier/topups", _ik)
                    raise
            if method == "GET" and path == "/api/courier/wallet":
                courier(); _bal, _free = wallet_free(c, u["id"]); return self.send(200, {"balance": _bal, "available": _free, "held": round(_bal - _free, 2),
                    "entries": [dict(r) for r in c.execute(LEDGER_SQL % 50, (u["id"], u["id"]))],
                    "topups": [dict(r) for r in c.execute("SELECT id,amount,transfer_ref,status,reason,created_at FROM topup_requests WHERE courier_id=? ORDER BY id DESC LIMIT 20", (u["id"],))],
                    "topup_instructions": (c.execute("SELECT value FROM settings WHERE key='topup_instructions'").fetchone() or [""])[0]})
            if path == "/api/admin/topup-settings":  # transfer instructions shown to couriers + cap on pending top-up requests per courier
                self.need(u, "admin")
                if method == "GET":
                    ins = c.execute("SELECT value FROM settings WHERE key='topup_instructions'").fetchone()
                    return self.send(200, {"instructions": ins[0] if ins else "", "max_pending": int(cfg(c, "topup_max_pending", 3))})
                d = self.body()
                if "instructions" in d:
                    ins = str(d["instructions"]).strip()
                    if len(ins) > 500: raise E(400, "التعليمات يجب ألا تتجاوز 500 حرف")
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("topup_instructions", ins))
                if "max_pending" in d:
                    try: mp = int(d["max_pending"])
                    except (TypeError, ValueError): raise E(400, "قيمة غير صالحة: max_pending")
                    if not 1 <= mp <= 20: raise E(400, "الحد يجب أن يكون بين 1 و20")
                    c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", ("topup_max_pending", str(mp)))
                audit(c, u["id"], "settings.topup", None, {k: d[k] for k in ("instructions", "max_pending") if k in d}); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/admin/topups":
                self.need(u, "admin"); return self.send(200, [dict(r) for r in c.execute("SELECT t.*,u.name,u.phone FROM topup_requests t JOIN users u ON u.id=t.courier_id WHERE t.status=? ORDER BY t.id", (q.get("status", ["pending"])[0],))])
            m = re.fullmatch(r"/api/admin/topups/(\d+)/review", path)
            if method == "POST" and m:
                self.need(u, "admin"); d = self.body(); st = d.get("status"); tid = int(m[1])
                if st not in ("approved", "rejected"): raise E(400, "حالة غير صالحة")
                if st == "rejected" and not d.get("reason"): raise E(400, "اذكر سبب الرفض")
                t = c.execute("SELECT * FROM topup_requests WHERE id=?", (tid,)).fetchone()
                if not t: raise E(404, "غير موجود")
                mutate(c, "UPDATE topup_requests SET status=?,reason=?,reviewed_by=? WHERE id=? AND status='pending'", (st, d.get("reason"), u["id"], tid), "topup_requests", tid, msg_state="الطلب غير قيد المراجعة")
                if st == "approved": c.execute("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (t["courier_id"], "topup", t["amount"], "topup", tid, int(time.time())))
                audit(c, u["id"], "topup." + st, str(tid), d); c.commit(); return self.send(200, {"ok": True})
            m = re.fullmatch(r"/api/delivery/orders/(\d+)/rate", path)
            if method == "POST" and m:
                self.need(u); d = self.body(); o = c.execute("SELECT courier_id FROM delivery_orders WHERE id=? AND customer_id=? AND status='completed'", (int(m[1]), u["id"])).fetchone()
                if not o: raise E(404, "لا يمكن تقييم هذا الطلب")
                if d.get("stars") not in (1, 2, 3, 4, 5): raise E(400, "التقييم من 1 إلى 5")
                try: c.execute("INSERT INTO ratings VALUES(?,?,?,?,?,?)", (int(m[1]), u["id"], o["courier_id"], d["stars"], str(d.get("comment", ""))[:300], int(time.time())))
                except sqlite3.IntegrityError: raise E(409, "قيّمت هذا الطلب من قبل")
                c.commit(); return self.send(201, {"ok": True})
            if method == "GET" and path == "/api/courier/stats":
                courier(); me = u["id"]; one = lambda sql, *a: c.execute(sql, a).fetchone()[0]
                acc = one("SELECT COUNT(*) FROM order_events WHERE actor_id=? AND to_status='assigned'", me)
                done = one("SELECT COUNT(*) FROM delivery_orders WHERE courier_id=? AND status='completed'", me)
                rel = one("SELECT COUNT(*) FROM order_events WHERE actor_id=? AND to_status='searching' AND from_status IN('assigned','heading_pickup')", me)
                rc, ra = c.execute("SELECT COUNT(*),AVG(stars) FROM ratings WHERE courier_id=?", (me,)).fetchone()
                try:  # طلبات السلة تُحسب بنفس الطريقة (قرار المالك: نفس معاملة الطلب العادي)
                    acc += one("SELECT COUNT(*) FROM cart_events WHERE actor_id=? AND event='accepted'", me)
                    done += one("SELECT COUNT(*) FROM cart_orders WHERE courier_id=? AND status='completed'", me)
                    rel += one("SELECT COUNT(*) FROM cart_events WHERE actor_id=? AND event='released'", me)
                    rc2, rs2 = c.execute("SELECT COUNT(*),COALESCE(SUM(stars),0) FROM cart_ratings WHERE courier_id=?", (me,)).fetchone()
                    if rc2: ra = ((ra or 0) * rc + rs2) / (rc + rc2); rc += rc2
                except sqlite3.Error: pass  # قاعدة بلا جداول السلة
                at_ = one("SELECT AVG(e.at-o.created_at) FROM order_events e JOIN delivery_orders o ON o.id=e.order_id WHERE e.actor_id=? AND e.to_status='assigned'", me)
                return self.send(200, {"accepted": acc, "completed": done, "released": rel, "completion_rate": round(done / acc, 3) if acc else None, "release_rate": round(rel / acc, 3) if acc else None,
                    "rating_avg": round(ra, 2) if rc else None, "rating_count": rc, "avg_accept_seconds": round(at_) if at_ is not None else None})
            if method == "GET" and path == "/api/courier/ratings":
                courier()
                base_ = "SELECT order_id,stars,comment,created_at,'delivery' kind FROM ratings WHERE courier_id=?"
                try: rows_ = [dict(r) for r in c.execute(base_ + " UNION ALL SELECT cart_order_id order_id,stars,comment,created_at,'cart' kind FROM cart_ratings WHERE courier_id=? ORDER BY created_at DESC LIMIT 20", (u["id"], u["id"]))]
                except sqlite3.Error: rows_ = [dict(r) for r in c.execute(base_ + " ORDER BY created_at DESC LIMIT 20", (u["id"],))]
                return self.send(200, rows_)
            # ---- بروفايل المندوب (المرحلة 38): صورة شخصية يضبطها المندوب نفسه + صفحة بيانات فعلية يراها العميل قبل الموافقة على الأجرة ----
            if method == "POST" and path == "/api/courier/avatar":
                cr = courier(); fid = toint(self.body().get("file_id")); old = cr["avatar_file_id"]
                f = c.execute("SELECT * FROM files WHERE id=? AND owner_id=?", (fid, u["id"])).fetchone() if fid else None
                if not f: raise E(400, "الصورة غير موجودة، ارفعها أولًا")
                if c.execute("SELECT 1 FROM courier_documents WHERE file_id=?", (fid,)).fetchone(): raise E(409, "لا يمكن استخدام صورة مستند التحقق كصورة بروفايل")
                c.execute("UPDATE couriers SET avatar_file_id=? WHERE user_id=?", (fid, u["id"]))
                if old and old != fid:  # الصورة القديمة تُحذف بعد الاستبدال (لا يشير إليها شيء آخر)
                    of = c.execute("SELECT * FROM files WHERE id=? AND owner_id=?", (old, u["id"])).fetchone()
                    if of and not c.execute("SELECT 1 FROM courier_documents WHERE file_id=?", (old,)).fetchone():
                        c.execute("DELETE FROM files WHERE id=?", (old,))
                        try: os.remove(os.path.join(UP, of["path"]))
                        except OSError: pass
                audit(c, u["id"], "courier.avatar_set", str(fid)); c.commit(); return self.send(200, {"ok": True, "has_avatar": True})
            m = re.fullmatch(r"/api/couriers/(\d+)/(profile|photo)", path)
            if method == "GET" and m:
                self.need(u); cid = int(m[1])
                cr = c.execute("SELECT * FROM couriers WHERE user_id=? AND status='approved'", (cid,)).fetchone()
                # يراه: المندوب نفسه، الإدارة، أو عميل مندوبه هذا (أجرة مقترحة/موافَق عليها) — لا كشف عام لبيانات المناديب
                mine_ = c.execute("SELECT 1 FROM delivery_orders WHERE customer_id=? AND courier_id=? AND fare_status IN('proposed','approved')", (u["id"], cid)).fetchone()
                if not mine_:  # طلبات السلة كمان: عميل مندوبه (أجرة مقترحة/موافَق عليها أو بعد القبول) يفتح البروفايل زي الطلب العادي
                    try: mine_ = c.execute("SELECT 1 FROM cart_orders WHERE customer_id=? AND courier_id=? AND fare_status IN('draft','proposed','approved')", (u["id"], cid)).fetchone()
                    except sqlite3.Error: mine_ = None
                if not cr or not (cid == u["id"] or u["role"] in ("admin", "staff") or mine_): raise E(404, "غير موجود")
                if m[2] == "photo":
                    f = c.execute("SELECT * FROM files WHERE id=?", (cr["avatar_file_id"],)).fetchone() if cr["avatar_file_id"] else None
                    if not f: raise E(404, "لا توجد صورة")
                    try: raw = open(os.path.join(UP, f["path"]), "rb").read()
                    except OSError: raise E(404, "لا توجد صورة")
                    return self.send(200, None, f["mime"], raw, {"Cache-Control": "private, max-age=300"})
                one = lambda sql, *a: c.execute(sql, a).fetchone()[0]
                acc = one("SELECT COUNT(*) FROM order_events WHERE actor_id=? AND to_status='assigned'", cid)
                done = one("SELECT COUNT(*) FROM delivery_orders WHERE courier_id=? AND status='completed'", cid)
                rc, ra = c.execute("SELECT COUNT(*),AVG(stars) FROM ratings WHERE courier_id=?", (cid,)).fetchone()
                try:  # تقييمات طلبات السلة تُحسب في البروفايل كمان
                    done += one("SELECT COUNT(*) FROM cart_orders WHERE courier_id=? AND status='completed'", cid)
                    rc2, rs2 = c.execute("SELECT COUNT(*),COALESCE(SUM(stars),0) FROM cart_ratings WHERE courier_id=?", (cid,)).fetchone()
                    if rc2: ra = ((ra or 0) * rc + rs2) / (rc + rc2); rc += rc2
                except sqlite3.Error: pass
                cm = [{"stars": r["stars"], "comment": r["comment"], "created_at": r["created_at"], "customer": (str(r["name"]).split() or ["عميل"])[0]}  # الاسم الأول فقط
                      for r in c.execute("SELECT r.stars,r.comment,r.created_at,cu.name FROM ratings r JOIN users cu ON cu.id=r.customer_id WHERE r.courier_id=? AND r.comment IS NOT NULL AND TRIM(r.comment)!='' ORDER BY r.created_at DESC LIMIT 30", (cid,))]
                try:  # تعليقات طلبات السلة (نفس الشكل: الاسم الأول فقط)
                    cm += [{"stars": r["stars"], "comment": r["comment"], "created_at": r["created_at"], "customer": (str(r["name"]).split() or ["عميل"])[0]}
                           for r in c.execute("SELECT r.stars,r.comment,r.created_at,cu.name FROM cart_ratings r JOIN users cu ON cu.id=r.customer_id WHERE r.courier_id=? AND r.comment IS NOT NULL AND TRIM(r.comment)!='' ORDER BY r.created_at DESC LIMIT 30", (cid,))]
                    cm.sort(key=lambda x: x["created_at"], reverse=True); cm = cm[:30]
                except sqlite3.Error: pass
                nm = one("SELECT name FROM users WHERE id=?", cid)
                return self.send(200, {"id": cid, "name": nm, "has_photo": bool(cr["avatar_file_id"]), "available": bool(is_online(c, cr)), "member_since": cr["created_at"],
                    "rating_avg": round(ra, 2) if rc else None, "rating_count": rc, "completed": done,
                    "completion_rate": round(min(done / acc, 1), 3) if acc else None, "comments": cm})
            if method == "GET" and path == "/api/admin/settings":
                self.need(u, "admin"); return self.send(200, {"settings": {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")},
                    "fees": [dict(r) for r in c.execute("SELECT f.region_id,r.name_ar,f.fee FROM region_fees f JOIN regions r ON r.id=f.region_id ORDER BY r.parent_id,r.sort,r.id")]})
            if path == "/api/admin/region-neighbors":  # المرحلة 64: ربط المناطق المجاورة لتوسّع طلبات الدليفري (ثنائي الاتجاه)
                self.need(u, "admin")
                if method == "GET": return self.send(200, [dict(r) for r in c.execute("SELECT a.region_id,a.neighbor_id,COALESCE(NULLIF(x.name_en,''),x.name_ar) region_name,COALESCE(NULLIF(y.name_en,''),y.name_ar) neighbor_name FROM region_neighbors a JOIN regions x ON x.id=a.region_id JOIN regions y ON y.id=a.neighbor_id WHERE a.region_id<a.neighbor_id ORDER BY x.name_ar,y.name_ar")])
                if method == "POST":
                    d = self.body(); a_, b_ = toint(d.get("region_id")), toint(d.get("neighbor_id")); linked = d.get("linked", True)
                    if not a_ or not b_ or a_ == b_ or not isinstance(linked, bool): raise E(400, "بيانات غير صالحة")
                    if not all(c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1 AND level!='country'", (x,)).fetchone() for x in (a_, b_)): raise E(400, "منطقة غير موجودة أو غير مفعّلة")
                    if b_ in _cover_set(c, a_): raise E(400, "لا حاجة للربط: إحدى المنطقتين تتبع الأخرى وتغطيها أصلًا")
                    for x, y in ((a_, b_), (b_, a_)):
                        if linked: c.execute("INSERT OR IGNORE INTO region_neighbors VALUES(?,?)", (x, y))
                        else: c.execute("DELETE FROM region_neighbors WHERE region_id=? AND neighbor_id=?", (x, y))
                    audit(c, u["id"], "region.neighbor", "%d-%d" % (a_, b_), {"linked": linked}); c.commit(); return self.send(200, {"ok": True})
            if path == "/api/admin/delivery-settings":
                self.need(u, "admin")
                if method == "GET": return self.send(200, {"offer_timeout": int(cfg(c, "offer_timeout", 30)), "search_timeout": int(cfg(c, "search_timeout", 300)), "heartbeat_ttl": int(cfg(c, "heartbeat_ttl", 45)), "neighbor_expand_secs": int(cfg(c, "neighbor_expand_secs", 60)), "auto_confirm_hours": cfg(c, "auto_confirm_hours", 24)})
                d = self.body(); lim = {"offer_timeout": (10, 300), "search_timeout": (60, 3600), "heartbeat_ttl": (15, 300), "neighbor_expand_secs": (10, 600)}
                for k, (lo, hi) in lim.items():
                    if k in d:
                        try: v = int(d[k])
                        except (TypeError, ValueError): raise E(400, "قيمة غير صالحة: " + k)
                        if not lo <= v <= hi: raise E(400, "%s يجب أن تكون بين %d و%d" % (k, lo, hi))
                        c.execute("INSERT INTO settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (k, str(v)))
                audit(c, u["id"], "settings.delivery", None, d); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/admin/couriers/online":
                self.need(u, "admin", "staff"); out = []
                for r in c.execute("SELECT c.*,u.name,u.phone FROM couriers c JOIN users u ON u.id=c.user_id WHERE c.status='approved' ORDER BY c.last_seen DESC").fetchall():
                    out.append({"user_id": r["user_id"], "name": r["name"], "phone": r["phone"], "region_id": r["region_id"], "is_available": r["is_available"], "receiving": bool(r["is_available"]), "last_seen": r["last_seen"], "online": is_online(c, r), "available_balance": wallet_free(c, r["user_id"])[1]})
                return self.send(200, out)
            m = re.fullmatch(r"/api/admin/couriers/(\d+)/wallet", path)
            if method == "GET" and m:  # read-only: one courier's balance, held commission and ledger (admin only)
                self.need(u, "admin"); cid = int(m[1])
                cr = c.execute("SELECT c.status,c.region_id,u.name,u.phone FROM couriers c JOIN users u ON u.id=c.user_id WHERE c.user_id=?", (cid,)).fetchone()
                if not cr: raise E(404, "المندوب غير موجود")
                bal, free = wallet_free(c, cid)
                return self.send(200, {"user_id": cid, "name": cr["name"], "phone": cr["phone"], "status": cr["status"], "balance": bal, "held": round(bal - free, 2), "available_balance": free,
                    "entries": [dict(r) for r in c.execute(LEDGER_SQL % 100, (cid, cid))],
                    "topups": [dict(r) for r in c.execute("SELECT id,amount,transfer_ref,status,reason,created_at FROM topup_requests WHERE courier_id=? ORDER BY id DESC LIMIT 50", (cid,))]})
            m = re.fullmatch(r"/api/admin/couriers/(\d+)/wallet-adjust", path)
            if method == "POST" and m:  # manual credit/debit by an admin: mandatory reason, audited, never pushes the AVAILABLE balance below zero (held commissions stay covered)
                self.need(u, "admin"); cid = int(m[1]); d = self.body(); why = str(d.get("reason", "")).strip(); rk = str(d.get("request_key", "")).strip()[:64] or None
                try: amt = round(float(d.get("amount")), 2)
                except (TypeError, ValueError): amt = 0
                if not (amt == amt and amt != 0 and abs(amt) <= 100000): raise E(400, "المبلغ غير صالح (غير صفري وحتى 100000)")
                if len(why) < 3 or len(why) > 300: raise E(400, "السبب مطلوب (3 إلى 300 حرفًا)")
                if not c.execute("SELECT 1 FROM couriers WHERE user_id=?", (cid,)).fetchone(): raise E(404, "المندوب غير موجود")
                c.commit(); c.execute("BEGIN IMMEDIATE")  # balance check and insert under one write lock: no race with accepts or commissions
                try:
                    if rk:
                        dup = c.execute("SELECT id,amount FROM wallet_adjustments WHERE admin_id=? AND request_key=?", (u["id"], rk)).fetchone()
                        if dup: c.rollback(); bal, free = wallet_free(c, cid); return self.send(200, {"id": dup["id"], "amount": dup["amount"], "balance": bal, "available_balance": free, "duplicate": True})
                    bal, free = wallet_free(c, cid)
                    if free + amt < 0: raise E(409, "الرصيد المتاح (%s ج) لا يكفي للخصم؛ جزء منه محجوز لطلبات جارية" % round(free, 2))
                    cur = c.execute("INSERT INTO wallet_adjustments(user_id,amount,reason,admin_id,request_key,created_at) VALUES(?,?,?,?,?,?)", (cid, amt, why, u["id"], rk, int(time.time())))
                    audit(c, u["id"], "wallet.adjust", str(cid), {"amount": amt, "reason": why, "adjustment_id": cur.lastrowid}); c.commit()
                except E: c.rollback() if c.in_transaction else None; raise
                bal, free = wallet_free(c, cid); return self.send(201, {"id": cur.lastrowid, "amount": amt, "balance": bal, "available_balance": free})
            m = re.fullmatch(r"/api/admin/orders/(\d+)/offers", path)
            if method == "GET" and m:
                self.need(u, "admin", "staff")
                return self.send(200, [dict(r) for r in c.execute("SELECT f.courier_id,cu.name,f.status,f.offered_at,f.responded_at,f.rounds FROM order_offers f JOIN users cu ON cu.id=f.courier_id WHERE f.order_id=? ORDER BY f.offered_at", (int(m[1]),))])
            # ---------- doctors & specialties ----------
            def doc_row(r, full=True):
                d = {k: r[k] for k in ("id", "name_ar", "name_en", "specialty_id", "specialty", "specialty_ar", "specialty_en", "region_id", "region_name", "region_name_ar", "region_name_en", "clinic_name", "clinic_name_en", "address", "address_en", "schedule", "bio") if k in r.keys()}
                d["photo_url"] = "/api/doctors/%d/photo?v=%d" % (r["id"], r["photo_file_id"]) if r["photo_file_id"] else None  # public, published-only endpoint; ?v= busts the cache when the photo changes
                if full:  # numbers only in the admin view; the public gets them from /api/doctors/<id>/contact (login + hourly cap)
                    d.update(phone=r["phone"], whatsapp=r["whatsapp"], photo_file_id=r["photo_file_id"])
                    if "is_published" in r.keys(): d["is_published"] = r["is_published"]
                return d
            # ترتيب اسم التخصص والمنطقة حسب لغة الطلب: طلب عربي → العربي الأول،
            # طلب إنجليزي → الإنجليزي الأول. الداتا نفسها ما بتتغيّرش، الاختيار بس.
            DSEL = _dsel(prefs.wants_en(self.headers))
            PUBW = " d.is_published=1 AND s.is_active=1 AND rg.is_active=1"
            def doc_clean(d, cur=None):
                g = lambda k: str(d.get(k, cur[k] if cur is not None and k in cur.keys() and cur[k] is not None else "") if k in d or cur is not None else "").strip()
                v = {k: g(k) for k in ("name_ar", "name_en", "clinic_name", "clinic_name_en", "address", "address_en", "schedule", "phone", "whatsapp", "bio")}
                v["specialty_id"] = d.get("specialty_id", cur["specialty_id"] if cur is not None else None); v["region_id"] = d.get("region_id", cur["region_id"] if cur is not None else None)
                if len(v["name_ar"]) < 3: raise E(400, "اسم الطبيب مطلوب")
                if not c.execute("SELECT 1 FROM specialties WHERE id=?", (v["specialty_id"],)).fetchone(): raise E(400, "التخصص غير موجود")
                if not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (v["region_id"],)).fetchone(): raise E(400, "المنطقة غير مفعّلة")
                for k in ("phone", "whatsapp"):
                    if v[k] and not re.fullmatch(r"\+?\d{7,15}", v[k]): raise E(400, "رقم غير صالح: " + k)
                for k, n in (("name_ar", 120), ("name_en", 120), ("clinic_name", 120), ("clinic_name_en", 120), ("address", 300), ("address_en", 200), ("schedule", 500), ("bio", 1000)): v[k] = v[k][:n]
                v["name_en"] = opt_en(v["name_en"], 120)
                v["clinic_name_en"] = opt_en(v["clinic_name_en"], 120)  # إنجليزي اختياري: فاضي = NULL، والواجهة تقع على العربي
                v["address_en"] = opt_en(v["address_en"], 200)
                return v
            def doc_complete(v):
                if not (v["address"] or v["clinic_name"]): raise E(409, "أدخل عنوان العيادة أو اسمها قبل النشر")
                if not (v["phone"] or v["whatsapp"] or v["schedule"]): raise E(409, "أدخل وسيلة تواصل أو مواعيد قبل النشر")
            def photo_arg(d, cur, tbl):
                """Photo change requested by the admin form. Returns (changed, file_id|None). Key absent => photo untouched (editing text never drops it)."""
                if "photo_file_id" not in d: return False, None
                pid = d["photo_file_id"]
                if pid in (None, "", 0, False): return True, None
                pid = toint(pid)
                if cur is not None and cur["photo_file_id"] == pid: return False, None
                f = c.execute("SELECT * FROM files WHERE id=?", (pid,)).fetchone()
                if not f or f["owner_id"] != u["id"]: raise E(400, "الصورة غير موجودة، ارفعها من جديد")
                if f["mime"] not in ("image/jpeg", "image/png"): raise E(400, "الصيغة المدعومة: JPG أو PNG")
                if (c.execute("SELECT 1 FROM courier_documents WHERE file_id=?", (pid,)).fetchone() or c.execute("SELECT 1 FROM prescriptions WHERE file_id=?", (pid,)).fetchone() or c.execute("SELECT 1 FROM rx_images WHERE file_id=?", (pid,)).fetchone()
                        or c.execute("SELECT 1 FROM doctors WHERE photo_file_id=?", (pid,)).fetchone() or c.execute("SELECT 1 FROM labs WHERE photo_file_id=?", (pid,)).fetchone()):
                    raise E(409, "هذه الصورة مستخدمة في موضع آخر")
                return True, pid
            def drop_photo(fid):
                """Remove a replaced/cleared photo (row + file on disk) once nothing references it."""
                if not fid: return
                f = c.execute("SELECT * FROM files WHERE id=?", (fid,)).fetchone()
                if not f or c.execute("SELECT 1 FROM doctors WHERE photo_file_id=?", (fid,)).fetchone() or c.execute("SELECT 1 FROM labs WHERE photo_file_id=?", (fid,)).fetchone(): return
                c.execute("DELETE FROM files WHERE id=?", (fid,)); c.commit()
                try: os.remove(os.path.join(UP, f["path"]))
                except OSError: pass
            def send_photo(r):
                f = c.execute("SELECT * FROM files WHERE id=?", (r["photo_file_id"],)).fetchone() if r["photo_file_id"] else None
                if not f: raise E(404, "لا توجد صورة")
                try: raw = open(os.path.join(UP, f["path"]), "rb").read()
                except OSError: raise E(404, "لا توجد صورة")
                return self.send(200, None, f["mime"], raw, {"Cache-Control": "public, max-age=604800, immutable"})
            if method == "GET" and path == "/api/specialties":
                adm = q.get("all", [""])[0] == "1"
                if adm: self.need(u, "admin", "staff")
                return self.send(200, [dict(r) for r in c.execute("SELECT s.id,s.name_ar,s.name_en,s.is_active,(SELECT COUNT(*) FROM doctors d JOIN regions rg ON rg.id=d.region_id WHERE d.specialty_id=s.id AND d.is_published=1 AND rg.is_active=1) published FROM specialties s WHERE ?1 OR (s.is_active=1 AND EXISTS(SELECT 1 FROM doctors d JOIN regions rg ON rg.id=d.region_id WHERE d.specialty_id=s.id AND d.is_published=1 AND rg.is_active=1)) ORDER BY s.name_ar", (1 if adm else 0,))])
            if method == "POST" and path == "/api/admin/specialties":
                self.need(u, "admin"); bd = self.body(); nm = str(bd.get("name_ar", "")).strip()[:60]
                if len(nm) < 2: raise E(400, "اسم التخصص مطلوب")
                try: cur = c.execute("INSERT INTO specialties(name_ar,name_norm,name_en) VALUES(?,?,?)", (nm, norm_ar(nm), opt_en(bd.get("name_en"), 60)))
                except sqlite3.IntegrityError: raise E(409, "التخصص موجود")
                audit(c, u["id"], "specialty.add", str(cur.lastrowid), {"name": nm, "name_en": opt_en(bd.get("name_en"), 60)}); c.commit(); return self.send(201, {"id": cur.lastrowid})
            m = re.fullmatch(r"/api/admin/specialties/(\d+)", path)
            if method == "POST" and m:
                self.need(u, "admin"); d = self.body(); sp = c.execute("SELECT * FROM specialties WHERE id=?", (int(m[1]),)).fetchone()
                if not sp: raise E(404, "غير موجود")
                nm = str(d.get("name_ar", sp["name_ar"])).strip()[:60]; act = 1 if d.get("is_active", sp["is_active"]) in (1, True) else 0
                if len(nm) < 2: raise E(400, "اسم التخصص مطلوب")
                nen = opt_en(d["name_en"], 60) if "name_en" in d else sp["name_en"]
                try: c.execute("UPDATE specialties SET name_ar=?,name_norm=?,name_en=?,is_active=? WHERE id=?", (nm, norm_ar(nm), nen, act, sp["id"]))
                except sqlite3.IntegrityError: raise E(409, "التخصص موجود")
                audit(c, u["id"], "specialty.update", m[1], {"name": nm, "is_active": act}); c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/doctors":
                qq = norm_search(q.get("q", [""])[0]); toks = qq.split(); sid = toint(q.get("specialty_id", [0])[0]); _rp = toint(q.get("region_id", [0])[0])  # تطبيع البحث المشترك: الألقاب/الأنواع بتتشال قبل التقطيع
                # نطاق الطالب: منطقة حسابه المحفوظة، أو هيدر X-Region-Id، أو منطقته كزائر — مش بارام حر.
                # «كل المناطق» للأدمن/الموظف بس — نفس قاعدة المحلات (shops.py:all_regions)، وأي حد تاني البارام بيُتجاهل.
                _allr = (q.get("all_regions", [""])[0] or "").strip() == "1" and bool(u) and u["role"] in ("admin", "staff")
                _drid = region_scope.list_region(c, u, q, self.headers) or 0
                sql = DSEL + " WHERE" + PUBW; args = []
                if sid: sql += " AND d.specialty_id=?"; args.append(sid)
                if not _allr:
                    if not _drid:  # بلا منطقة معروفة: فاضي + إشارة «اختار منطقتك»، مش القايمة الوطنية
                        return self.send(200, [], extra={"X-Needs-Region": "1", "X-Total-Count": "0", "X-Has-More": "0"})
                    scope = region_scope_governorate(c, _drid)  # نفس اتساع الصيدليات (أسلاف + فروع) بسقف المحافظة
                    sql += " AND d.region_id IN (%s)" % ",".join("?" * len(scope)); args += scope
                rows = c.execute(sql, args).fetchall(); out = []
                for r in rows:
                    hay = " ".join((r["name_norm"], norm_ar(r["name_en"] if "name_en" in r.keys() else ""), norm_ar(r["specialty"]), norm_ar(r["clinic_name"]), norm_ar(r["clinic_name_en"] if "clinic_name_en" in r.keys() else "")))  # الإنجليزي داخل البحث
                    if all(t in hay for t in toks): out.append((0 if toks and r["name_norm"].startswith(toks[0]) else 1, r["name_norm"], r))
                out.sort(key=lambda x: x[:2])
                _dtotal = len(out)  # سقف على الرد: الافتراضي 100 والأقصى 200، و?offset= للصفحة التالية؛ X-Total-Count/X-Has-More بيقولوا إن فيه أكتر
                _dlim = min(max(toint(q.get("limit", [100])[0], 100), 1), 200); _doff = max(toint(q.get("offset", [0])[0], 0), 0)
                out = out[_doff:_doff + _dlim]
                _rn = c.execute("SELECT name_ar FROM regions WHERE id=?", (_drid,)).fetchone() if _drid else None
                _dx = {"X-Total-Count": str(_dtotal), "X-Has-More": "1" if _doff + len(out) < _dtotal else "0"}
                if _drid: _dx.update({"X-Region-Id": str(_drid), "X-Region-Name": quote(_rn[0] or "")})
                # _tag_or بتكتب region_name من العمود العربي؛ لطلب إنجليزي بنمرّر كاش
                # بأسماء المناطق بلغة الطلب، فمافيش تغيير في _tag_or نفسها ولا في الشكل.
                _rc = {}
                if prefs.wants_en(self.headers):
                    for _rr in {r["region_id"] for _, _, r in out}:
                        _q1 = c.execute("SELECT " + _names.name_sql("", True) + " FROM regions WHERE id=?", (_rr,)).fetchone()
                        if _q1: _rc[_rr] = _q1[0]
                return self.send(200, _tag_or(c, [doc_row(r, False) for _, _, r in out], [r["region_id"] for _, _, r in out], _drid or None, _rc or None), extra=_dx)
            m = re.fullmatch(r"/api/doctors/(\d+)/photo", path)
            if method == "GET" and m:  # public, but only for published doctors; unpublished photos stay admin-only (via /api/files)
                r = c.execute(DSEL + " WHERE d.id=? AND" + PUBW, (int(m[1]),)).fetchone()
                if not r: raise E(404, "لا توجد صورة")
                return send_photo(r)
            m = re.fullmatch(r"/api/doctors/(\d+)(/contact)?", path)
            if method == "GET" and m:
                r = c.execute(DSEL + " WHERE d.id=? AND" + PUBW, (int(m[1]),)).fetchone()
                if not r: raise E(404, "الطبيب غير موجود")
                # بوابة المنطقة قبل التفريع: لازم تمسك /contact كمان، مش القراءة العامة بس.
                # (كانت جوه `if not m[2]` فمسار /contact كان بيفتح بيانات تواصل طبيب في منطقة تانية.)
                if m[2]: self.need(u)  # 401 الأول: أرقام التواصل للمسجّلين، وقبل أي فحص منطقة
                _g = _region_gate(c, u, r["region_id"], region_scope.request_region(c, q, self.headers))
                if _g: return self.send(403, _g)
                if not m[2]:  # القراءة العامة: نفس البوابة اللي فوق اتطبقت خلاص
                    return self.send(200, doc_row(r, False))
                contact_guard(c, u, "doctor.contact", m[1])
                return self.send(200, {"name_ar": r["name_ar"], "name_en": r["name_en"], "phone": r["phone"], "whatsapp": r["whatsapp"]})
            if method == "GET" and path == "/api/admin/doctors":
                self.need(u, "admin", "staff"); return self.send(200, [doc_row(r) for r in c.execute(DSEL + " ORDER BY d.id DESC LIMIT 200")])
            if method == "POST" and path == "/api/admin/doctors":
                self.need(u, "admin"); d = self.body(); v = doc_clean(d); now = int(time.time()); _, ph = photo_arg(d, None, "doctors")
                cur = c.execute("INSERT INTO doctors(name_ar,name_norm,name_en,specialty_id,region_id,clinic_name,clinic_name_en,address,address_en,schedule,phone,whatsapp,bio,photo_file_id,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,0,?,?)", (v["name_ar"], norm_ar(v["name_ar"]), v["name_en"], v["specialty_id"], v["region_id"], v["clinic_name"], v["clinic_name_en"], v["address"], v["address_en"], v["schedule"], v["phone"], v["whatsapp"], v["bio"], ph, now, now))
                audit(c, u["id"], "doctor.add", str(cur.lastrowid)); c.commit(); return self.send(201, {"id": cur.lastrowid, "is_published": 0})  # always created unpublished
            m = re.fullmatch(r"/api/admin/doctors/(\d+)(/publish)?", path)
            if method == "POST" and m:
                self.need(u, "admin"); cur = c.execute("SELECT * FROM doctors WHERE id=?", (int(m[1]),)).fetchone()
                if not cur: raise E(404, "غير موجود")
                d = self.body()
                if m[2]:
                    pub = 1 if d.get("published") in (1, True) else 0
                    if pub: doc_complete(doc_clean({}, cur))
                    c.execute("UPDATE doctors SET is_published=?,updated_at=? WHERE id=?", (pub, int(time.time()), cur["id"])); audit(c, u["id"], "doctor.publish" if pub else "doctor.unpublish", m[1]); c.commit(); return self.send(200, {"is_published": pub})
                v = doc_clean(d, cur)
                if cur["is_published"]: doc_complete(v)  # a published profile can't be edited into an incomplete one
                chg, ph = photo_arg(d, cur, "doctors"); ph = ph if chg else cur["photo_file_id"]
                c.execute("UPDATE doctors SET name_ar=?,name_norm=?,name_en=?,specialty_id=?,region_id=?,clinic_name=?,clinic_name_en=?,address=?,address_en=?,schedule=?,phone=?,whatsapp=?,bio=?,photo_file_id=?,updated_at=? WHERE id=?", (v["name_ar"], norm_ar(v["name_ar"]), v["name_en"], v["specialty_id"], v["region_id"], v["clinic_name"], v["clinic_name_en"], v["address"], v["address_en"], v["schedule"], v["phone"], v["whatsapp"], v["bio"], ph, int(time.time()), cur["id"]))
                audit(c, u["id"], "doctor.update", m[1], {"photo": "changed" if chg else "kept"}); c.commit()
                if chg and cur["photo_file_id"] != ph: drop_photo(cur["photo_file_id"])
                return self.send(200, {"ok": True})
            # ---- معامل التحاليل: تُضاف يدويًا من الإدارة وتُنشر بعد اكتمال العنوان ووسيلة التواصل؛ بيانات نشاط تجاري فتُعرض أرقامها كالعيادات
            LSEL = "SELECT l.*,COALESCE(NULLIF(rg.name_en,''),rg.name_ar) region_name FROM labs l JOIN regions rg ON rg.id=l.region_id"
            LPUB = " l.is_published=1 AND rg.is_active=1"
            def lab_row(r, admin=False):
                d = {k: r[k] for k in ("id", "name_ar", "name_en", "region_id", "region_name", "address", "address_en", "hours", "hours_en", "tests", "home_visit")}
                d["photo_url"] = "/api/labs/%d/photo?v=%d" % (r["id"], r["photo_file_id"]) if r["photo_file_id"] else None
                if admin: d.update(phone=r["phone"], whatsapp=r["whatsapp"], is_published=r["is_published"], photo_file_id=r["photo_file_id"])  # public numbers: /api/labs/<id>/contact
                return d
            def lab_clean(d, cur=None):
                g = lambda k: str(d.get(k, cur[k] if cur is not None and cur[k] is not None else "") if k in d or cur is not None else "").strip()
                v = {k: g(k) for k in ("name_ar", "name_en", "address", "address_en", "hours", "hours_en", "tests", "phone", "whatsapp")}
                v["region_id"] = d.get("region_id", cur["region_id"] if cur is not None else None)
                v["home_visit"] = 1 if d.get("home_visit", cur["home_visit"] if cur is not None else 0) in (1, True) else 0
                if len(v["name_ar"]) < 3: raise E(400, "اسم المعمل مطلوب")
                if not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (v["region_id"],)).fetchone(): raise E(400, "المنطقة غير مفعّلة")
                for k in ("phone", "whatsapp"):
                    if v[k] and not re.fullmatch(r"\+?\d{7,15}", v[k]): raise E(400, "رقم غير صالح: " + k)
                for k, n in (("name_ar", 120), ("name_en", 120), ("address", 300), ("address_en", 200), ("hours", 500), ("hours_en", 500), ("tests", 1000)): v[k] = v[k][:n]
                v["name_en"] = opt_en(v["name_en"], 120)
                v["address_en"] = opt_en(v["address_en"], 200)  # إنجليزي اختياري: فاضي = NULL
                v["hours_en"] = opt_en(v["hours_en"], 500)
                return v
            def lab_complete(v):
                if not v["address"]: raise E(409, "أدخل عنوان المعمل قبل النشر")
                if not (v["phone"] or v["whatsapp"]): raise E(409, "أدخل رقم هاتف أو واتساب قبل النشر")
            if method == "GET" and path == "/api/labs":
                toks = norm_search(q.get("q", [""])[0]).split(); _rp = toint(q.get("region_id", [0])[0]); lim = min(max(toint(q.get("limit", [50])[0], 50), 1), 50)
                # نطاق الطالب: منطقة حسابه المحفوظة، أو هيدر X-Region-Id، أو منطقته كزائر — مش بارام حر.
                # «كل المناطق» للأدمن/الموظف بس — نفس قاعدة المحلات والأطباء.
                _allr = (q.get("all_regions", [""])[0] or "").strip() == "1" and bool(u) and u["role"] in ("admin", "staff")
                _lrid0 = region_scope.list_region(c, u, q, self.headers) or 0
                sql = LSEL + " WHERE" + LPUB; args = []
                if not _allr:
                    if not _lrid0:  # بلا منطقة معروفة: فاضي + إشارة «اختار منطقتك»، مش القايمة الوطنية
                        return self.send(200, [], extra={"X-Needs-Region": "1"})
                    scope = region_scope_governorate(c, _lrid0)
                    sql += " AND l.region_id IN (%s)" % ",".join("?" * len(scope)); args += scope
                out = []
                for r in c.execute(sql, args).fetchall():
                    hay = " ".join((r["name_norm"], norm_ar(r["name_en"] if "name_en" in r.keys() else ""), norm_ar(r["tests"])))  # الإنجليزي داخل البحث
                    if all(t in hay for t in toks): out.append((0 if toks and r["name_norm"].startswith(toks[0]) else 1, r["name_norm"], r))
                out.sort(key=lambda x: x[:2])
                _ltotal = len(out)  # زي /api/doctors: سقف 50 للصفحة + offset + X-Has-More عشان «شوف المزيد» يشتغل للمعامل
                _loff = max(toint(q.get("offset", [0])[0], 0), 0)
                _lpage = out[_loff:_loff + lim]
                _lrid = _lrid0
                _lrn = c.execute("SELECT name_ar FROM regions WHERE id=?", (_lrid,)).fetchone() if _lrid else None
                _lx = {"X-Total-Count": str(_ltotal), "X-Has-More": "1" if _loff + len(_lpage) < _ltotal else "0"}
                if _lrid: _lx.update({"X-Region-Id": str(_lrid), "X-Region-Name": quote(_lrn[0] or "")})
                return self.send(200, _tag_or(c, [lab_row(r) for _, _, r in _lpage], [r["region_id"] for _, _, r in _lpage], _lrid or None),
                                 extra=_lx)
            m = re.fullmatch(r"/api/labs/(\d+)/photo", path)
            if method == "GET" and m:
                r = c.execute(LSEL + " WHERE l.id=? AND" + LPUB, (int(m[1]),)).fetchone()
                if not r: raise E(404, "لا توجد صورة")
                return send_photo(r)
            m = re.fullmatch(r"/api/labs/(\d+)(/contact)?", path)
            if method == "GET" and m:
                r = c.execute(LSEL + " WHERE l.id=? AND" + LPUB, (int(m[1]),)).fetchone()
                if not r: raise E(404, "المعمل غير موجود")
                # بوابة المنطقة قبل التفريع: نفس إصلاح الأطباء — /contact كان بيفلت من البوابة.
                if m[2]: self.need(u)  # 401 الأول (زي الأطباء)
                _g = _region_gate(c, u, r["region_id"], region_scope.request_region(c, q, self.headers))
                if _g: return self.send(403, _g)
                if not m[2]:
                    return self.send(200, lab_row(r))
                contact_guard(c, u, "lab.contact", m[1])
                return self.send(200, {"name_ar": r["name_ar"], "phone": r["phone"], "whatsapp": r["whatsapp"]})
            if method == "GET" and path == "/api/admin/labs":
                self.need(u, "admin", "staff"); return self.send(200, [lab_row(r, True) for r in c.execute(LSEL + " ORDER BY l.id DESC LIMIT 200")])
            if method == "POST" and path == "/api/admin/labs":
                self.need(u, "admin"); d = self.body(); v = lab_clean(d); now = int(time.time()); _, ph = photo_arg(d, None, "labs")
                cur = c.execute("INSERT INTO labs(name_ar,name_norm,name_en,region_id,address,address_en,hours,hours_en,tests,home_visit,phone,whatsapp,photo_file_id,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,0,?,?)", (v["name_ar"], norm_ar(v["name_ar"]), v["name_en"], v["region_id"], v["address"], v["address_en"], v["hours"], v["hours_en"], v["tests"], v["home_visit"], v["phone"], v["whatsapp"], ph, now, now))
                audit(c, u["id"], "lab.add", str(cur.lastrowid)); c.commit(); return self.send(201, {"id": cur.lastrowid, "is_published": 0})  # always created unpublished
            m = re.fullmatch(r"/api/admin/labs/(\d+)(/publish)?", path)
            if method == "POST" and m:
                self.need(u, "admin"); cur = c.execute("SELECT * FROM labs WHERE id=?", (int(m[1]),)).fetchone()
                if not cur: raise E(404, "غير موجود")
                d = self.body()
                if m[2]:
                    pub = 1 if d.get("published") in (1, True) else 0
                    if pub: lab_complete(lab_clean({}, cur))
                    c.execute("UPDATE labs SET is_published=?,updated_at=? WHERE id=?", (pub, int(time.time()), cur["id"])); audit(c, u["id"], "lab.publish" if pub else "lab.unpublish", m[1]); c.commit(); return self.send(200, {"is_published": pub})
                v = lab_clean(d, cur)
                if cur["is_published"]: lab_complete(v)  # a published profile can't be edited into an incomplete one
                chg, ph = photo_arg(d, cur, "labs"); ph = ph if chg else cur["photo_file_id"]
                c.execute("UPDATE labs SET name_ar=?,name_norm=?,name_en=?,region_id=?,address=?,address_en=?,hours=?,hours_en=?,tests=?,home_visit=?,phone=?,whatsapp=?,photo_file_id=?,updated_at=? WHERE id=?", (v["name_ar"], norm_ar(v["name_ar"]), v["name_en"], v["region_id"], v["address"], v["address_en"], v["hours"], v["hours_en"], v["tests"], v["home_visit"], v["phone"], v["whatsapp"], ph, int(time.time()), cur["id"]))
                audit(c, u["id"], "lab.update", m[1], {"photo": "changed" if chg else "kept"}); c.commit()
                if chg and cur["photo_file_id"] != ph: drop_photo(cur["photo_file_id"])
                return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/admin/orders":
                self.need(u, "admin", "staff"); st = q.get("status", [None])[0]
                if st in (None, "", "all"): st = None  # "all" = بلا فلتر (كانت بتتقارن كحالة حرفية فترجع فاضية)
                return self.send(200, [dict(r) for r in c.execute("SELECT o.id,o.status,o.fee,o.commission,o.comm_type,o.comm_value,o.origin_type,o.pickup_text,o.dropoff_text,o.created_at,o.courier_id,o.region_id,o.vehicle_type,o.fare_status,o.search_started_at,o.version,cu.name customer,co.name courier,(SELECT detail FROM audit_log WHERE action='order.dispute' AND target=CAST(o.id AS TEXT) ORDER BY id DESC LIMIT 1) dispute FROM delivery_orders o JOIN users cu ON cu.id=o.customer_id LEFT JOIN users co ON co.id=o.courier_id WHERE (?1 IS NULL OR o.status=?1) ORDER BY o.id DESC LIMIT 100", (st,))])
            if method == "POST" and path == "/api/admin/users/activate":
                self.need(u, "admin")
                d = self.body(); ph = str(d.get("phone", "")).strip(); nm = str(d.get("name", "")).strip()
                if not PHONE.match(ph): raise E(400, "رقم الهاتف غير صحيح")
                if not nm or len(nm) > 100: raise E(400, "اكتب اسم العميل (حتى 100 حرف)")
                # Admin must verify phone ownership out-of-band before using this recovery path.
                if c.execute("SELECT 1 FROM users WHERE phone=?", (ph,)).fetchone():
                    raise E(409, "يوجد حساب بهذا الرقم بالفعل؛ ابحث عنه واستخدم استعادة كلمة المرور عند الحاجة")
                now = int(time.time()); sl = secrets.token_hex(16)
                # Never expose a generated password; the customer sets their own password with a one-time code.
                unknown_pw = secrets.token_urlsafe(48)
                code = "%08d" % secrets.randbelow(10 ** 8); rsl = secrets.token_hex(16)
                try:
                    c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,created_at) VALUES(?,?,?,?, 'customer', ?)",
                              (ph, nm, hpw(unknown_pw, sl), sl, now))
                except sqlite3.IntegrityError:
                    raise E(409, "يوجد حساب بهذا الرقم بالفعل")
                uid = c.execute("SELECT id FROM users WHERE phone=?", (ph,)).fetchone()["id"]
                c.execute("INSERT INTO password_resets(user_id,code_hash,salt,expires,attempts,issued_by,created_at) VALUES(?,?,?,?,0,?,?)",
                          (uid, hp(code, rsl), rsl, now + 1800, u["id"], now))
                c.execute("DELETE FROM phone_verifications WHERE phone=? AND purpose='register'", (ph,))
                audit(c, u["id"], "account.admin_activated", ph, {"user_id": uid, "password_setup": "one_time_code"})
                c.commit()
                return self.send(201, {"ok": True, "user_id": uid, "name": nm, "phone": ph, "setup_code": code, "expires_in": 1800})
            if method == "GET" and path == "/api/admin/users":
                self.need(u, "admin"); t = "%" + q.get("q", [""])[0].strip() + "%"
                return self.send(200, [dict(r) for r in c.execute("SELECT id,name,phone,role,status,created_at FROM users WHERE name LIKE ? OR phone LIKE ? ORDER BY id DESC LIMIT 50", (t, t))])
            if method == "GET" and path == "/api/admin/verifications":  # pending requests; the code itself is NOT shown: the admin must read it from the WhatsApp message
                self.need(u, "admin", "staff")
                return self.send(200, [dict(r) for r in c.execute("SELECT phone,purpose,created_at,expires FROM phone_verifications WHERE verified_at IS NULL AND expires>? ORDER BY created_at DESC LIMIT 100", (int(time.time()),))])
            if method == "POST" and path == "/api/admin/verifications/confirm":  # manual mode: the admin saw a WhatsApp message from this phone containing this code
                self.need(u, "admin", "staff"); d = self.body(); ph, code, purpose = str(d.get("phone", "")), str(d.get("code", "")).translate(AR_DIGITS).strip(), str(d.get("purpose", "register"))
                if not PHONE.match(ph) or purpose not in ("register", "reset"): raise E(400, "بيانات غير صحيحة")
                if not wa_ingest_manual(c, ph, purpose, code): raise E(400, "الكود غير مطابق أو منتهي")
                audit(c, u["id"], "phone.verified", ph, {"purpose": purpose, "via": "admin"}); c.commit(); return self.send(200, {"ok": True})
            m = re.fullmatch(r"/api/admin/users/(\d+)/reset-code", path)
            if method == "POST" and m:  # admin issues a one-time code AFTER verifying the user's identity out-of-band; the code is shown once and stored hashed
                self.need(u, "admin"); uid = int(m[1]); t = c.execute("SELECT role,phone FROM users WHERE id=?", (uid,)).fetchone()
                if not t: raise E(404, "المستخدم غير موجود")
                if uid == u["id"] or t["role"] == "admin": raise E(409, "لا يمكن إصدار كود لحساب مدير")
                code = "%08d" % secrets.randbelow(10 ** 8); sl = secrets.token_hex(16); now = int(time.time())
                c.execute("INSERT INTO password_resets(user_id,code_hash,salt,expires,attempts,issued_by,created_at) VALUES(?,?,?,?,0,?,?) ON CONFLICT(user_id) DO UPDATE SET code_hash=excluded.code_hash,salt=excluded.salt,expires=excluded.expires,attempts=0,issued_by=excluded.issued_by,created_at=excluded.created_at", (uid, hp(code, sl), sl, now + 1800, u["id"], now))
                audit(c, u["id"], "password.reset_code", str(uid)); c.commit(); return self.send(200, {"code": code, "expires_in": 1800, "phone": t["phone"]})
            m = re.fullmatch(r"/api/admin/users/(\d+)/(suspend|activate)", path)  # إيقاف/تفعيل حساب عميل (قرار المالك 6 ديسمبر 2026)
            if method == "POST" and m:
                self.need(u, "admin"); uid = int(m[1]); why = str((self.body() or {}).get("reason", "")).strip()[:300]
                t = c.execute("SELECT role,status FROM users WHERE id=?", (uid,)).fetchone()
                if not t: raise E(404, "المستخدم غير موجود")
                if t["role"] == "admin": raise E(409, "لا يمكن إيقاف حساب مدير")
                if uid == u["id"]: raise E(409, "لا يمكن إيقاف حسابك أنت")
                st = "suspended" if m[2] == "suspend" else "active"
                c.execute("UPDATE users SET status=? WHERE id=?", (st, uid))
                if st == "suspended": c.execute("DELETE FROM sessions WHERE user_id=?", (uid,))  # كل التوكنات القائمة تموت فورًا
                audit(c, u["id"], "user." + st, str(uid), {"reason": why} if why else None)
                c.commit(); return self.send(200, {"ok": True, "status": st, "sessions_revoked": st == "suspended"})
            m = re.fullmatch(r"/api/admin/users/(\d+)/role", path)
            if method == "POST" and m:
                self.need(u, "admin"); d = self.body(); role = d.get("role"); uid = int(m[1])
                if role not in ("customer", "seller", "medical_provider", "staff", "admin"): raise E(400, "دور غير مسموح (المندوب يُعتمد من طلبات الانضمام)")
                t = c.execute("SELECT role FROM users WHERE id=?", (uid,)).fetchone()
                if not t or uid == u["id"] or t["role"] == "courier" or t["role"] == role: raise E(409, "لا يمكن تغيير دور هذا الحساب")
                if t["role"] == "admin" and role != "admin":
                    import community as _cm
                    if _cm.owner_user_id(c) == uid: raise E(409, "ده مالك الدايرة. غيّر المالك من إعدادات الدايرة الأول قبل تنزيل دوره")
                if role == "admin" or t["role"] == "admin":  # الترقية لأدمن أو تنزيل أدمن: تأكيد بكلمة مرور الأدمن الحالي (بحد معدل)
                    _k = "admrole|%d" % u["id"]
                    if throttled(c, _k, 5, 900): raise E(429, "محاولات كثيرة، حاول بعد 15 دقيقة")
                    if not pw_check(str(d.get("password", "")), u["salt"], u["pw_hash"])[0]: note_fail(c, _k); raise E(403, "كلمة المرور غير صحيحة")
                    throttle_reset(c, _k)
                c.execute("UPDATE users SET role=? WHERE id=?", (role, uid))
                c.execute("DELETE FROM staff_grants WHERE user_id=?", (uid,))  # تغيير الدور يبدأ من الافتراضي (لا تبقى استثناءات قديمة)
                audit(c, u["id"], "user.role", str(uid), {"from": t["role"], "to": role}); c.commit(); return self.send(200, {"ok": True})
            m = re.fullmatch(r"/api/admin/orders/(\d+)/(cancel|reassign)", path)
            if method == "POST" and m:
                self.need(u, "admin"); oid = int(m[1]); o = c.execute("SELECT status,customer_id,courier_id FROM delivery_orders WHERE id=?", (oid,)).fetchone()
                if not o: raise E(404, "غير موجود")
                why = re.sub(r"\s+", " ", str((self.body() or {}).get("reason") or "")).strip()[:200]  # سبب اختياري من الأدمن — بيوصل للعميل والمندوب
                frm, to, ccl = (("searching", "assigned", "heading_pickup", "picked_up", "heading_customer", "arrived", "awaiting_confirmation", "disputed"), "cancelled", "") if m[2] == "cancel" else (("assigned", "heading_pickup"), "searching", ",courier_id=NULL," + fare_reset_sql(c, oid))
                now = int(time.time()); ccl += ",search_started_at=%d" % now if m[2] == "reassign" else ""  # إعادة التعيين = بحث جديد كامل (نافذة بحث جديدة)
                if not c.execute("UPDATE delivery_orders SET status=?,updated_at=?" + ccl + " WHERE id=? AND status IN (%s)" % ",".join("?" * len(frm)), (to, now, oid, *frm)).rowcount: raise E(409, "لا يمكن تنفيذ ذلك في الحالة الحالية")
                if m[2] == "reassign": c.execute("DELETE FROM order_offers WHERE order_id=?", (oid,))  # وإلا لا يرى الطلب كل مندوب سبق أن عُرض عليه (صفوف lost/accepted القديمة)
                ev(oid, o["status"], to); audit(c, u["id"], "order." + m[2], str(oid), None)
                if m[2] == "cancel":  # المرحلة 28: العمولة تُخصم عند التسليم، فإلغاء الإدارة بعدها يعكسها تلقائيًا (مرة واحدة) كما كان الإلغاء = لا عمولة
                    ent = c.execute("SELECT user_id,amount FROM wallet_entries WHERE kind='commission' AND ref_type='order' AND ref_id=?", (oid,)).fetchone()
                    if ent and c.execute("INSERT OR IGNORE INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (ent["user_id"], "reversal", -ent["amount"], "order", oid, now)).rowcount: audit(c, u["id"], "order.reverse_commission", str(oid), {"reason": "إلغاء إداري", "amount": -ent["amount"], "auto": True})
                if m[2] == "cancel":  # 7 ديسمبر: الإلغاء الإداري كان بيحفظ الحالة وبس — العميل والمندوب ما كانش بيوصلهم push ولا سبب الإلغاء (نفس عيب مسار السلة)
                    _why_txt = ("طلب #%d — الإدارة لغت الطلب" % oid) + ((": " + why) if why else "")
                    for _uid, _title, _link, _rt in ((o["customer_id"], "اتلغى طلب التوصيل من الإدارة", "orders", "order"),
                                                     (o["courier_id"], "اتلغى الطلب اللي معاك من الإدارة", "courier", "courier_order")):
                        if not _uid: continue
                        c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) SELECT ?,?,?,?,?,?,?,? WHERE NOT EXISTS (SELECT 1 FROM notifications WHERE user_id=? AND kind=? AND ref_type=? AND ref_id=?)",
                                  (_uid, "order.admin_cancel", _title, _why_txt, _link, _rt, oid, now, _uid, "order.admin_cancel", _rt, oid))
                c.commit()
                if m[2] == "reassign": push_new_order(oid)  # نبّه المناديب مثل الطلب الجديد
                if m[2] == "cancel":
                    push_stop_order(oid)  # وقّف حلقة الإرسال المتكرر فورًا بدل ما تستنى الجولة الجاية
                    if o["customer_id"]: order_update_push(o["customer_id"], oid)
                    if o["courier_id"]: courier_order_push(o["courier_id"], oid)
                return self.send(200, {"status": to})
            m = re.fullmatch(r"/api/admin/orders/(\d+)/couriers", path)
            if method == "GET" and m:
                self.need(u, "admin"); oid = int(m[1])
                o = c.execute("SELECT region_id,vehicle_type,status,commission FROM delivery_orders WHERE id=?", (oid,)).fetchone()
                if not o: raise E(404, "غير موجود")
                try: pend = bool(c.execute("SELECT 1 FROM fare_counters WHERE kind='delivery' AND order_id=? AND status='pending'", (oid,)).fetchone())
                except sqlite3.Error: pend = False
                out = []
                for r in c.execute("SELECT cr.user_id id,u.name,u.phone,cr.region_id,cr.vehicle_type,cr.is_available,cr.last_seen,COALESCE(NULLIF(rg.name_en,''),rg.name_ar) region_name FROM couriers cr JOIN users u ON u.id=cr.user_id LEFT JOIN regions rg ON rg.id=cr.region_id WHERE cr.status='approved' AND u.role='courier' ORDER BY cr.is_available DESC,u.name LIMIT 300").fetchall():
                    d = dict(r); covers = False
                    if r["region_id"]:
                        covers = bool(c.execute("SELECT 1 FROM regions rr WHERE rr.id=? AND (rr.id IN " + COVER + " OR rr.id IN " + COVER_REV + ")", (o["region_id"], r["region_id"], r["region_id"])).fetchone())
                    _bal, free = wallet_free(c, r["id"])
                    d["covers_order"] = covers; d["available_balance"] = round(free, 2)
                    d["rejected_before"] = bool(c.execute("SELECT 1 FROM order_offers WHERE order_id=? AND courier_id=? AND status='rejected'", (oid, r["id"])).fetchone())
                    d["blocked"] = ("counter_offer" if pend else "region" if not covers else
                                    "vehicle" if (r["vehicle_type"] or "") != (o["vehicle_type"] or "") else
                                    "balance" if free < float(o["commission"] or 0) else None)
                    out.append(d)
                return self.send(200, out)
            m = re.fullmatch(r"/api/admin/orders/(\d+)/assign", path)
            if method == "POST" and m:  # م88: تعيين مندوب لطلب في البحث، أو تحويل الطلب من مندوب لمندوب قبل الاستلام
                self.need(u, "admin"); oid = int(m[1]); d_ = self.body()
                try: cid = int(d_.get("courier_id") or 0)
                except (TypeError, ValueError): raise E(400, "اختار مندوب")
                try: exp_v = int(d_.get("expected_version"))
                except (TypeError, ValueError): raise E(400, "حدّث الصفحة — الطلب اتغيّر")
                why = re.sub(r"\s+", " ", str(d_.get("reason") or "")).strip()[:500]
                if not cid: raise E(400, "اختار مندوب")
                c.commit(); c.execute("BEGIN IMMEDIATE"); now = int(time.time())
                try:
                    o = c.execute("SELECT status,courier_id,customer_id,region_id,vehicle_type,commission,version FROM delivery_orders WHERE id=?", (oid,)).fetchone()
                    if not o: raise E(404, "غير موجود")
                    if o["version"] != exp_v: raise E(409, "حدّث الصفحة — الطلب اتغيّر")
                    st, old_c = o["status"], o["courier_id"]
                    if st == "searching" and not old_c: mode = "assign"
                    elif st in ("assigned", "heading_pickup") and old_c and old_c != cid:
                        mode = "transfer"
                        if len(why) < 3: raise E(400, "اكتب سبب تغيير المندوب")
                    elif old_c == cid: raise E(409, "الطلب مسند للمندوب ده بالفعل")
                    else: raise E(409, "مش ممكن دلوقتي — الطلب في حالة «%s»" % _ORDER_STATUS_AR.get(st, st))
                    cr = c.execute("SELECT cr.user_id,cr.region_id,cr.vehicle_type,u.name FROM couriers cr JOIN users u ON u.id=cr.user_id WHERE cr.user_id=? AND cr.status='approved' AND u.role='courier'", (cid,)).fetchone()
                    if not cr: raise E(404, "المندوب غير موجود أو غير معتمد")
                    if (cr["vehicle_type"] or "") != (o["vehicle_type"] or ""): raise E(409, "الطلب محتاج نوع مركبة مختلف عن مركبة المندوب")
                    if not c.execute("SELECT 1 FROM regions rr WHERE rr.id=? AND (rr.id IN " + COVER + " OR rr.id IN " + COVER_REV + ")", (o["region_id"], cr["region_id"], cr["region_id"])).fetchone():
                        audit(c, u["id"], "order.admin_assign_denied", str(oid), {"courier_id": cid, "why": "out_of_region"}); c.commit()
                        raise E(409, "المندوب «%s» مش بيغطي منطقة الطلب — اختار مندوب من نفس المنطقة أو منطقة مجاورة" % (cr["name"] or ""))
                    try:
                        if c.execute("SELECT 1 FROM fare_counters WHERE kind='delivery' AND order_id=? AND status='pending'", (oid,)).fetchone():
                            raise E(409, "فيه قاومة أجرة معلقة على الطلب — لازم تتقفل الأول")
                    except sqlite3.Error: pass
                    _bal, free = wallet_free(c, cid)
                    if free < float(o["commission"] or 0):
                        audit(c, u["id"], "order.admin_assign_denied", str(oid), {"courier_id": cid, "why": "insufficient_balance", "available": free, "commission": o["commission"]}); c.commit()
                        raise E(409, "رصيد المندوب المتاح %s ج ما يغطيش عمولة الطلب %s ج — اشحن محفظته أو اختار مندوب تاني" % (("%.2f" % float(free)).rstrip("0").rstrip("."), ("%.2f" % float(o["commission"] or 0)).rstrip("0").rstrip(".")))
                    if mode == "assign":
                        n = c.execute("UPDATE delivery_orders SET status='assigned',courier_id=?,version=version+1,updated_at=? WHERE id=? AND status='searching' AND courier_id IS NULL AND version=?", (cid, now, oid, exp_v)).rowcount
                    else:  # تحويل قبل الاستلام فقط: نفس مجموعة الحالات اللي بيسمح بيها التحرير التلقائي في sweep
                        n = c.execute("UPDATE delivery_orders SET courier_id=?,version=version+1,updated_at=? WHERE id=? AND status IN('assigned','heading_pickup') AND courier_id=? AND version=?", (cid, now, oid, old_c, exp_v)).rowcount
                    if not n: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                    if mode == "transfer":
                        c.execute("UPDATE order_offers SET status='admin_pulled',responded_at=? WHERE order_id=? AND courier_id=? AND status='accepted'", (now, oid, old_c))
                    c.execute("UPDATE order_offers SET status='lost',responded_at=? WHERE order_id=? AND courier_id!=? AND status IN('offered','expired')", (now, oid, cid))
                    c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at,responded_at) VALUES(?,?,'accepted',?,?) ON CONFLICT(order_id,courier_id) DO UPDATE SET status='accepted',responded_at=excluded.responded_at", (oid, cid, now, now))
                    if mode == "assign": ev(oid, "searching", "assigned")
                    audit(c, u["id"], "order.admin_" + mode, str(oid), {"courier_id": cid, "from_courier": old_c, "from_status": st, "reason": why or None, "version": exp_v + 1})
                    c.commit()
                except E: c.rollback() if c.in_transaction else None; raise
                except sqlite3.Error: c.rollback() if c.in_transaction else None; raise
                # بعد الحفظ فقط: إشعارات خارجية (الإشعارات الداخلية كتبتها triggers جوه نفس المعاملة)
                if mode == "assign": push_stop_order(oid)
                if old_c: courier_order_push(old_c, oid)
                courier_order_push(cid, oid); order_update_push(o["customer_id"], oid)
                return self.send(200, {"ok": True, "mode": mode, "courier_id": cid, "version": exp_v + 1})
            m = re.fullmatch(r"/api/delivery/orders/(\d+)/dispute", path)
            if method == "POST" and m:
                self.need(u); oid = int(m[1]); why = str(self.body().get("reason", "")).strip()
                if len(why) < 3: raise E(400, "اذكر سبب الاعتراض")
                if not c.execute("SELECT 1 FROM delivery_orders WHERE id=? AND customer_id=?", (oid, u["id"])).fetchone(): raise E(404, "غير موجود")
                if not c.execute("UPDATE delivery_orders SET status='disputed',updated_at=? WHERE id=? AND status='awaiting_confirmation'", (int(time.time()), oid)).rowcount: raise E(409, "لا يمكن الاعتراض في الحالة الحالية")
                ev(oid, "awaiting_confirmation", "disputed"); audit(c, u["id"], "order.dispute", str(oid), {"reason": why[:500]}); c.commit(); return self.send(200, {"status": "disputed"})
            m = re.fullmatch(r"/api/admin/orders/(\d+)/(complete|reverse-commission)", path)
            if method == "POST" and m:
                self.need(u, "admin"); oid = int(m[1]); why = str(self.body().get("reason", "")).strip()
                if len(why) < 3: raise E(400, "اذكر السبب")
                o = c.execute("SELECT status FROM delivery_orders WHERE id=?", (oid,)).fetchone()
                if not o: raise E(404, "غير موجود")
                if m[2] == "complete":
                    if not c.execute("UPDATE delivery_orders SET status='completed',updated_at=? WHERE id=? AND status IN('awaiting_confirmation','disputed')", (int(time.time()), oid)).rowcount: raise E(409, "لا يمكن الإكمال في الحالة الحالية")
                    ev(oid, o["status"], "completed"); charge_commission(c, oid); audit(c, u["id"], "order.admin_complete", str(oid), {"reason": why[:500]}); pid_ = provider_delivery.on_completed(c, oid); c.commit(); provider_delivery.after_completed(pid_, oid); return self.send(200, {"status": "completed"})
                ent = c.execute("SELECT user_id,amount FROM wallet_entries WHERE kind='commission' AND ref_type='order' AND ref_id=?", (oid,)).fetchone()
                if o["status"] not in ("completed", "awaiting_confirmation", "disputed", "cancelled") or not ent: raise E(409, "لا توجد عمولة مخصومة لهذا الطلب")
                try: c.execute("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (ent["user_id"], "reversal", -ent["amount"], "order", oid, int(time.time())))
                except sqlite3.IntegrityError: c.rollback(); raise E(409, "سبق عكس هذه العمولة")
                audit(c, u["id"], "order.reverse_commission", str(oid), {"reason": why[:500], "amount": -ent["amount"]}); c.commit(); return self.send(200, {"reversed": -ent["amount"]})
            m = re.fullmatch(r"/api/admin/orders/(\d+)/dispute-resolve", path)
            if method == "POST" and m:  # حسم اعتراض العميل: يقرر مصير العمولة في خطوة واحدة بدل مسار الإكمال/عكس العمولة المنفصلين
                self.need(u, "admin"); oid = int(m[1]); d = self.body()
                outcome = str(d.get("outcome") or "").strip(); why = str(d.get("reason", "")).strip()
                if outcome not in ("customer", "courier"): raise E(400, "حدد نتيجة الاعتراض: customer (لصالح العميل) أو courier (لصالح المندوب)")
                if len(why) < 3: raise E(400, "اذكر سبب القرار")
                o = c.execute("SELECT status FROM delivery_orders WHERE id=?", (oid,)).fetchone()
                if not o: raise E(404, "غير موجود")
                if o["status"] != "disputed": raise E(409, "الطلب مش في حالة اعتراض")
                now = int(time.time()); reversed_amt = 0
                if outcome == "customer":  # الاعتراض صح: العمولة ترجع للمندوب وتُعاد مرة واحدة (UNIQUE(kind,ref_type,ref_id))
                    ent = c.execute("SELECT user_id,amount FROM wallet_entries WHERE kind='commission' AND ref_type='order' AND ref_id=?", (oid,)).fetchone()
                    if ent and c.execute("INSERT OR IGNORE INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", (ent["user_id"], "reversal", -ent["amount"], "order", oid, now)).rowcount:
                        reversed_amt = -ent["amount"]
                else:  # الاعتراض مردود: العمولة تفضل مخصومة (charge_commission idempotent)
                    charge_commission(c, oid)
                if not c.execute("UPDATE delivery_orders SET status='completed',updated_at=? WHERE id=? AND status='disputed'", (now, oid)).rowcount: raise E(409, "تغيّرت حالة الطلب، حدّث الصفحة")
                ev(oid, "disputed", "completed")
                audit(c, u["id"], "order.dispute_resolved", str(oid), {"outcome": outcome, "reason": why[:500], "reversed": reversed_amt})
                pid_ = provider_delivery.on_completed(c, oid); c.commit(); provider_delivery.after_completed(pid_, oid)
                return self.send(200, {"status": "completed", "outcome": outcome, "reversed": reversed_amt})
            m = re.fullmatch(r"/api/admin/prescriptions/(\d+)/reject", path)  # رفض الروشتة من شاشة المتابعة (تغلقها وتفكك حجوزاتها)
            if method == "POST" and m:
                self.need(u, "admin", "staff"); rid = int(m[1]); why = str((self.body() or {}).get("reason", "")).strip()
                if len(why) < 3: raise E(400, "اذكر سبب الرفض")
                pr = c.execute("SELECT status FROM prescriptions WHERE id=?", (rid,)).fetchone()
                if not pr: raise E(404, "غير موجود")
                if pr["status"] == "closed": raise E(409, "الروشتة مغلقة بالفعل")
                c.execute("UPDATE prescriptions SET status='closed' WHERE id=?", (rid,))
                try: c.execute("UPDATE rx_claims SET status='released',released_at=? WHERE prescription_id=? AND status='active'", (int(time.time()), rid))
                except sqlite3.OperationalError: pass
                audit(c, u["id"], "prescription.reject", str(rid), {"reason": why[:300]}); c.commit()
                return self.send(200, {"ok": True, "status": "closed"})
            m = re.fullmatch(r"/api/admin/files/(\d+)/delete", path)  # حذف إداري لصورة/ملف مخالف (أدمن فقط، مُسجَّل، وحماية 409 للملفات المرتبطة)
            if method == "POST" and m:
                self.need(u, "admin"); fid = int(m[1])
                f = c.execute("SELECT * FROM files WHERE id=?", (fid,)).fetchone()
                if not f: raise E(404, "غير موجود")
                linked = (c.execute("SELECT 1 FROM listing_images WHERE file_id=?", (fid,)).fetchone() or c.execute("SELECT 1 FROM product_images WHERE file_id=?", (fid,)).fetchone()
                          or c.execute("SELECT 1 FROM shop_item_images WHERE file_id=?", (fid,)).fetchone() or c.execute("SELECT 1 FROM chat_messages WHERE file_id=?", (fid,)).fetchone()
                          or c.execute("SELECT 1 FROM home_campaigns WHERE image_file_id=?", (fid,)).fetchone()
                          or c.execute("SELECT 1 FROM shops WHERE logo_file_id=? OR cover_file_id=?", (fid, fid)).fetchone()
                          or c.execute("SELECT 1 FROM providers WHERE logo_file_id=? OR cover_file_id=?", (fid, fid)).fetchone()
                          or c.execute("SELECT 1 FROM courier_documents WHERE file_id=?", (fid,)).fetchone()
                          or c.execute("SELECT 1 FROM doctors WHERE photo_file_id=? UNION SELECT 1 FROM labs WHERE photo_file_id=?", (fid, fid)).fetchone())
                if linked: raise E(409, "الملف مرتبط بإعلان أو محادثة أو بطاقة؛ افصله أولًا ثم احذفه")
                why = str((self.body() or {}).get("reason", "")).strip()[:300]
                c.execute("DELETE FROM rx_images WHERE file_id=?", (fid,))
                c.execute("UPDATE prescriptions SET file_id=NULL WHERE file_id=?", (fid,))
                c.execute("DELETE FROM files WHERE id=?", (fid,)); c.commit()
                try: os.remove(os.path.join(UP, f["path"]))
                except OSError: pass
                audit(c, u["id"], "file.admin_delete", str(fid), {"owner_id": f["owner_id"], "reason": why}); c.commit()
                return self.send(200, {"ok": True})
            if path == "/api/admin/notifications":  # جرس اللوحة: طلبات وروشتات جديدة (قراءة مباشرة، بدون جدول جديد)
                self.need(u, "admin", "staff")
                if method == "GET": return self.send(200, admin_notifications.feed(c, u, (q.get("limit", ["30"])[0]), (q.get("offset", ["0"])[0])))
                if method == "POST":
                    admin_notifications.mark_read(c, u["id"]); c.commit(); return self.send(200, {"ok": True, "unread": 0})
                return False
            if method == "POST" and path == "/api/admin/settings/auto-confirm":
                self.need(u, "admin")
                try: h = int(self.body().get("hours"))
                except (TypeError, ValueError): h = 0
                if not 1 <= h <= 720: raise E(400, "المدة بين 1 و720 ساعة")
                c.execute("INSERT INTO settings VALUES('auto_confirm_hours',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (str(h),)); audit(c, u["id"], "settings.auto_confirm", None, {"hours": h}); c.commit(); return self.send(200, {"hours": h})
            if method == "POST" and path == "/api/admin/settings/stock-fresh":
                self.need(u, "admin")
                try: h = int(self.body().get("hours"))
                except (TypeError, ValueError): h = 0
                if not 1 <= h <= 720: raise E(400, "المدة بين 1 و720 ساعة")
                c.execute("INSERT INTO settings VALUES('stock_fresh_hours',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (str(h),)); audit(c, u["id"], "settings.stock_fresh", None, {"hours": h}); c.commit(); return self.send(200, {"hours": h})
            if method == "GET" and path == "/api/admin/audit":
                self.need(u, "admin"); return self.send(200, [dict(r) for r in c.execute("SELECT a.id,a.action,a.target,a.detail,a.at,u.name actor FROM audit_log a LEFT JOIN users u ON u.id=a.actor_id ORDER BY a.id DESC LIMIT 100")])
            if method == "GET" and path == "/api/admin/reports":
                self.need(u, "admin"); one = lambda sql: c.execute(sql).fetchone()[0]; rows = lambda sql: [dict(r) for r in c.execute(sql)]
                def cart_cancel_reasons():
                    """أسباب إلغاء طلبات السلة من cart_events (الحدث cancelled): why=all_stops_rejected أو by=customer/admin."""
                    lbl = {"all_stops_rejected": "كل المحلات اعتذرت", "customer": "العميل ألغى", "admin": "الإدارة ألغت"}
                    cnt = {}
                    cut = int(time.time()) - 30 * 86400  # نافذة 30 يوم: تقرير الإدارة مايقراش تاريخ الأحداث كله في كل نداء
                    for r_ in c.execute("SELECT detail FROM cart_events WHERE event='cancelled' AND at>=?", (cut,)):
                        try: d_ = json.loads(r_["detail"] or "{}")
                        except (TypeError, ValueError): d_ = {}
                        k_ = lbl.get(d_.get("why") or "") or lbl.get(d_.get("by") or "") or "غير محدد"
                        cnt[k_] = cnt.get(k_, 0) + 1
                    return [{"reason": k_, "n": v_} for k_, v_ in sorted(cnt.items(), key=lambda x_: (-x_[1], x_[0]))]
                def cart_stop_rejections():
                    """اعتذارات المحلات/الصيدليات عن محطة — من cart_events (stop_rejected) مش من cart_stops:
                    إلغاء الطلب بيقفل المحطات الحية في نفس عمود reject_reason، فلو قرينا cart_stops كان الإلغاء هيتحسب اعتذار محل."""
                    tmap = {"shop": "محل", "pharmacy": "صيدلية", "pharmacy_product": "منتج صيدلية"}
                    cnt = {}
                    cut = int(time.time()) - 30 * 86400  # نفس النافذة الزمنية لتقرير الاعتذارات
                    for r_ in c.execute("SELECT detail FROM cart_events WHERE event='stop_rejected' AND at>=?", (cut,)):
                        try: d_ = json.loads(r_["detail"] or "{}")
                        except (TypeError, ValueError): d_ = {}
                        k_ = "%s: %s" % (tmap.get(d_.get("stop_type") or "", "محطة"), (d_.get("reason") or "بدون سبب")[:80])
                        cnt[k_] = cnt.get(k_, 0) + 1
                    return [{"reason": k_, "n": v_} for k_, v_ in sorted(cnt.items(), key=lambda x_: (-x_[1], x_[0]))]
                return self.send(200, {"orders_by_status": rows("SELECT status,COUNT(*) n FROM delivery_orders GROUP BY status"),
                    "completed_fees": one("SELECT COALESCE(SUM(fee),0) FROM delivery_orders WHERE status='completed'"), "commission_collected": one("SELECT COALESCE(-SUM(amount),0) FROM wallet_entries WHERE kind='commission'"),
                    "topups_credited": one("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE kind='topup'"), "adjustments_net": one("SELECT COALESCE(SUM(amount),0) FROM wallet_adjustments"), "pending_topups": one("SELECT COUNT(*) FROM topup_requests WHERE status='pending'"),
                    "listings_by_status": rows("SELECT status,COUNT(*) n FROM listings GROUP BY status"), "users_by_role": rows("SELECT role,COUNT(*) n FROM users GROUP BY role"),
                    "completed_by_region": rows("SELECT r.name_ar region,COUNT(*) n FROM delivery_orders o JOIN regions r ON r.id=o.region_id WHERE o.status='completed' GROUP BY r.id"),
                    "rx_by_route": rows("SELECT CASE WHEN d.prescription_id IS NOT NULL THEN 'direct' WHEN EXISTS(SELECT 1 FROM rx_claims c2 WHERE c2.prescription_id=p.id) THEN 'claim' ELSE 'legacy' END route, COUNT(*) n FROM prescriptions p LEFT JOIN rx_direct d ON d.prescription_id=p.id GROUP BY 1"),
                    "rx_offers_by_state": rows("SELECT state,COUNT(*) n FROM rx_offers GROUP BY state"),
                    "rx_direct_response": rows("SELECT COUNT(*) n, COALESCE(AVG((x.first_at - d.set_at)/60.0),0) avg_minutes FROM rx_direct d JOIN (SELECT prescription_id, MIN(COALESCE(reviewed_at,updated_at)) first_at FROM prescription_responses WHERE review='approved' GROUP BY prescription_id) x ON x.prescription_id=d.prescription_id"),
                    # ---- السلة: أرقام من جداول cart_orders/cart_stops/fare_counters/cart_ratings/cart_events نفسها (لا تقديرات) ----
                    "cart_orders_by_status": rows("SELECT status,COUNT(*) n FROM cart_orders GROUP BY status"),
                    "cart_total": one("SELECT COUNT(*) FROM cart_orders"),
                    "cart_cancelled": one("SELECT COUNT(*) FROM cart_orders WHERE status='cancelled'"),
                    "cart_avg_value": one("SELECT COALESCE(AVG(items_total),0) FROM cart_orders WHERE status!='cancelled'"),
                    "cart_avg_completed_value": one("SELECT COALESCE(AVG(items_total),0) FROM cart_orders WHERE status='completed'"),
                    "cart_fees_collected": one("SELECT COALESCE(SUM(fee),0) FROM cart_orders WHERE status='completed'"),
                    "cart_commission_collected": one("SELECT COALESCE(-SUM(amount),0) FROM wallet_entries WHERE kind='commission' AND ref_type='cart_order'"),
                    "cart_completed_by_region": rows("SELECT r.name_ar region,COUNT(*) n FROM cart_orders o JOIN regions r ON r.id=o.region_id WHERE o.status='completed' GROUP BY r.id"),
                    "cart_cancel_reasons": cart_cancel_reasons(),
                    "cart_stop_rejections": cart_stop_rejections(),
                    "cart_fare_counters": rows("SELECT status,COUNT(*) n FROM fare_counters WHERE kind='cart' GROUP BY status"),
                    "cart_ratings_by_stars": rows("SELECT stars,COUNT(*) n FROM cart_ratings GROUP BY stars"),
                    "cart_low_ratings": one("SELECT COUNT(*) FROM cart_ratings WHERE stars<=2")})
            if method == "GET" and path == "/api/delivery/fee":
                f = region_fee(c, q.get("region_id", [0])[0])
                return self.send(200, {"available": bool(f)})  # السعر لا يظهر للعميل قبل اقتراح المندوب
            def anc(rid):
                out, n = [], rid
                while n and len(out) < 8:
                    out.append(n); r_ = c.execute("SELECT parent_id FROM regions WHERE id=?", (n,)).fetchone(); n = r_["parent_id"] if r_ else None
                return out
            def related(rid):
                # نفس النطاق الواحد: المنطقة + أسلافها حتى المحافظة + فروعها (region_scope.scope)
                return region_scope.scope(c, rid)
            def prov():
                self.need(u); r = c.execute("SELECT * FROM providers WHERE user_id=? AND status='approved'", (u["id"],)).fetchone()
                if not r: raise E(403, "حساب الصيدلية غير معتمد")
                return r
            def respond(table, col, pid_):
                d = self.body(); st = d.get("status"); price = d.get("price")
                if table == "prescription_responses" and rx._setting(c, "rx_claim_mode", 0) == 1:
                    raise E(409, "التوزيع التفصيلي مفعّل؛ استخدم نموذج تسعير الأصناف لتحديد حالة كل صنف وتأكيد التوافر الكامل")
                if st not in ("available", "unavailable", "needs_confirmation"): raise E(400, "حالة غير صالحة")
                if st == "available":
                    try: price = float(price)
                    except (TypeError, ValueError): price = 0
                    if not math.isfinite(price) or price <= 0 or price > 1000000: raise E(400, "أدخل السعر عند تأكيد التوفر")
                else: price = None
                # رد الصيدلية على استفسار (بند ١، 8 ديسمبر 2026): قرار «هل ده تغيير حقيقي؟» لازم يطلع من نفس جملة الكتابة،
                # مش من قراءة سابقة — طلبان متزامنان من نفس الصيدلية كانوا هيقرروا الاتنين إنه جديد ويبعتوا بوش مرتين.
                # شرط DO UPDATE ... WHERE بيرجع rowcount=0 لما الحالة والسعر زي ما هما (أو أول إدراج = 1).
                _t = int(time.time()); _note = str(d.get("note", ""))[:300]
                if table == "inquiry_responses":
                    changed = c.execute("INSERT INTO inquiry_responses(inquiry_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,?,?) "
                                        "ON CONFLICT(inquiry_id,provider_id) DO UPDATE SET status=excluded.status,price=excluded.price,note=excluded.note,updated_at=excluded.updated_at "
                                        "WHERE inquiry_responses.status IS NOT excluded.status OR inquiry_responses.price IS NOT excluded.price",
                                        (pid_, u["id"], st, price, _note, _t)).rowcount > 0
                    if not changed:  # نفس الحالة والسعر: الملاحظة بس تتحدّث (زي سلوك الـUPSERT القديم) وبلا بوش
                        c.execute("UPDATE inquiry_responses SET note=?,updated_at=? WHERE inquiry_id=? AND provider_id=?", (_note, _t, pid_, u["id"]))
                else:
                    changed = False
                    c.execute("INSERT INTO %s(%s,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(%s,provider_id) DO UPDATE SET status=excluded.status,price=excluded.price,note=excluded.note,updated_at=excluded.updated_at" % (table, col, col), (pid_, u["id"], st, price, _note, _t))
                if table == "prescription_responses": rx.auto_approve_response(c, pid_, u["id"], st)  # المرحلة 57: اعتماد تلقائي كمسار /quote (إلا لو الاعتماد اليدوي مفعّل)
                c.commit()
                # البوش best-effort وبعد الـcommit: الرد اتحفظ والإشعار الداخلي (trigger notif.py) اتكتب، فأي فشل في البوش
                # يتسجل في error_log ويكمّل 200 — الصيدلية ما تشوفش 500 وتعيّد الرد. مفيش صف إشعار جديد من هنا.
                if table == "inquiry_responses" and changed:
                    try:
                        cust = c.execute("SELECT customer_id FROM medicine_inquiries WHERE id=?", (pid_,)).fetchone()
                        # رقم الاستفسار بيتمرر عشان البوش يفتح الرد نفسه (11 ديسمبر 2026).
                        if cust: medical_push(cust["customer_id"], inquiry_id=pid_)
                    except Exception as e:
                        try:
                            errorlog.record(c, "server", path="/api/provider/inquiries/respond", endpoint="/api/provider/inquiries/respond", kind="exception", http_status=200,
                                            method="POST", message="inquiry push failed: %s" % str(e)[:200], severity="warning", user_id=u["id"], role=u["role"])
                            c.commit()
                        except Exception: pass
                return self.send(200, {"ok": True})
            def resp_rows(table, col, id_): return [dict(r) for r in c.execute("SELECT x.provider_id,p.name_ar pharmacy,x.status,x.price,x.note,x.updated_at,(SELECT d.order_id FROM medical_delivery_links d JOIN delivery_orders o ON o.id=d.order_id WHERE d.source_type=? AND d.source_id=x.%s AND d.provider_id=x.provider_id AND o.status!='cancelled' ORDER BY d.order_id DESC LIMIT 1) delivery_order_id FROM %s x JOIN providers p ON p.user_id=x.provider_id WHERE x.%s=?%s ORDER BY x.updated_at DESC" % (col, table, col, " AND x.review='approved'" if table == "prescription_responses" else ""), ("inquiry" if table == "inquiry_responses" else "prescription", id_))]
            if method == "POST" and path == "/api/providers/apply":
                self.need(u); d = self.body(); nm = str(d.get("name_ar", "")).strip()
                if len(nm) < 3 or not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (d.get("region_id"),)).fetchone(): raise E(400, "اسم الصيدلية ومنطقة مفعّلة مطلوبان")
                name_en = _en_name(d.get("name_en"))
                address_en = None
                if 'address_en' in d:  # العنوان الإنجليزي اختياري: فاضي = NULL، والحد 200 حرف زي العربي
                    address_en = re.sub(r"\s+", " ", str(d.get('address_en') or "")).strip() or None
                    if address_en and len(address_en) > 200: raise E(400, "العنوان الإنجليزي: 200 حرف كحد أقصى")
                # قرار المالك (7 ديسمبر 2026): صيدلية جديدة بتتسجّل مشاركة في التوزيع من الأول (الاعتماد بيفتح الاستقبال تلقائيًا)
                try: c.execute("INSERT INTO providers(user_id,name_ar,name_en,region_id,address,address_en,created_at,distribution_enabled) VALUES(?,?,?,?,?,?,?,1)", (u["id"], nm, name_en, d["region_id"], str(d.get("address", ""))[:200], address_en, int(time.time())))
                except sqlite3.IntegrityError: raise E(409, "طلبك مقدّم بالفعل")
                c.commit(); return self.send(201, {"status": "pending"})
            if method == "GET" and path == "/api/admin/providers":
                self.need(u, "admin", "staff")
                st = q.get("status", ["pending"])[0]
                sql = "SELECT p.*,u.name,u.phone,COALESCE(NULLIF(rg.name_en,''),rg.name_ar) region_name,COALESCE(NULLIF(par.name_en,''),par.name_ar) parent_region_name FROM providers p JOIN users u ON u.id=p.user_id JOIN regions rg ON rg.id=p.region_id LEFT JOIN regions par ON par.id=rg.parent_id WHERE (?='all' OR p.status=?) ORDER BY p.name_ar"
                return self.send(200, [dict(r) for r in c.execute(sql, (st, st))])
            if path == "/api/admin/rx/routing-settings":
                self.need(u, "admin")
                if method == "GET":
                    settings = {r["key"]: r["value"] for r in c.execute("SELECT key,value FROM settings WHERE key IN ('rx_claim_mode','rx_routing_mode','rx_direct_provider_id','rx_claim_timeout_minutes','rx_total_timeout_minutes','rx_distribution_regions','rx_distribution_mode')")}
                    # تطبيع قيم قديمة/نصية: "auto" = "automatic"، والمعرّف الفاضي أو 0 = null (كان بيوصل للواجهة كنص "")
                    if str(settings.get('rx_routing_mode') or '').strip() == 'auto': settings['rx_routing_mode'] = 'automatic'
                    _dp = str(settings.get('rx_direct_provider_id') or '').strip()
                    settings['rx_direct_provider_id'] = int(_dp) if _dp.isdigit() and int(_dp) > 0 else None
                    regions = [dict(r) for r in c.execute("SELECT id,name_ar,parent_id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY name_ar")]
                    pharmacies = [dict(r) for r in c.execute("SELECT p.user_id id,p.name_ar,p.name_en,p.region_id,p.distribution_enabled,p.is_open,COALESCE(NULLIF(rg.name_en,''),rg.name_ar) region_name,rg.name_ar region_name_ar,rg.name_en region_name_en FROM providers p JOIN regions rg ON rg.id=p.region_id WHERE p.status='approved' ORDER BY p.name_ar")]
                    try: selected_regions = json.loads(settings.get('rx_distribution_regions','[]'))
                    except Exception: selected_regions = []
                    blocked = [dict(r) for r in c.execute("SELECT target region_id,detail,at FROM audit_log WHERE action='rx.distribution_region_blocked' AND at>? ORDER BY at DESC LIMIT 20", (int(time.time()) - 7 * 86400,))]
                    for b in blocked:
                        try: b["region_name"] = (json.loads(b.get("detail") or "{}") or {}).get("region_name")
                        except Exception: b["region_name"] = None
                    return self.send(200, {"settings":settings,"regions":regions,"pharmacies":pharmacies,"distribution_regions":selected_regions,"distribution_provider_ids":[x['id'] for x in pharmacies if x['distribution_enabled']],"blocked_regions":blocked})
                if method == "POST":
                    d = self.body()
                    mode = str(d.get('routing_mode','direct'))
                    if mode not in ('direct','automatic'): raise E(400, 'وضع التوجيه غير صالح')
                    # قرار المالك (7 ديسمبر 2026): الأدمن لازم يقدر يبدّل يدوي/تلقائي في الروشتات من اللوحة.
                    raw_dist = d.get('distribution_mode', None)
                    if raw_dist is None:
                        _dm = c.execute("SELECT value FROM settings WHERE key='rx_distribution_mode'").fetchone()
                        distribution_mode = str((_dm[0] if _dm else '') or 'auto').strip() or 'auto'
                        if distribution_mode not in ('auto', 'manual'): distribution_mode = 'auto'
                    elif str(raw_dist).strip() in ('auto', 'automatic', '1', 'true', 'on'): distribution_mode = 'auto'
                    elif str(raw_dist).strip() in ('manual', '0', 'false', 'off'): distribution_mode = 'manual'
                    else: raise E(400, 'وضع توزيع الروشتات غير صالح')
                    current_claim_mode = str(cfg(c, 'rx_claim_mode', 0))
                    raw_claim_mode = d.get('claim_mode', current_claim_mode)
                    if raw_claim_mode in (True, 1, '1', 'true', 'on'): claim_mode = '1'
                    elif raw_claim_mode in (False, 0, '0', 'false', 'off'): claim_mode = '0'
                    else: raise E(400, 'قيمة تفعيل نظام الحجز غير صالحة')
                    try: direct = int(d.get('direct_provider_id') or 0); claim_timeout = int(d.get('claim_timeout_minutes',10)); total_timeout = int(d.get('total_timeout_minutes',60))
                    except (TypeError,ValueError): raise E(400, 'إحدى قيم التوجيه غير صالحة')
                    if not 1 <= claim_timeout <= 60: raise E(400, 'مهلة الحجز يجب أن تكون من 1 إلى 60 دقيقة')
                    if not 5 <= total_timeout <= 240: raise E(400, 'مدة الانتظار الكلية يجب أن تكون من 5 إلى 240 دقيقة')
                    if mode == 'direct' and not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'",(direct,)).fetchone(): raise E(400,'اختر صيدلية مباشرة معتمدة')
                    regions = d.get('distribution_regions', [])
                    if not isinstance(regions,list) or len(regions)>200: raise E(400,'قائمة المراكز غير صالحة')
                    clean=[]
                    for rid in regions:
                        try: rid=int(rid)
                        except (TypeError,ValueError): raise E(400,'معرّف مركز غير صالح')
                        if not c.execute("SELECT 1 FROM regions WHERE id=? AND level='markaz' AND is_active=1",(rid,)).fetchone(): raise E(400,'كل الاختيارات يجب أن تكون مراكز مفعّلة')
                        if rid not in clean: clean.append(rid)
                    if mode == 'automatic' and not clean: raise E(400,'اختر مركزًا واحدًا على الأقل للتوزيع التلقائي')
                    provider_ids = d.get('distribution_provider_ids', [])
                    if not isinstance(provider_ids,list) or len(provider_ids)>500: raise E(400,'قائمة الصيدليات المشاركة غير صالحة')
                    selected_providers=[]
                    for pid in provider_ids:
                        try: pid=int(pid)
                        except (TypeError,ValueError): raise E(400,'معرّف صيدلية غير صالح')
                        if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'",(pid,)).fetchone(): raise E(400,'الصيدليات المشاركة يجب أن تكون معتمدة')
                        if pid not in selected_providers: selected_providers.append(pid)
                    values={'rx_claim_mode':claim_mode,'rx_routing_mode':mode,'rx_direct_provider_id':str(direct or ''),'rx_claim_timeout_minutes':str(claim_timeout),'rx_total_timeout_minutes':str(total_timeout),'rx_distribution_regions':json.dumps(clean),'rx_distribution_mode':distribution_mode}
                    for k,val in values.items(): c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",(k,val))
                    # قرار المالك (7 ديسمبر 2026): الحفظ بيفتح المحدّد بس — الصيدليات اللي الأدمن مقالش عليها حاجة في الحفظ ده ما بتتلمسش
                    # (القفل بقى من إعدادات الصيدلية نفسها، وهو المسجَّل في audit_log اللي الـbackfill بيعتمد عليه)
                    if selected_providers:
                        c.execute("UPDATE providers SET distribution_enabled=1 WHERE status='approved' AND user_id IN (%s)" % ','.join('?'*len(selected_providers)), tuple(selected_providers))
                    audit(c,u['id'],'settings.rx_routing',None,{'mode':mode,'claim_mode':claim_mode,'direct_provider_id':direct or None,'claim_timeout_minutes':claim_timeout,'total_timeout_minutes':total_timeout,'distribution_regions':clean,'distribution_provider_ids':selected_providers,'distribution_mode':distribution_mode})
                    c.commit(); return self.send(200,{'ok':True,'settings':values})
                raise E(405,'طريقة غير مدعومة')
            m = re.fullmatch(r"/api/admin/providers/(\d+)/settings", path)
            if method == "POST" and m:
                self.need(u, "admin"); pid = int(m[1]); d = self.body()
                old = c.execute('SELECT * FROM providers WHERE user_id=?', (pid,)).fetchone()
                if not old: raise E(404, "الصيدلية غير موجودة")
                rid = d.get('region_id', old['region_id'])
                # صيدلية قديمة مربوطة بصف «قرية/زون» قديم: القيمة المحفوظة نفسها مسموحة (زي تعديل المنطقة) — وإلا أي حفظ
                # (حتى تعديل الاسم أو قلب سويتش) كان بيرجع 400 ويقفل الصيدلية القديمة عن التعديل.
                if rid != old['region_id'] and not c.execute("SELECT 1 FROM regions WHERE id=? AND level IN ('governorate','markaz')", (rid,)).fetchone(): raise E(400, "اختر محافظة أو مركزًا أو منطقة صالحة")  # المرحلة 57: ربط الصيدلية بمحافظة كاملة
                lat, lng = old['lat'], old['lng']
                if 'lat' in d or 'lng' in d: lat, lng = geo_pair(d.get('lat'), d.get('lng'))
                _req_enabled = d.get('distribution_enabled', None)
                enabled = int(bool(old['distribution_enabled'] if _req_enabled is None else _req_enabled))
                # الشرط على الطلب الصريح بس: صيدلية لسه pending بقت بتتولد مشاركة (الافتراضي الجديد)، وده مش «إشراك»
                # يمنع تعديل بياناتها (الاسم الإنجليزي/العنوان/المنطقة) قبل الاعتماد
                if _req_enabled is not None and bool(_req_enabled) and old['status'] != 'approved': raise E(400, "لا يمكن إشراك صيدلية غير معتمدة في التوزيع")
                if 'name_en' in d:  # الإدارة تصحّح الاسم الإنجليزي؛ غياب المفتاح لا يمس القيمة الحالية
                    c.execute('UPDATE providers SET name_en=? WHERE user_id=?', (_en_name(d.get('name_en')), pid))
                if 'address_en' in d:  # العنوان الإنجليزي: فاضي = مسح (NULL)، غياب المفتاح لا يمس القيمة الحالية
                    _ae = re.sub(r"\s+", " ", str(d.get('address_en') or "")).strip() or None
                    if _ae and len(_ae) > 200: raise E(400, "العنوان الإنجليزي: 200 حرف كحد أقصى")
                    c.execute('UPDATE providers SET address_en=? WHERE user_id=?', (_ae, pid))
                c.execute('UPDATE providers SET region_id=?,lat=?,lng=?,distribution_enabled=? WHERE user_id=?', (rid,lat,lng,enabled,pid))
                audit(c,u['id'],'provider.settings',str(pid),{'region_id':rid,'distribution_enabled':enabled,'lat':lat,'lng':lng}); c.commit(); return self.send(200, {'ok':True})
            m = re.fullmatch(r"/api/admin/providers/(\d+)/identity", path)  # صورة الصيدلية (لوجو/غلاف) — نفس عقد هوية المحل في shops.py
            if method == "POST" and m:
                self.need(u, "admin", "staff"); pid = int(m[1]); d = self.body()
                if not c.execute("SELECT 1 FROM providers WHERE user_id=?", (pid,)).fetchone(): raise E(404, "الصيدلية غير موجودة")
                try: res = products.set_pharmacy_identity(c, pid, d)
                except ValueError as ex: raise E(400, str(ex))
                audit(c, u["id"], "provider.identity", str(pid), res); c.commit(); return self.send(200, res)
            m = re.fullmatch(r"/api/admin/providers/(\d+)/review", path)
            if method == "POST" and m:
                self.need(u, "admin"); st = self.body().get("status")
                if st not in ("approved", "suspended", "rejected"): raise E(400, "حالة غير صالحة")
                if not c.execute("UPDATE providers SET status=? WHERE user_id=?", (st, int(m[1]))).rowcount: raise E(404, "غير موجود")
                c.execute("UPDATE users SET role=? WHERE id=? AND role IN('customer','medical_provider')", ("medical_provider" if st == "approved" else "customer", int(m[1])))
                # قرار المالك (7 ديسمبر 2026): الاعتماد بيفتح استقبال الروشتات تلقائيًا — إلا لو الأدمن قافله بنفسه من إعدادات الصيدلية
                if st == "approved" and not _admin_closed_distribution(c, int(m[1])):
                    c.execute("UPDATE providers SET distribution_enabled=1 WHERE user_id=?", (int(m[1]),))
                audit(c, u["id"], "provider." + st, m[1]); c.commit(); return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/files":
                self.need(u)
                if u["role"] not in ("admin", "staff"):  # الأدمن/الستاف بيرفعوا صور الأطباء والمعامل بكميات
                    _kb, _kd = "up|u|%d" % u["id"], "upd|u|%d" % u["id"]
                    # صيدلية/محل بيرفعوا أصنافهم بالجملة — حد أعلى. العميل العادي على الحد الأصلي.
                    _burst, _day = (UPLOAD_BURST_BULK, UPLOAD_DAY_BULK) if bulk_uploader(c, u["id"]) else (UPLOAD_BURST, UPLOAD_DAY)
                    if throttled(c, _kb, _burst, UPLOAD_BURST_WINDOW) or throttled(c, _kd, _day, UPLOAD_DAY_WINDOW):
                        raise E(429, "رفعت صور كتير في وقت قصير، استنى شوية وجرّب تاني")
                    note_fail(c, _kb); note_fail(c, _kd)
                d = self.body(6_000_000)
                try: raw = base64.b64decode(str(d.get("data", "")), validate=True)
                except Exception: raise E(400, "ملف غير صالح")
                mime = "image/jpeg" if raw[:3] == b"\xff\xd8\xff" else "image/png" if raw[:4] == b"\x89PNG" else None
                if not mime: raise E(400, "الصيغة المدعومة: JPG أو PNG")
                if len(raw) > 4_000_000: raise E(413, "الصورة كبيرة (الحد 4 ميجابايت)")
                try: raw = strip_image_metadata(raw)  # EXIF/GPS never reach disk (prescriptions and ID photos often carry the shooting location)
                except ValueError: raise E(400, "الصورة تالفة أو غير مدعومة، جرّب صورة أخرى")
                if u["role"] not in ("admin", "staff"): check_limit(c, "files", u["id"], "وصلت للحد الأقصى من الصور المرفوعة، احذف صورًا غير لازمة")  # the cap guards customers; admins upload one photo per doctor/lab
                os.makedirs(UP, exist_ok=True); name = secrets.token_hex(16); open(os.path.join(UP, name), "wb").write(raw)
                cur = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (u["id"], name, mime, len(raw), int(time.time()))); c.commit(); return self.send(201, {"id": cur.lastrowid})
            m = re.fullmatch(r"/api/files/(\d+)(/delete)?", path)
            if m:
                self.need(u)
                if u["role"] not in ("admin", "staff"):
                    try: rx.refresh_claims(c); c.commit()
                    except Exception: pass
                f = c.execute("SELECT * FROM files WHERE id=?", (int(m[1]),)).fetchone()
                shop_pub = bool(f) and method == "GET" and not m[2] and shops.public_image(c, f["id"])  # م5: صور أصناف المحلات المعتمدة للعرض العام (قراءة فقط)
                pharm_pub = bool(f) and method == "GET" and not m[2] and products.pharmacy_public_image(c, f["id"])  # صورة صيدلية معتمدة: لوجو/غلاف للعرض العام
                # الموظف مبيعديشش غير على ملفات التبويبات المفتوحة له في staffperms (قرار المالك 9 ديسمبر: الصلاحيات هي الحاكم، ومفيش منع إضافي من عندنا)
                staff_ok = bool(f) and u["role"] == "staff" and method == "GET" and not m[2] and staff_file_visible(c, u["id"], f["id"])
                allowed = f and (shop_pub or pharm_pub or f["owner_id"] == u["id"] or u["role"] == "admin" or staff_ok or c.execute("SELECT 1 FROM prescription_access a JOIN prescriptions p ON p.id=a.prescription_id JOIN providers v ON v.user_id=a.provider_id WHERE a.provider_id=? AND v.status='approved' AND (p.file_id=? OR ? IN (SELECT file_id FROM rx_images WHERE prescription_id=p.id))", (u["id"], f["id"], f["id"])).fetchone())
                if not allowed:
                    audit(c, u["id"], "file.read_denied", str(int(m[1])), {"role": u["role"], "method": method}); c.commit()
                    # الموظف: رفض صريح 403 (مش 404 متخفي) من غير أي بيانات عن الملف — رقمه أو نوعه أو مساره.
                    # غير الموظف يفضل 404 زي ما هو عشان ما نكشفش وجود ملف مش بتاعه (قرار المالك 10 ديسمبر 2026).
                    if f and u["role"] == "staff": raise E(403, "ليس لديك صلاحية")
                    raise E(404, "غير موجود")
                if method == "GET" and not m[2]:
                    if f["owner_id"] != u["id"] and not shop_pub and not pharm_pub: rx.mark_seen_by_file(c, u["id"], f["id"]); audit(c, u["id"], "file.read", str(f["id"]), {"role": u["role"]}); c.commit()
                    return self.send(200, None, f["mime"], open(os.path.join(UP, f["path"]), "rb").read())
                if method == "POST" and m[2]:
                    if f["owner_id"] != u["id"]: raise E(404, "غير موجود")
                    if c.execute("SELECT 1 FROM courier_documents WHERE file_id=?", (f["id"],)).fetchone(): raise E(409, "هذه الصورة مستند في طلب انضمام مندوب")
                    if c.execute("SELECT 1 FROM couriers WHERE avatar_file_id=?", (f["id"],)).fetchone(): raise E(409, "هذه صورة البروفايل؛ استبدلها من ملفك")
                    if c.execute("SELECT 1 FROM doctors WHERE photo_file_id=? UNION SELECT 1 FROM labs WHERE photo_file_id=?", (f["id"], f["id"])).fetchone(): raise E(409, "هذه الصورة مستخدمة في بطاقة طبيب أو معمل")
                    if c.execute("SELECT 1 FROM listing_images WHERE file_id=?", (f["id"],)).fetchone(): raise E(409, "هذه الصورة مرتبطة بإعلان؛ عدّل الإعلان لإزالتها")
                    if c.execute("SELECT 1 FROM product_images WHERE file_id=?", (f["id"],)).fetchone(): raise E(409, "هذه الصورة مرتبطة بعرض منتج؛ عدّل العرض لإزالتها")
                    if c.execute("SELECT 1 FROM shop_item_images WHERE file_id=?", (f["id"],)).fetchone(): raise E(409, "هذه الصورة مرتبطة بصنف في محلك؛ عدّل الصنف لإزالتها")
                    if c.execute("SELECT 1 FROM home_campaigns WHERE image_file_id=?", (f["id"],)).fetchone(): raise E(409, "هذه الصورة مستخدمة في إعلان رئيسي؛ عدّل الإعلان أولًا")
                    if c.execute("SELECT 1 FROM shops WHERE logo_file_id=? OR cover_file_id=?", (f["id"], f["id"])).fetchone(): raise E(409, "هذه الصورة لوجو أو غلاف محلك؛ غيّرها من تبويب المحل")
                    if c.execute("SELECT 1 FROM providers WHERE logo_file_id=? OR cover_file_id=?", (f["id"], f["id"])).fetchone(): raise E(409, "هذه الصورة لوجو أو غلاف صيدلية؛ غيّرها من تبويب الصيدليات")
                    if c.execute("SELECT 1 FROM chat_messages WHERE file_id=?", (f["id"],)).fetchone(): raise E(409, "هذه الصورة جزء من محادثة")
                    if not rx.remove_image(c, f["id"]): c.execute("UPDATE prescriptions SET file_id=NULL,status='closed' WHERE file_id=?", (f["id"],))  # الصورة الوحيدة: تُغلق الروشتة كما كان؛ ولو بقيت صور أخرى تبقى الروشتة مفتوحة
                    c.execute("DELETE FROM files WHERE id=?", (f["id"],)); c.commit()
                    try: os.remove(os.path.join(UP, f["path"]))
                    except OSError: pass
                    return self.send(200, {"ok": True})
            if method == "POST" and path == "/api/provider/stock":
                pv = prov(); d = self.body(); nm = str(d.get("medicine_name", "")).strip(); av = int(bool(d.get("available"))); pr = None
                if len(nm) < 2: raise E(400, "اسم الدواء مطلوب")
                if av:
                    try: pr = float(d.get("price"))
                    except (TypeError, ValueError): pr = 0
                    if not math.isfinite(pr) or pr <= 0 or pr > 1000000: raise E(400, "أدخل السعر")
                c.execute("INSERT INTO provider_stock VALUES(?,?,?,?,?,?) ON CONFLICT(provider_id,name_norm) DO UPDATE SET available=excluded.available,price=excluded.price,confirmed_at=excluded.confirmed_at,medicine_name=excluded.medicine_name", (pv["user_id"], nm.lower(), nm, av, pr, int(time.time())))
                c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/medical/search":
                nm = q.get("q", [""])[0].strip().lower()
                if len(nm) < 2: raise E(400, "اكتب اسم الدواء")
                # نطاق البحث من منطقة الطالب (منطقة الحساب للمسجّل، هيدر/كويري للزائر) مش من region_id الحر —
                # قبل كده كان أي حد يبعت region_id=13 أو 1 (صف الدولة) ويشوف أدوية وصيدليات منطقة تانية.
                _rid = region_scope.list_region(c, u, q, self.headers)
                if not _rid: raise E(403, "اختار منطقتك الأول عشان تشوف الأدوية المتاحة", "REGION_REQUIRED")
                hrs = float(({r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}).get("stock_fresh_hours", 24)); a = related(int(_rid)) or [0]
                return self.send(200, [dict(r) for r in c.execute("SELECT s.medicine_name,s.price,s.confirmed_at,p.name_ar pharmacy,p.address FROM provider_stock s JOIN providers p ON p.user_id=s.provider_id WHERE s.name_norm LIKE ? AND s.available=1 AND p.status='approved' AND p.region_id IN (%s) AND s.confirmed_at>? ORDER BY s.confirmed_at DESC,s.medicine_name COLLATE NOCASE" % ",".join("?" * len(a)), ("%" + nm + "%", *a, int(time.time() - hrs * 3600)))])
            if method == "POST" and path == "/api/medical/inquiries":
                self.need(u); expire_inquiries(c); d = self.body(); nm = str(d.get("medicine_name", "")).strip()
                # منطقة الاستعلام = منطقة الحساب (أو هيدر المنطقة المُتحقَّق منه)، مش region_id اللي جاي في الجسم
                _rid = region_scope.usable(c, u["region_id"]) or region_scope.header_region(c, self.headers)
                if not _rid: raise E(403, "اختار منطقتك الأول عشان تعمل استعلام دواء", "REGION_REQUIRED")
                if len(nm) < 2 or not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (_rid,)).fetchone(): raise E(400, "اسم الدواء ومنطقة مفعّلة مطلوبان")
                check_limit(c, "inquiries", u["id"], "لديك استعلامات مفتوحة كثيرة، ألغِ بعضها أو انتظر الردود")
                cur = c.execute("INSERT INTO medicine_inquiries(customer_id,region_id,medicine_name,note,created_at) VALUES(?,?,?,?,?)", (u["id"], _rid, nm[:120], str(d.get("note", ""))[:300], int(time.time()))); c.commit(); notif.inquiry_created(c, cur.lastrowid, related(_rid)); return self.send(201, {"id": cur.lastrowid, "status": "waiting"})
            if method == "GET" and path == "/api/medical/inquiries":
                self.need(u); expire_inquiries(c); out = []
                for r in c.execute("SELECT id,medicine_name,note,status,created_at FROM medicine_inquiries WHERE customer_id=? ORDER BY id DESC", (u["id"],)).fetchall():
                    out.append({**dict(r), "responses": resp_rows("inquiry_responses", "inquiry_id", r["id"])})
                return self.send(200, out)
            m = re.fullmatch(r"/api/medical/inquiries/(\d+)/cancel", path)
            if method == "POST" and m:
                self.need(u); expire_inquiries(c)
                if not c.execute("UPDATE medicine_inquiries SET status='cancelled' WHERE id=? AND customer_id=? AND status='open'", (int(m[1]), u["id"])).rowcount: raise E(409, "لا يمكن إلغاء هذا الاستعلام")
                c.commit(); return self.send(200, {"ok": True})
            if method == "GET" and path == "/api/provider/inquiries":
                pv = prov(); expire_inquiries(c); ids = related(pv["region_id"])  # region filter in SQL, before LIMIT
                rows = c.execute("SELECT i.id,i.medicine_name,i.note,i.region_id,i.created_at,x.status my_status,x.price my_price FROM medicine_inquiries i LEFT JOIN inquiry_responses x ON x.inquiry_id=i.id AND x.provider_id=? WHERE i.status='open' AND i.region_id IN (%s) ORDER BY i.id DESC LIMIT 100" % ",".join("?" * len(ids)), (u["id"], *ids)).fetchall()
                return self.send(200, [dict(r) for r in rows])
            m = re.fullmatch(r"/api/provider/inquiries/(\d+)/respond", path)
            if method == "POST" and m:
                pv = prov(); expire_inquiries(c); i = c.execute("SELECT region_id FROM medicine_inquiries WHERE id=? AND status='open'", (int(m[1]),)).fetchone()
                if not i or pv["region_id"] not in related(i["region_id"]): raise E(404, "غير موجود")
                return respond("inquiry_responses", "inquiry_id", int(m[1]))
            if method == "POST" and path == "/api/medical/prescriptions":
                self.need(u); d = self.body()
                _ik, _src = idempotency.key_of(self, d)  # مفتاح اختياري: نفس المفتاح = نفس الرد بلا روشتة جديدة
                if _ik and len(_ik) < idempotency.MIN_KEY: raise E(400, "Idempotency-Key لازم 8 حروف على الأقل")
                _k, _saved = idempotency.begin(c, u, "/api/medical/prescriptions", _ik, idempotency.body_hash(d))
                if _k == "replay": return self.send(_saved[0], _saved[1])
                if _k == "busy": raise E(409, "الروشتة دي بتتسجل، استنى لحظة")
                if _k == "mismatch": raise E(422, "نفس المفتاح اتستخدم قبل كده ببيانات مختلفة")
                try:  # أي رفض بعد begin يحرر الحجز فورًا
                    raw_ids = d.get("file_ids") if d.get("file_ids") is not None else [d.get("file_id")]  # file_id القديم ما زال مقبولًا
                    if not isinstance(raw_ids, list) or not raw_ids: raise E(400, "ارفع صورة الروشتة أولًا")
                    if len(raw_ids) > rx.MAX_IMAGES: raise E(400, "الحد الأقصى %d صور للروشتة" % rx.MAX_IMAGES)
                    fids = []
                    for x in raw_ids:
                        try: x = int(x) if not isinstance(x, bool) else None
                        except (TypeError, ValueError): x = None
                        if x is None or x in fids: raise E(400, "صور الروشتة غير صالحة")
                        fids.append(x)
                    for x in fids:
                        if not c.execute("SELECT 1 FROM files WHERE id=? AND owner_id=?", (x, u["id"])).fetchone(): raise E(400, "ارفع صورة الروشتة أولًا")
                        if c.execute("SELECT 1 FROM courier_documents WHERE file_id=?", (x,)).fetchone(): raise E(400, "هذه الصورة ليست روشتة")
                        if c.execute("SELECT 1 FROM prescriptions WHERE file_id=? UNION SELECT 1 FROM rx_images WHERE file_id=?", (x, x)).fetchone(): raise E(409, "هذه الصورة مستخدمة في روشتة أخرى")
                    # المنطقة الحاكمة = اللي التطبيق بيبعتها مع الطلب (منطقة العميل الحالية)؛ ولو مش مبعوتة (ويب) نرجع لمنطقة الحساب.
                    _rid = d.get("region_id") if d.get("region_id") not in (None, "") else u["region_id"]
                    if not c.execute("SELECT 1 FROM regions WHERE id=? AND is_active=1", (_rid,)).fetchone(): raise E(400, "المنطقة غير مفعّلة")
                    check_limit(c, "prescriptions", u["id"], "لديك روشتات مفتوحة كثيرة، احذف صورة روشتة منتهية أولًا")
                    kind = str(d.get("kind", "rx"));
                    if kind not in ("rx", "item"): raise E(400, "نوع الطلب غير صالح")
                    cur = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,created_at,kind) VALUES(?,?,?,?,?,?)", (u["id"], _rid, fids[0], str(d.get("note", ""))[:300], int(time.time()), kind)); rx.set_images(c, cur.lastrowid, fids); c.commit(); rx.auto_forward(c, cur.lastrowid); notif.prescription_pending(c, cur.lastrowid, always=True); fcm.notify_admins(c, "admin_rx", oid=cur.lastrowid, oid_kind="prescription")
                    _body = {"id": cur.lastrowid, "status": "pending"}
                    idempotency.finish(c, u, "/api/medical/prescriptions", _ik, 201, _body)
                    return self.send(201, _body)
                except Exception:
                    idempotency.release(c, u, "/api/medical/prescriptions", _ik)
                    raise
            if method == "GET" and path == "/api/medical/prescriptions":
                self.need(u); out=[]
                _rows = c.execute("SELECT id,file_id,note,status,created_at,kind FROM prescriptions WHERE customer_id=? AND archived_at IS NULL ORDER BY id DESC", (u["id"],)).fetchall()
                _pins = rx.pins_map(c, [r["id"] for r in _rows])  # م89: استعلام واحد لكل الروشتات — ممنوع استعلام pin لكل صف
                for r in _rows:
                    hid=rx.hidden_provider_ids(c, r["id"]); d={**dict(r), "responses": [x for x in resp_rows("prescription_responses", "prescription_id", r["id"]) if int(x["provider_id"]) not in hid], "stage": rx.customer_stage(c, r["id"], r["status"], pins=_pins), "images": rx.images_of(c, r["id"])}; d["research_left"]=rx.research_left(c, r["id"]) if d["stage"]=="search_ended" else 0
                    d["aggregate_status"]=rx.customer_aggregate(c,r["id"],pins=_pins); d["routing_state"]=rx.routing_state(c,r["id"],pins=_pins); d["routing"]=rx.rx_route(c, r["id"], _pins); out.append(d)
                return self.send(200, out)
            if method == "GET" and path == "/api/admin/prescriptions":
                self.need(u, "admin", "staff"); return self.send(200, [{**dict(r), "images": rx.images_of(c, r["id"])} for r in c.execute("SELECT p.id,p.file_id,p.note,p.status,p.region_id,p.created_at,u.name customer FROM prescriptions p JOIN users u ON u.id=p.customer_id WHERE p.status=? AND p.archived_at IS NULL ORDER BY p.id", (q.get("status", ["pending"])[0],))])
            m = re.fullmatch(r"/api/admin/prescriptions/(\d+)/archive", path)
            if method == "POST" and m:
                # أرشفة حقيقية: الصفوف والصور بتفضل مكانها، والروشتة بتخرج من قوايم العرض (أدمن/صيدلية/عميل/عدّاد needs).
                self.need(u, "admin", "staff"); rid = int(m[1]); reason = str((self.body() or {}).get("reason", "")).strip()
                if len(reason) < 3: raise E(400, "سبب الأرشفة مطلوب (3 حروف على الأقل)")
                row = c.execute("SELECT archived_at FROM prescriptions WHERE id=?", (rid,)).fetchone()
                if not row: raise E(404, "روشتة غير موجودة")
                if row["archived_at"]: raise E(409, "الروشتة مؤرشفة بالفعل")
                now_ = int(time.time())
                # قرار المالك 7 ديسمبر 2026: «اقفلها لو في توزيع، لو مفيش خلاص» — الأرشفة بتقفل الروشتة
                # اللي لسه شغالة (status='closed' + فك الحجز النشط)، والمقفولة أصلًا بتتأرشف بس.
                closed = rx.close_for_archive(c, rid, now_)
                c.execute("UPDATE prescriptions SET archived_at=?,archived_by=? WHERE id=?", (now_, u["id"], rid))
                audit(c, u["id"], "prescription.archive", str(rid), dict({"reason": reason}, **({"closed": closed} if closed else {}))); c.commit()
                return self.send(200, dict({"ok": True, "id": rid, "archived_at": now_, "closed": bool(closed)}, **(closed or {})))
            m = re.fullmatch(r"/api/admin/prescriptions/(\d+)/unarchive", path)
            if method == "POST" and m:
                self.need(u, "admin", "staff"); rid = int(m[1])
                row = c.execute("SELECT archived_at FROM prescriptions WHERE id=?", (rid,)).fetchone()
                if not row: raise E(404, "روشتة غير موجودة")
                if not row["archived_at"]: raise E(409, "الروشتة مش مؤرشفة")
                c.execute("UPDATE prescriptions SET archived_at=NULL,archived_by=NULL WHERE id=?", (rid,))
                audit(c, u["id"], "prescription.unarchive", str(rid), {}); c.commit()
                return self.send(200, {"ok": True, "id": rid})
            m = re.fullmatch(r"/api/admin/prescriptions/(\d+)/forward", path)
            if method == "POST" and m:
                self.need(u, "admin", "staff"); pid_ = self.body().get("provider_id"); pid = int(m[1])
                if not c.execute("SELECT 1 FROM providers WHERE user_id=? AND status='approved'", (pid_,)).fetchone() or not c.execute("SELECT 1 FROM prescriptions WHERE id=? AND file_id IS NOT NULL AND status!='closed'", (pid,)).fetchone(): raise E(400, "صيدلية معتمدة وروشتة متاحة مطلوبتان")
                # قرار المالك (7 ديسمبر 2026): التحويل = نقل، مش إضافة — ومفيش تحويل بعد ما صيدلية تستلم أو ترد.
                why = rx.transfer_block_reason(c, pid)
                if why: raise E(409, why)
                res = rx.admin_transfer(c, pid, [int(pid_)], actor_id=u["id"])
                c.commit(); return self.send(200, res)
            if method == "GET" and path == "/api/provider/prescriptions":
                prov(); out=[]
                try: rx.refresh_claims(c); c.commit()
                except Exception: pass
                for r in c.execute("SELECT p.id,p.file_id,p.note,p.created_at,x.status my_status,x.price my_price,x.review my_review,x.review_reason my_review_reason FROM prescription_access a JOIN prescriptions p ON p.id=a.prescription_id AND p.status!='closed' AND p.archived_at IS NULL AND (p.file_id IS NOT NULL OR (p.kind='item' AND EXISTS (SELECT 1 FROM rx_prescription_items ri WHERE ri.prescription_id=p.id))) LEFT JOIN prescription_responses x ON x.prescription_id=p.id AND x.provider_id=a.provider_id WHERE a.provider_id=? AND NOT EXISTS (SELECT 1 FROM rx_hidden h WHERE h.prescription_id=p.id AND h.provider_id=a.provider_id) ORDER BY p.id DESC", (u["id"],)):
                    d=dict(r); d["images"]=rx.images_of(c,r["id"]); d["requested_items"]=rx.requested_items(c,r["id"],u["id"])
                    o=c.execute("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?",(r["id"],u["id"])).fetchone(); d["offer_state"]=o[0] if o else None  # open = معروض على كل صيدليات المنطقة ولم تقبله هذه الصيدلية بعد
                    cl=c.execute("SELECT expires_at FROM rx_claims WHERE prescription_id=? AND provider_id=? AND status='active' AND expires_at>?",(r["id"],u["id"],int(time.time()))).fetchone(); d["claim_expires_at"]=cl[0] if cl else None
                    out.append(d)
                return self.send(200, out)
            m = re.fullmatch(r"/api/provider/prescriptions/(\d+)/(hide|unhide)", path)
            if method == "POST" and m:
                # إخفاء عند الصيدلية دي بس — مش أرشفة: الأدمن والعميل ما بيتأثروش، والصفوف بتفضل مكانها.
                prov(); rid = int(m[1])
                if not c.execute("SELECT 1 FROM prescription_access WHERE prescription_id=? AND provider_id=?", (rid, u["id"])).fetchone(): raise E(404, "غير موجود")
                if m[2] == "hide":
                    c.execute("INSERT OR IGNORE INTO rx_hidden(provider_id,prescription_id,created_at) VALUES(?,?,?)", (u["id"], rid, int(time.time())))
                else:
                    c.execute("DELETE FROM rx_hidden WHERE provider_id=? AND prescription_id=?", (u["id"], rid))
                c.commit(); return self.send(200, {"ok": True, "id": rid, "hidden": m[2] == "hide"})
            m = re.fullmatch(r"/api/provider/prescriptions/(\d+)/respond", path)
            if method == "POST" and m:
                prov()
                _pin = rx.rx_pin(c, int(m[1]))
                if _pin is not None and int(_pin) != int(u["id"]) and c.execute("SELECT 1 FROM prescription_access WHERE prescription_id=? AND provider_id=?", (int(m[1]), u["id"])).fetchone():
                    raise E(403, "الروشتة موجهة لصيدلية تانية — مش مسموح لك ترد عليها")
                # م89: الروشتة المثبتة بتوجيه مباشر مالهاش حجز، فشرط الحجز في الوضع التلقائي ما يسريش عليها
                if _pin is None and int(({r["key"]:r["value"] for r in c.execute("SELECT key,value FROM settings")}).get("rx_claim_mode", "0")) == 1:
                    rx.refresh_claims(c); c.commit()
                    if not c.execute("SELECT 1 FROM rx_claims WHERE prescription_id=? AND provider_id=? AND status='active' AND expires_at>?", (int(m[1]), u["id"], int(time.time()))).fetchone(): raise E(404, "انتهت مهلة الحجز أو لم يعد الطلب مخصصًا لصيدليتك")
                if not c.execute("SELECT 1 FROM prescription_access a JOIN prescriptions p ON p.id=a.prescription_id WHERE a.prescription_id=? AND a.provider_id=? AND p.status!='closed'", (int(m[1]), u["id"])).fetchone(): raise E(404, "غير موجود")
                return respond("prescription_responses", "prescription_id", int(m[1]))
            if method == "POST" and path == "/api/medical/delivery":
                self.need(u); d = self.body(); st = d.get("source_type")
                SRC = {"inquiry": ("medicine_inquiries", "inquiry_responses", "inquiry_id", "open", "M"), "prescription": ("prescriptions", "prescription_responses", "prescription_id", None, "R")}
                if st not in SRC: raise E(400, "نوع الطلب غير صالح")
                sid, pid_ = toint(d.get("source_id")), toint(d.get("provider_id")); dr = str(d.get("dropoff_text", "")).strip()
                if len(dr) < 3: raise E(400, "عنوان التسليم مطلوب")
                dla, dln = geo_pair(d.get("dropoff_lat"), d.get("dropoff_lng"))
                tbl, rtbl, col, need_status, tag = SRC[st]
                c.commit(); c.execute("BEGIN IMMEDIATE")
                src = c.execute("SELECT status FROM %s WHERE id=? AND customer_id=?" % tbl, (sid, u["id"])).fetchone()
                if not src: raise E(404, "غير موجود")
                if src["status"] in ("cancelled", "expired") or (st == "prescription" and src["status"] == "closed"): raise E(409, "هذا الطلب لم يعد مفتوحًا")
                if need_status and src["status"] not in (need_status, "closed"): raise E(409, "هذا الطلب لم يعد مفتوحًا")  # السلوك المسجل في test_phase9_medical_delivery: الاستفسار «مغلق» = العميل اختار صيدلية؛ يجوز إعادة طلب التوصيل من نفس الصيدلية بعد إلغاء الطلب الأول، والسؤال يفضل مغلقًا ولا يتوزع من جديد
                pv = c.execute("SELECT name_ar,address,region_id FROM providers WHERE user_id=? AND status='approved'", (pid_,)).fetchone()
                if not pv: raise E(409, "الصيدلية غير متاحة حاليًا")
                rr = c.execute("SELECT status,updated_at%s FROM %s WHERE %s=? AND provider_id=?" % (",review" if st == "prescription" else "", rtbl, col), (sid, pid_)).fetchone()
                if st == "prescription" and not rr:  # قراره 15:44: رد الصيدلية ممكن يكون جاي على بحث نواقص فرعي — نحوّل على id الفرع عشان اللينك وشارة «تم طلب التوصيل» يبقوا على الرد الصح (المفتاح rx_partial_delivery)
                    ch = rx.child_reply_source(c, sid, pid_)
                    if ch:
                        sid = ch
                        src = c.execute("SELECT status FROM prescriptions WHERE id=? AND customer_id=?", (sid, u["id"])).fetchone()
                        if not src or src["status"] in ("closed", "cancelled"): raise E(409, "هذا الطلب لم يعد مفتوحًا")
                        rr = c.execute("SELECT status,updated_at,review FROM prescription_responses WHERE prescription_id=? AND provider_id=?", (sid, pid_)).fetchone()
                if not rr or (st == "prescription" and rr["review"] != "approved"): raise E(404, "لا يوجد رد من هذه الصيدلية")  # الرد غير المعتمد من الإدارة لا وجود له عند العميل
                if st == "prescription":  # phase-58: التوصيل اختياري لأي رد ظاهر للعميل (كامل / جزئي / رد على الأصناف الناقصة)
                    vq = next((x for x in rx.customer_quotes(c, sid) if int(x["provider_id"]) == int(pid_)), None)
                    if not vq or not (vq["complete"] or vq["partial"]): raise E(409, "هذا الرد غير متاح لطلب التوصيل حاليًا")
                elif rr["status"] != "available": raise E(409, "الصيدلية لم تؤكد توفر الدواء")
                hrs = float(({r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}).get("stock_fresh_hours", 24))
                if rr["updated_at"] <= time.time() - hrs * 3600: raise E(409, "رد الصيدلية قديم، اطلب تأكيدًا جديدًا")
                if st == "prescription" and not c.execute("SELECT 1 FROM prescription_access WHERE prescription_id=? AND provider_id=?", (sid, pid_)).fetchone():
                    # phase-58: اكتمال البحث (phase-55) بيسحب الصلاحية من باقي الصيدليات؛ ولأن التوصيل اختياري لأي رد ظاهر، اختيار العميل لصيدلية ردّها ظاهر يرجّع لها الصلاحية (عشان تشوف الروشتة وتجهّز الطلب)
                    if not rx.is_completed(c, sid) and not rx.partial_delivery_ok(c, sid, pid_): raise E(409, "الصيدلية لم تعد مخوّلة بهذه الروشتة")  # سحب إداري/يدوي للصلاحية يفضل مانع؛ قراره 15:44: استثناء الجزئي المقبول/أفضل عرض جزئي بعد نهاية البحث (المفتاح rx_partial_delivery)
                    c.execute("INSERT OR IGNORE INTO prescription_access(prescription_id,provider_id) VALUES(?,?)", (sid, pid_))
                if c.execute("SELECT 1 FROM medical_delivery_links l JOIN delivery_orders o ON o.id=l.order_id WHERE l.source_type=? AND l.source_id=? AND l.provider_id=? AND o.status!='cancelled'", (st, sid, pid_)).fetchone(): raise E(409, "يوجد طلب توصيل لهذا الرد بالفعل")
                if st == "prescription" and rx.reply_in_live_cart(c, sid, pid_): raise E(409, "هذا الرد ضمن طلب سلة جارٍ بالفعل — أكمل طلب السلة أو ألغِه بدل طلب توصيل منفصل")  # حارس فلوس (قرار المدير 3:57): دايمًا شغال، خامل من غير جداول سلة؛ ممنوع مندوبين لنفس الرد
                # قرار 6:02: بلا شرط أجرة منطقة وبلا أجرة افتراضية — المندوب يقترح والعميل يوافق
                check_limit(c, "orders", u["id"], "لديك طلبات توصيل مفتوحة كثيرة، أكمل أو ألغِ بعضها أولًا")
                vt = str(d.get("vehicle_type") or "motorcycle").strip()
                if not active_vehicle_type(c, vt): raise E(400, "نوع المركبة غير صالح أو غير مفعّل")
                now = int(time.time()); cm = {r["key"]: r["value"] for r in c.execute("SELECT * FROM settings")}; comm = commission_for(c, 0, cm.get("commission_type", "fixed"), float(cm.get("commission_value", 0)))  # بلا أجرة افتراضية: الثابتة تُحتسب من الآن والنسبية عند اقتراح الأجرة
                # the courier sees only a reference code: never the medicine name or the prescription
                code = "%06d" % secrets.randbelow(10 ** 6)  # كان ناقصًا: بدون رمز لا يستطيع المندوب إنهاء التسليم بالرمز ولا يراه العميل
                # TODO(مراجعة كريم، مسجّلة بلا تنفيذ الآن): التوصيل الجزئي يُرسل كطلب استلام عام — لا الكورير ولا العميل يرى أي الأصناف داخلة في الطلب؛ يحتاج قائمة الأصناف المؤكدة في تفاصيل الطلب وإشعار الكورير.
                cur = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,details,fee,commission,created_at,updated_at,search_started_at,delivery_code,dropoff_lat,dropoff_lng,fare_status,vehicle_type) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,'none',?)", (u["id"], pv["region_id"], products.pickup_label(pv["name_ar"], pv["address"]), dr[:300], "طلب من صيدلية — المرجع %s%d" % (tag, sid), 0, round(comm, 2), now, now, now, code, dla, dln, vt))
                c.execute("INSERT INTO medical_delivery_links VALUES(?,?,?,?,?)", (cur.lastrowid, st, sid, pid_, now))
                if st == "prescription":  # إضافة: إشعار الصيدلية أن العميل طلب توصيل من ردّها (على نمط cart.stop_new) + أثر في السجل
                    try:
                        c.execute("INSERT INTO notifications(user_id,kind,title,body,link,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?,?,?)",
                                  (pid_, "delivery.rx_order", "طلب توصيل جديد من عميل", "طلب رقم %d — روشتة #%d" % (cur.lastrowid, sid), "provider", "delivery_order", cur.lastrowid, now))
                    except sqlite3.Error as e: print("provider notify failed:", e, file=sys.stderr)
                    audit(c, u["id"], "order.rx_delivery", str(cur.lastrowid), {"source_type": st, "source_id": sid, "provider_id": pid_})
                if st == "inquiry": c.execute("UPDATE medicine_inquiries SET status='closed' WHERE id=? AND status='open'", (sid,))  # قرار الـ user: اختيار العميل صيدلية يقفل السؤال لباقي الصيدليات؛ لا يمس إنشاء طلب التوصيل نفسه
                c.execute("UPDATE delivery_orders SET comm_type=?,comm_value=? WHERE id=?", (cm.get("commission_type", "fixed"), float(cm.get("commission_value", 0)), cur.lastrowid))
                ev(cur.lastrowid, None, "searching"); c.commit(); push_new_order(cur.lastrowid)
                if st == "prescription": _user_event_push(pid_, "order_update", "/pharmacy.html", oid=cur.lastrowid, oid_kind="delivery")  # بند 2/5: نوع يعرفه التطبيق + رقم الطلب ونوعه، فيفتح شاشة تتبع الطلب مش شاشة فاضية  # إضافة: إيقاظ أجهزة الصيدلية بلا بيانات، نفس أسلوب مسار السلة
                return self.send(201, {"id": cur.lastrowid, "status": "searching", "reference": "%s%d" % (tag, sid)})
            if method == "GET" and path == "/api/provider/deliveries":
                prov(); rows = [dict(r) for r in c.execute("SELECT o.id order_id,l.source_type,l.source_id,o.status,cu.name courier_name,i.medicine_name FROM medical_delivery_links l JOIN delivery_orders o ON o.id=l.order_id LEFT JOIN users cu ON cu.id=o.courier_id LEFT JOIN medicine_inquiries i ON l.source_type='inquiry' AND i.id=l.source_id WHERE l.provider_id=? ORDER BY l.order_id DESC LIMIT 50", (u["id"],))]
                for r in rows:  # إضافة: الصيدلية تشوف روشتتها والأصناف اللي عرضتها (حقول زائدة فقط؛ لا يمس عرض المندوب)
                    if r.get("source_type") == "prescription":
                        its = [dict(x) for x in c.execute("SELECT name,qty,unit_price,available FROM rx_quote_items WHERE prescription_id=? AND provider_id=? ORDER BY line_no", (r["source_id"], u["id"]))]
                        r["prescription_ref"] = "روشتة #%d" % r["source_id"]
                        r["items"] = [{"name": x["name"], "qty": x["qty"], "price": x["unit_price"]} for x in its if x["available"]]
                        r["items_total"] = round(sum((x["unit_price"] or 0) * x["qty"] for x in its if x["available"]), 2)
                return self.send(200, rows)
            if method == "POST" and path == "/api/app/error":  # أخطاء التطبيق: بلا تسجيل دخول، بحد حجم وحد معدل لكل IP
                d = self.body()
                _rip = self.real_ip() or self.lip()
                if throttled(c, "apperr|" + str(_rip), 30, 3600): raise E(429, "محاولات كثيرة، حاول لاحقًا")
                _code = str(d.get("code") or "").strip()[:60] or None
                _ent = catalog_entry(_code) if _code else None
                if _code and not _ent: raise E(400, "كود غير معروف")
                _msg = str(d.get("message") or "")[:500]
                if not _msg.strip():
                    if not _ent: raise E(400, "الرسالة مطلوبة")
                    _msg = _ent[1]  # الكود وحده يكفي: الرسالة العربية من الكتالوج (التجميع بالكود مش بالنص)
                _eid = errorlog.record(c, "app", path=d.get("screen"), kind=d.get("kind"), message=_msg, stack=d.get("stack"),
                                       app_version=d.get("app_version"), region_id=d.get("region_id"), user_id=(u["id"] if u else None),
                                       code=_code, http_status=(_ent[0] or None) if _ent else None, method=d.get("method"), endpoint=d.get("endpoint"),
                                       role=(u["role"] if u else None), severity=(_ent[2] if _ent else "error"), request_id=d.get("request_id"))
                c.commit(); return self.send(201, {"ok": True, "id": _eid})
            if method == "GET" and path == "/api/admin/en-missing":  # «ناقص إنجليزي»: قراءة فقط، أدمن فقط
                self.need(u, "admin")
                import enmissing
                return self.send(200, enmissing.listing(c, typ=q.get("type", [None])[0], status=q.get("status", ["missing"])[0], q=q.get("q", [None])[0],
                                                        limit=q.get("limit", [50])[0], offset=q.get("offset", [0])[0]))
            if method == "GET" and path == "/api/admin/en-missing/export":  # تصدير CSV (UTF-8 + BOM) بنفس فلاتر الصفحة — أدمن فقط
                self.need(u, "admin")
                import enmissing
                data = enmissing.to_csv(enmissing._collect(c, typ=q.get("type", [None])[0], status=q.get("status", ["missing"])[0], q=q.get("q", [None])[0]))
                return self.send(200, None, ctype="text/csv", raw=data, extra={"Content-Disposition": 'attachment; filename="en-missing-%s.csv"' % time.strftime("%Y-%m-%d"), "Cache-Control": "no-store"})
            if method == "POST" and path == "/api/admin/en-missing/import":  # استيراد نفس ملف الـCSV: أعمدة بالاسم، وتطبيق على الخانة المطلوبة فقط — أدمن فقط
                self.need(u, "admin")
                import enmissing
                try: _n = int(self.headers.get("Content-Length") or 0)
                except ValueError: raise E(400, "بيانات غير صالحة")
                if _n > 4_000_000: raise E(413, "الملف كبير (الحد 2 ميجابايت)")
                d = self.body(4_000_000)  # {csv: "..."} نصًا أو {data: base64}
                raw = d.get("csv")
                if raw is None and d.get("data"):
                    try: raw = base64.b64decode(str(d["data"]), validate=True)
                    except Exception: raise E(400, "ملف غير صالح")
                if not raw: raise E(400, "مفيش ملف في الطلب")
                try: rows = enmissing.parse_csv(raw)
                except ValueError as exc: raise E(400, str(exc))
                res = enmissing.apply(c, rows)
                for _a in res["applied"]: audit(c, u["id"], "enmissing.import", "%s:%s" % (_a["type"], _a["ref"]), {"field": _a["field"], "en": _a["en"]})
                audit(c, u["id"], "enmissing.import_summary", None, {"rows": len(rows), "updated": res["updated"], "skipped": res["skipped"]})
                c.commit()
                return self.send(200, {"updated": res["updated"], "skipped": res["skipped"], "errors": res["errors"][:200]})
            if method == "GET" and path == "/api/admin/errors/export":  # تصدير CSV بنفس فلاتر الشاشة (صلاحية errlog تحكم الوصول)
                self.need(u, "admin", "staff")
                rows, _t = errorlog.listing(c, source=(q.get("source", [None])[0]), status=(q.get("status", [None])[0]), q=(q.get("q", [None])[0]),
                                            since=(q.get("since", [None])[0]), until=(q.get("until", [None])[0]), limit=200, offset=0,
                                            code=(q.get("code", [None])[0]), region_id=(q.get("region_id", [None])[0]))
                return self.send(200, None, ctype="text/csv", raw=errorlog.to_csv(rows),
                                 extra={"Content-Disposition": 'attachment; filename="error-log-%s.csv"' % time.strftime("%Y-%m-%d"), "Cache-Control": "no-store"})
            if method == "POST" and path == "/api/admin/errors/purge":  # تفضية يدوية بتأكيد العدد — أدمن فقط، ومفيش مسح تلقائي
                self.need(u, "admin")
                d = self.body()
                if d.get("confirm_count") is None: raise E(400, "لازم تأكيد عدد الصفوف اللي هتتفضّى")
                _del, _now = errorlog.purge(c, d.get("confirm_count"), status=(d.get("status") or None), source=(d.get("source") or None),
                                            q=(d.get("q") or None), since=(d.get("since") or None), until=(d.get("until") or None),
                                            code=(d.get("code") or None), region_id=(d.get("region_id") or None))
                if _del is None: raise E(409, "العدد اتغير — السجل فيه %d صف دلوقتي، راجع العدد وجرّب تاني" % _now)
                audit(c, u["id"], "errorlog.purge", None, {"deleted": _del, "status": d.get("status"), "source": d.get("source")}); c.commit()
                return self.send(200, {"deleted": _del, "counts": errorlog.counts(c)})
            if method == "GET" and path == "/api/admin/errors":  # قراءة فقط للأدمن/الستاف
                self.need(u, "admin", "staff")
                rows, total = errorlog.listing(c, source=(q.get("source", [None])[0]), status=(q.get("status", [None])[0]), q=(q.get("q", [None])[0]),
                                               since=(q.get("since", [None])[0]), until=(q.get("until", [None])[0]), limit=(q.get("limit", [50])[0]), offset=(q.get("offset", [0])[0]),
                                               code=(q.get("code", [None])[0]), region_id=(q.get("region_id", [None])[0]))
                return self.send(200, {"items": rows, "total": total, "counts": errorlog.counts(c), "codes": sorted(error_catalog().values(), key=lambda x: (x["severity"] != "critical", x["code"]))})
            if method == "GET" and path == "/api/admin/errors/codes":  # كتالوج الأكواد نفسه (مصدر واحد للوحة واللوج)
                self.need(u, "admin", "staff")
                return self.send(200, {"codes": sorted(error_catalog().values(), key=lambda x: x["code"]), "status_codes": dict(ERR_CODES)})
            m = re.fullmatch(r"/api/admin/errors/(\d+)/status", path)
            if method == "POST" and m:  # زر «تم/اتصلّح» في تبويب سجل الأخطاء: أدمن/ستاف، مع audit
                self.need(u, "admin", "staff")
                d = self.body(); _st = str(d.get("status") or "").strip()
                if _st not in ("new", "seen", "fixed"): raise E(400, "حالة غير صالحة")
                if not c.execute("UPDATE error_log SET status=? WHERE id=?", (_st, int(m[1]))).rowcount: raise E(404, "غير موجود")
                audit(c, u["id"], "error_log.status", m[1], {"status": _st}); c.commit()
                return self.send(200, {"ok": True, "id": int(m[1]), "status": _st})
            raise E(404, "غير موجود")
        except E as e: self.send(e.code, {"error": e.msg, "code": e.err_code})
        except Exception as e:
            print("ERR", e, file=sys.stderr)
            try:  # سجل الأخطاء: كل عطل غير متوقع يتجمّع ببصمة واحدة (best effort، لا يكسر الرد)
                import traceback as _tb
                _uid = None
                try: _uid = (u["id"] if u else None)
                except Exception: _uid = None
                # مؤجّل لآخر الطلب: الاتصال ده غالبًا ماسك قفل كتابة بعد فشل جزئي، والكتابة عليه من اتصال تاني بتستنى 10 ثواني
                _errlog_defer(self, dict(path=getattr(self, "path", None) or "", kind=type(e).__name__, message=str(e), stack=_tb.format_exc(),
                                         user_id=_uid, region_id=(u["region_id"] if u else None), method=getattr(self, "command", None),
                                         role=getattr(self, "_role", None)))
            except Exception: pass
            self.send(500, {"error": "حدث خطأ غير متوقع"})
        finally:
            c.close()
            _errlog_flush(self)
    def do_GET(self): self.route("GET")
    def do_POST(self): self.route("POST")
    def do_DELETE(self): self.route("DELETE")  # «الدايرة»: حذف صور البطاقات (المالك) وحذف عضو فريق
    def log_message(self, fmt=None, *args):
        """سطر لوج واحد لكل طلب: المسار بدون query string، كود الحالة، والمدة بالمللي ثانية، ومعرّف الحساب لو مسجّل دخول.
        بيتنده من send() بعد كتابة الرد؛ وBaseHTTPRequestHandler بينده كمان في حالات الخطأ بتاعته (طلب مشوّه/مهلة)."""
        try:
            if getattr(self, "_logged", False): return
            self._logged = True
            if not REQUEST_LOG: return
            path = (getattr(self, "path", "") or "").split("?", 1)[0][:300] or "-"
            code = getattr(self, "_status", None)
            t0 = getattr(self, "_t0", None)
            ms = int((time.monotonic() - t0) * 1000) if t0 else -1
            uid = getattr(self, "_uid", None) or getattr(self, "_log_uid", None) or "-"
            print("%s REQ %s %s %s %sms user=%s" % (time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime()),
                  getattr(self, "command", None) or "-", path, code if code is not None else "-", ms, uid), flush=True)
        except Exception:
            pass
def push_resume():
    """After a restart the in-memory repeat-push loops are gone. Re-arm one loop for every order still searching inside its window (data-less push, a duplicate wake is harmless:
    sw.js asks /api/push/state for the real count), and send ONE sweep push so devices re-check state and drop alerts whose final sweep was lost with the old process. Returns the order ids resumed."""
    c = db()
    try:
        win = int(cfg(c, "search_timeout", 300)); now = int(time.time())
        ids = [r[0] for r in c.execute("SELECT id FROM delivery_orders WHERE status='searching' AND courier_id IS NULL AND (CASE WHEN search_started_at>0 THEN search_started_at ELSE created_at END)+?>?", (win, now)).fetchall()]
        uids = [r[0] for r in c.execute("SELECT DISTINCT s.user_id FROM push_subs s JOIN couriers cr ON cr.user_id=s.user_id WHERE cr.status='approved'").fetchall()]  # م87: المناديب فقط (هم من يحملون تنبيه طلب قد يعلق). كان البث لكل مشتركي التطبيق عند كل إعادة تشغيل فيصل إشعار لعملاء وصيدليات بلا سبب
    finally: c.close()
    def sweep():
        try:
            c2 = db()
            try:
                if uids: _push_to_users(c2, uids, 60, native=False)
            finally: c2.close()
        except Exception as e: print("PUSH RESUME ERR", e, file=sys.stderr)
    if uids: threading.Thread(target=sweep, daemon=True).start()
    for oid in ids: push_new_order(oid)
    return ids
def _rx_worker_acquire_lease(c, owner, now=None, lease_seconds=60):
    """Best-effort SQLite lease: only one server process sweeps a shared DB at a time.
    If the connection is a lightweight test double without SQL support, retain the old single-worker behavior.
    """
    if not hasattr(c, "execute"): return True
    now = int(now or time.time()); lease_seconds = max(10, int(lease_seconds))
    try:
        if not c.in_transaction: c.execute("BEGIN IMMEDIATE")
        row = c.execute("SELECT value FROM settings WHERE key='rx_claim_worker_lease'").fetchone()
        if row:
            try: active_owner, until = row["value"].rsplit("|", 1); until = int(until)
            except (ValueError, TypeError): active_owner, until = "", 0
            if until > now and active_owner != owner:
                c.rollback(); return False
        c.execute("INSERT INTO settings(key,value) VALUES('rx_claim_worker_lease',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",
                  ("%s|%d" % (owner, now + lease_seconds),))
        c.commit()
        return True
    except Exception as e:
        print("rx claim worker lease failed: %r" % (e,), file=sys.stderr)
        try: c.rollback()
        except Exception: pass
        return False


def rx_claim_worker(stop_event=None, interval=None, db_factory=None):
    """Periodic deadline processor for pharmacy claims. Disabled mode is a no-op.
    Uses a per-tick connection and a renewable SQLite lease so multiple app processes sharing the same DB do not all sweep.
    """
    stop_event = stop_event or threading.Event()
    interval = max(5, int(interval if interval is not None else os.environ.get("LAQINO_RX_CLAIM_SWEEP_SECONDS", "15")))
    db_factory = db_factory or db
    owner = secrets.token_hex(16)
    while not stop_event.is_set():
        c = None
        try:
            c = db_factory()
            if _rx_worker_acquire_lease(c, owner, lease_seconds=max(30, interval * 4)):
                processed = rx.refresh_claims(c)
                try: rx.stuck_direct_alerts(c)
                except Exception: pass
                if c.in_transaction: c.commit()
                if processed:
                    print("rx claim worker: processed %d expired claim(s)" % processed, file=sys.stderr)
        except Exception as e:
            print("rx claim worker failed: %r" % (e,), file=sys.stderr)
            try:
                if c: c.rollback()
            except Exception: pass
        finally:
            try:
                if c: c.close()
            except Exception: pass
        if stop_event.wait(interval): break

class CappedHTTPServer(ThreadingHTTPServer):
    """سيرفر متعدد الخيوط بسقف واضح.

    قبل كده: خيط جديد لكل اتصال بلا حد، وطابور استقبال ٥ اتصالات (الافتراضي في بايثون). أي بطء
    (استعلام بطيء أو قفل كتابة) كان بيخلّي الخيوط تتراكم والاتصالات الجديدة تترفض — تعليق جماعي.
    دلوقتي: طابور استقبال 128، وسقف خيوط متزامنة LAQINO_MAX_WORKERS (افتراضي 64)، والزائد بياخد
    503 فورًا مع Retry-After بدل ما يستنى في طابور مفتوح. كل طلب عادي بيفتح اتصال قاعدة واحد ويقفله،
    فـ64 خيط كفاية لحمولتنا الحالية وأعلى منها بمسافة.
    """
    daemon_threads = True
    request_queue_size = 128
    def __init__(self, *args, max_workers=None, **kwargs):
        self.max_workers = int(max_workers or os.environ.get("LAQINO_MAX_WORKERS") or 64)
        self._slots = threading.BoundedSemaphore(self.max_workers)
        self.rejected = 0
        super().__init__(*args, **kwargs)
    def _reject(self, request):
        """رد 503 سريع. بنقرا الطلب اللي في السوكيت الأول (قراءة مهملة) قبل الإغلاق،
        لأن الإغلاق وعنده بيانات مقروءة بيبعت RST للمتصفح بدل الرد."""
        body = json.dumps({"error": "الخادم مشغول حاليًا، جرّب بعد لحظات", "code": "server_busy"}, ensure_ascii=False).encode()
        try:
            request.settimeout(0.05)
            try: request.recv(8192)
            except OSError: pass
            request.sendall(b"HTTP/1.1 503 Service Unavailable\r\nContent-Type: application/json; charset=utf-8\r\n"
                            b"Retry-After: 2\r\nConnection: close\r\nContent-Length: " + str(len(body)).encode() + b"\r\n\r\n" + body)
            try: request.shutdown(1)  # SHUT_WR: بنقول للمتصفح الرد خلص
            except OSError: pass
        except OSError:
            pass
        finally:
            try: request.close()
            except OSError: pass
    def process_request(self, request, client_address):
        if not self._slots.acquire(blocking=False):
            self.rejected += 1
            return self._reject(request)
        try:
            super().process_request(request, client_address)
        except BaseException:
            self._slots.release(); raise
    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self._slots.release()

if __name__ == "__main__":
    _boot_n = _boot_mark()
    print(
        "BOOT_MARKER id=%s at=%s pid=%d boot_count=%s"
        % (BOOT_ID, time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(BOOT_AT)), os.getpid(), _boot_n),
        flush=True,
    )
    init(os.environ.get("LAQINO_ADMIN_PHONE"), os.environ.get("LAQINO_ADMIN_PASSWORD"))
    try: print("push resume: %d searching order(s) re-armed" % len(push_resume()))
    except Exception as e: print("push resume failed:", e, file=sys.stderr)
    try: print("search expiry: %d stale searching order(s) cancelled at boot" % len(expire_stuck_searches()))
    except Exception as e: print("search expiry at boot failed:", e, file=sys.stderr)
    threading.Thread(target=search_expiry_worker, name="delivery-search-expiry", daemon=True).start()
    threading.Thread(target=rx_claim_worker, name="rx-claim-deadlines", daemon=True).start()
    CappedHTTPServer((os.environ.get("HOST", "0.0.0.0"), int(os.environ.get("PORT", 8000))), H).serve_forever()

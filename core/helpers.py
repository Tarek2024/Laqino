"""لاقينو — دوال مساعدة نقية عديمة الحالة (شريحة B، الدفعة الأولى).

منقولة حرفيًا من server.py دون أي تغيير في المنطق (نفس الأسماء، نفس
السلوك، نفس الاستثناءات). لا تستورد server.py ولا أي وحدة من وحدات
المشروع، ولا تلمس قاعدة بيانات ولا ملفات ولا شبكة ولا ساعة ولا بيئة
تشغيل إلا قراءة WA_NUMBER من البيئة مرة واحدة عند الاستيراد (كما كان
يفعل server.py في السطر نفسه). server.py يعيد تصدير كل اسم هنا بنفس
الاسم، فلا ينكسر أي استيراد أو استدعاء قائم.

ملاحظات منقولة مع الكود (محفوظة كما هي):
- toint(v, default=0): المعامل default موجود في التوقيع الأصلي لكنه
  غير مستخدم — الدالة ترفع E(400) عند القيمة غير الرقمية ولا تعيد
  default أبدًا. أُبقي السلوك حرفيًا ولم «يُصلَح».
- E: صنف الاستثناء الوحيد للمشروع. كان معرّفًا في server.py؛ صار
  هنا لكي تستطيع الدوال المنقولة والوحدات المستخرجة لاحقًا رفعه
  فيُمسك به `except E` في route() (نفس الصنف، لا نسخة ثانية).
"""
import base64
import hashlib
import hmac
import os
import re
from urllib.parse import quote


# أكواد أخطاء ثابتة للعميل (machine-readable): العميل يترجم بالكود بدل عرض النص العربي.
# الرسالة العربية `error` تفضل زي ما هي؛ الكود بيتضاف جنبها فقط.
ERR_CODES = {400: "bad_request", 401: "unauthorized", 402: "insufficient_balance", 403: "forbidden",
             404: "not_found", 405: "method_not_allowed", 409: "conflict", 413: "payload_too_large",
             415: "unsupported_media", 422: "invalid", 429: "rate_limited", 500: "server_error",
             503: "unavailable"}
def err_code(status):
    try: return ERR_CODES.get(int(status), "error")
    except (TypeError, ValueError): return "error"
class E(Exception):
    def __init__(s, code, msg, err=None): s.code, s.msg, s.err = code, msg, err
    @property
    def err_code(s): return s.err or err_code(s.code)

# ---------------------------------------------------------------------------
# كتالوج أكواد الفشل — المصدر الوحيد للأسماء (سيرفر + سجل الأخطاء + لوحة الإدارة).
# مراجَع على الكود الفعلي (يوسف، 7 ديسمبر 2026). أي كود جديد يتضاف هنا الأول.
# severity: info | warning | error | critical
# ---------------------------------------------------------------------------
_SEV_BY_STATUS = {400: "warning", 401: "info", 402: "warning", 403: "warning", 404: "info", 405: "error",
                  409: "warning", 413: "warning", 415: "warning", 422: "warning", 429: "info", 500: "critical", 503: "error"}
_MSG_BY_STATUS = {400: "طلب غير صالح", 401: "سجّل الدخول تاني", 402: "رصيد غير كافٍ", 403: "مش مسموح تعمل ده",
                  404: "غير موجود", 405: "طريقة غير مدعومة", 409: "في تعارض، حدّث وحاول تاني", 413: "حجم كبير",
                  415: "نوع ملف غير مدعوم", 422: "قيم غير صالحة", 429: "محاولات كتير، حاول بعد شوية",
                  500: "حصلت مشكلة عندنا، حاول تاني", 503: "الخدمة واقفة دلوقتي"}
# أكواد خاصة: code -> (http أو 0 لو مش HTTP, message_ar ثابتة, severity)
CUSTOM_CODES = {
    "account_suspended": (403, "حسابك موقوف، تواصل مع الدعم", "warning"),
    "REGION_INACTIVE": (400, "المنطقة غير مفعّلة", "warning"),
    "REGION_UNRESOLVED": (400, "مش قادرين نحدد منطقة التوصيل لطلبك — اختار منطقة أو فعّل الموقع", "warning"),
    "OUT_OF_REGION": (403, "المحل أو الصيدلية في منطقة تانية", "warning"),
    "CLAIM_REQUIRED": (409, "احجز الروشتة الأول (استلام) وبعدها سعّرها", "warning"),
    "CLAIM_MODE_ACTIVE": (409, "وضع الحجز مفعّل — التحويل بيبقى لصيدلية واحدة بس", "warning"),
    "REGION_MISMATCH": (201, "الموقع الجغرافي في منطقة تانية عن منطقة الطلب", "warning"),
    "NO_COURIER_COVERAGE": (201, "مفيش مندوب معتمد بيغطي المنطقة دي دلوقتي", "warning"),
    # قرار المالك 8 ديسمبر 2026: الطلب (دليفري/سلة) ما يوصلش لمنطقة مش منطقة العميل — رفض صريح بدل التحويل الصامت
    "DELIVERY_NO_REGION": (400, "مفيش منطقة محددة لحسابك — اختار منطقتك الأول وبعدها اطلب", "warning"),
    "DELIVERY_REGION_CLOSED": (400, "منطقتك مقفولة أو مش موجودة دلوقتي — اختار منطقتك من حسابك الأول", "warning"),
    "DELIVERY_REGION_NOT_YOURS": (400, "الطلب لازم يكون في منطقتك — المنطقة المختارة مش منطقة حسابك", "warning"),
    "DELIVERY_GPS_OUT_OF_REGION": (400, "موقعك الجغرافي في منطقة تانية غير منطقة الطلب — الطلب لازم يكون في منطقتك", "warning"),
    "CART_NO_REGION": (400, "مفيش منطقة محددة لحسابك — اختار منطقتك الأول وبعدها ضيف للسلة", "warning"),
    "CART_REGION_CLOSED": (400, "منطقتك مقفولة أو مش موجودة دلوقتي — اختار منطقتك من حسابك الأول", "warning"),
    "CART_SHOP_OUT_OF_REGION": (403, "المحل ده في منطقة تانية غير منطقتك — تقدر تضيف من محلات منطقتك بس", "warning"),
    "CART_SHOP_REGION_CLOSED": (403, "منطقة المحل ده مقفولة دلوقتي — جرّب محل تاني في منطقتك", "warning"),
    "CART_OLD_REGION": (409, "سلتك فيها أصناف من منطقة تانية (منطقتك اتغيرت) — مش هنفضّي السلة. امسح السلة وابدأ من منطقتك الجديدة، أو ارجع لمنطقتك القديمة", "warning"),
    "REGION_FEE_MISSING": (400, "أجرة التوصيل مش متحددة للمنطقة دي", "warning"),
    "SAVE_CONFIRM_CANCELLED": (0, "الحفظ اتلغى — مفيش أي تغيير اتسجل", "info"),
    "ORDER_SEARCH_EXPIRED": (0, "محدش قبل الطلب خلال مدة البحث", "warning"),
    "NETWORK_UNREACHABLE": (0, "مفيش اتصال بالسيرفر — جرّب تاني", "info"),
}


def error_catalog():
    """الكتالوج كامل: أكواد الحالة + الأكواد الخاصة، بشكل موحّد للّوج وللوحة."""
    out = {}
    for st, code in ERR_CODES.items():
        out[code] = {"code": code, "http": int(st), "message_ar": _MSG_BY_STATUS.get(st, ""), "severity": _SEV_BY_STATUS.get(st, "error")}
    for code, (http, msg, sev) in CUSTOM_CODES.items():
        out[code] = {"code": code, "http": int(http), "message_ar": msg, "severity": sev}
    return out


def catalog_entry(code):
    """(http, message_ar, severity) لكود معروف، أو None لو مش في الكتالوج (يُسجَّل كغير مصنّف)."""
    e = error_catalog().get(str(code or ""))
    return (e["http"], e["message_ar"], e["severity"]) if e else None

WEAK_ADMIN_PW = {"password", "password1", "password123", "admin123", "admin12345", "adminadmin", "12345678", "123456789", "1234567890", "0123456789", "qwertyuiop", "1q2w3e4r5t", "letmein123", "changeme123", "laqino123", "laqino12345"}

PHONE = re.compile(r"^01[0125]\d{8}$")

WA_NUMBER = os.environ.get("LAQINO_WA_NUMBER", "01017011170")

AR_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789")

_AR = str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ة": "ه", "ى": "ي", "ؤ": "و", "ئ": "ي"})

PBKDF2_PW_ITERS = 600_000          # توصية OWASP لـPBKDF2-HMAC-SHA256 — للحسابات الجديدة ولإعادة التخزين
PBKDF2_PW_ITERS_LEGACY = 200_000    # تكلفة كل الهاشات الموجودة على البرودكشن قبل الترقية (ديسمبر 2026)

def hp(pw, salt, iters=PBKDF2_PW_ITERS_LEGACY):
    """هاش PBKDF2 عام (أكواد التحقق بتستخدمه بتكلفته القديمة زي ما هي)."""
    return hashlib.pbkdf2_hmac("sha256", pw.encode(), bytes.fromhex(salt), iters).hex()

def hpw(pw, salt, iters=PBKDF2_PW_ITERS):
    """هاش كلمة مرور بالتكلفة الحالية."""
    return hashlib.pbkdf2_hmac("sha256", pw.encode(), bytes.fromhex(salt), iters).hex()

def pw_check(pw, salt, stored):
    """يتحقق بكلمة المرور ويعيد (ok, needs_rehash).

    التكلفة القديمة مقبولة (200k) عشان الحسابات الموجودة ما تتقفلش، ولو الهاش
    القديم هو اللي نجح بنقول للسجل يعيد تخزينه بالتكلفة الجديدة (600k).
    """
    if not stored or not salt: return False, False
    try:
        if hmac.compare_digest(hpw(pw, salt), stored): return True, False
        if hmac.compare_digest(hpw(pw, salt, PBKDF2_PW_ITERS_LEGACY), stored): return True, True
    except (ValueError, TypeError):
        return False, False
    return False, False

def geo_pair(lat, lng, required=False):
    """يتحقق من زوج إحداثيات ويعيد (lat, lng) أو (None, None) إن لم يُرسَل؛ خطأ 400 لقيمة غير صالحة أو زوج ناقص."""
    if lat in (None, "") and lng in (None, ""):
        if required: raise E(400, "إحداثيات الموقع مطلوبة")
        return None, None
    try: la, ln = float(lat), float(lng)
    except (TypeError, ValueError): raise E(400, "إحداثيات الموقع غير صالحة")
    if not (-90 <= la <= 90 and -180 <= ln <= 180) or la != la or ln != ln: raise E(400, "إحداثيات الموقع غير صالحة")
    return round(la, 6), round(ln, 6)

def haversine_km(la1, ln1, la2, ln2):
    import math
    p1, p2 = math.radians(la1), math.radians(la2); dp, dl = p2 - p1, math.radians(ln2 - ln1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 6371.0088 * 2 * math.asin(min(1.0, math.sqrt(a)))

def listing_flags(d, cur_cond=None, cur_neg=0):
    cond = d["condition"] if "condition" in d else cur_cond
    if cond not in (None, "new", "used"): raise E(400, "حالة المنتج: new أو used")
    neg = d["negotiable"] if "negotiable" in d else cur_neg
    if neg is None: neg = 0
    if neg not in (0, 1, True, False): raise E(400, "قابل للتفاوض: true أو false")
    return cond, int(neg)

def check_admin_password(pw, phone=""):
    pw = str(pw)
    if len(pw) < 10: raise SystemExit("كلمة مرور المدير قصيرة: الحد الأدنى 10 أحرف (يُنصح بـ 12 فأكثر).")
    if len(set(pw)) < 4 or pw.lower() in WEAK_ADMIN_PW or pw == phone or phone and phone in pw: raise SystemExit("كلمة مرور المدير ضعيفة (متكررة أو شائعة أو تحتوي رقم الهاتف). اختر كلمة أخرى.")
    if pw.startswith("ضع-") or "كلمة-قوية" in pw or pw.startswith("XXXX"): raise SystemExit("كلمة مرور المدير ما زالت النص التوضيحي من env.example. اكتب كلمة حقيقية.")

def _exif_orientation(seg):
    """Read only the Orientation tag (1-8) from an APP1 'Exif' payload; None when absent or malformed."""
    try:
        if seg[:6] != b"Exif\0\0": return None
        t = seg[6:]; bo = {b"II": "little", b"MM": "big"}[t[:2]]; i4 = lambda o: int.from_bytes(t[o:o + 4], bo); i2 = lambda o: int.from_bytes(t[o:o + 2], bo)
        if i2(2) != 42: return None
        ifd = i4(4); n = i2(ifd)
        for k in range(min(n, 64)):
            e = ifd + 2 + 12 * k
            if i2(e) == 0x0112 and i2(e + 2) == 3 and i4(e + 4) == 1:
                v = i2(e + 8); return v if 2 <= v <= 8 else None
    except Exception: return None

def strip_image_metadata(raw):
    """Remove EXIF/GPS, XMP, IPTC, comments and trailing data from uploaded JPEG/PNG without re-encoding pixels.
    JPEG keeps ICC/Adobe colour segments and, if the photo was rotated, a minimal EXIF holding only Orientation (so phone photos don't turn sideways).
    Raises ValueError on a malformed file."""
    if raw[:3] == b"\xff\xd8\xff":
        out = bytearray(b"\xff\xd8"); i = 2; n = len(raw); ori = None; keep = []; scans = 0
        while True:
            if i >= n or raw[i] != 0xFF: raise ValueError("jpeg: bad marker")
            while i < n and raw[i] == 0xFF: i += 1  # fill bytes
            if i >= n: raise ValueError("jpeg: truncated")
            mk = raw[i]; i += 1
            if mk == 0xD9:  # EOI: everything after it (appended thumbnails, second images, junk) is discarded
                if not scans: raise ValueError("jpeg: EOI before SOS")
                for k in keep: out += k
                if ori:  # minimal big-endian TIFF: one IFD0 entry, Orientation
                    ex = b"Exif\0\0MM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01" + ori.to_bytes(2, "big") + b"\0\0\0\0\0\0"
                    out[2:2] = b"\xff\xe1" + (len(ex) + 2).to_bytes(2, "big") + ex
                return bytes(out + b"\xff\xd9")
            if mk == 0xD8 or 0xD0 <= mk <= 0xD7 or mk == 0x01: continue
            if i + 2 > n: raise ValueError("jpeg: truncated")
            ln = int.from_bytes(raw[i:i + 2], "big")
            if ln < 2 or i + ln > n: raise ValueError("jpeg: bad length")
            seg = raw[i + 2:i + ln]; i += ln
            if mk == 0xE1:
                o = _exif_orientation(seg); ori = o if o else ori
            elif mk in (0xE0, 0xEE) or (mk == 0xE2 and seg[:12] == b"ICC_PROFILE\0") or not 0xE0 <= mk <= 0xFE:  # JFIF, Adobe, ICC, and every non-APPn/COM marker (tables, frame, scan)
                keep.append(bytes([0xFF, mk]) + ln.to_bytes(2, "big") + seg)
            if mk == 0xDA:  # entropy-coded data runs until the next real marker (FF00 is a stuffed byte, FFD0-D7 are restarts); progressive files have several scans
                scans += 1; j = i
                while True:
                    j = raw.find(b"\xff", j)
                    if j < 0 or j + 1 >= n: raise ValueError("jpeg: no EOI")
                    if raw[j + 1] == 0 or 0xD0 <= raw[j + 1] <= 0xD7 or raw[j + 1] == 0xFF: j += 1 if raw[j + 1] == 0xFF else 2; continue
                    break
                keep.append(raw[i:j]); i = j
    if raw[:8] == b"\x89PNG\r\n\x1a\n":
        out = bytearray(raw[:8]); i = 8; n = len(raw); first = True
        while i < n:
            if i + 12 > n: raise ValueError("png: truncated chunk")
            ln = int.from_bytes(raw[i:i + 4], "big"); ty = raw[i + 4:i + 8]
            if ln > n or i + 12 + ln > n: raise ValueError("png: bad length")
            if first and ty != b"IHDR": raise ValueError("png: no IHDR")
            first = False
            if ty not in (b"eXIf", b"tEXt", b"zTXt", b"iTXt", b"tIME"): out += raw[i:i + 12 + ln]  # drop metadata chunks, keep everything needed to render
            i += 12 + ln
            if ty == b"IEND": return bytes(out)
        raise ValueError("png: no IEND")
    raise ValueError("unsupported")

def image_dimensions(raw):
    """(width, height) من ترويسة JPEG/PNG من غير أي مكتبة خارجية. None لو مش معروف.

    بتستخدم في التحقق من مقاس صورة إعلان الرئيسية (الحد الأدنى 1200×675)
    قبل الحفظ، بدل ما صورة صغيرة تتحفظ وتطلع مبكسلة في الكارت.
    """
    try:
        if raw[:8] == b"\x89PNG\r\n\x1a\n" and raw[12:16] == b"IHDR":
            return int.from_bytes(raw[16:20], "big"), int.from_bytes(raw[20:24], "big")
        if raw[:3] == b"\xff\xd8\xff":
            i, n = 2, len(raw)
            while i + 9 < n:
                if raw[i] != 0xFF:
                    i += 1
                    continue
                mk = raw[i + 1]
                if mk in (0xD8, 0x01) or 0xD0 <= mk <= 0xD7:
                    i += 2
                    continue
                ln = int.from_bytes(raw[i + 2:i + 4], "big")
                if ln < 2:
                    return None
                if mk in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                    h = int.from_bytes(raw[i + 5:i + 7], "big")
                    w = int.from_bytes(raw[i + 7:i + 9], "big")
                    return (w, h) if w and h else None
                i += 2 + ln
    except Exception:
        return None
    return None

def _b64u(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()

def norm_ar(t, strip_title=True):
    # الأرقام الهندية (٠-٩ والفارسية ۰-۹) بتتحول لاتينية زي الدالة القديمة gsearch.norm،
    # وإلا «بنادول ٥٠٠» مايلاقيش «بنادول 500» في البحث ومطابقة أصناف الروشتة.
    t = re.sub(r"[\u064B-\u065F\u0670\u0640]", "", str(t or "")).translate(_AR).translate(AR_DIGITS).lower()
    t = re.sub(r"\s+", " ", t).strip()
    if strip_title: t = re.sub(r"^(دكتور|دكتوره|د\.|د)\s+", "", t)
    return t.strip()

# ألقاب وأسماء أنواع نشاط بنكتبها في البحث وهي مش جزء من اسم الحاجة نفسها: «دكتور أحمد قطب» = «أحمد قطب».
# (مطبّعة بنفس تطبيع norm_ar: ة→ه، أ/إ/آ→ا، بلا تشكيل، حروف صغيرة.)
Q_TITLES = frozenset(("دكتور", "دكتوره", "د", "طبيب", "صيدليه", "مطعم", "محل", "معمل", "سوق"))

def split_query(t):
    """(كلمات البحث، كلمات اللقب/النوع). اللقب/النوع بيتشال من أول الاستعلام وآخره بس («صيدلية النور»، «الشام مطعم»)؛
    في النص بيفضل كلمة عادية («أبو سوق»). ولو الاستعلام كله ألقاب («دكتور») ما بنشيلش حاجة: الكلمات = [] والنوع = كلها."""
    ws = norm_ar(t, False).split()
    is_k = lambda w: w.strip(".") in Q_TITLES
    if ws and all(is_k(w) for w in ws): return [], {w.strip(".") for w in ws}
    lo, hi, kinds = 0, len(ws), set()
    while lo < hi and is_k(ws[lo]): kinds.add(ws[lo].strip(".")); lo += 1
    while hi > lo and is_k(ws[hi - 1]): kinds.add(ws[hi - 1].strip(".")); hi -= 1
    return ws[lo:hi], kinds

def search_kinds(t):
    """كلمات اللقب/النوع في طرفي الاستعلام — تحدد القسم المطلوب («صيدلية النور» = الصيدليات بس)."""
    return split_query(t)[1]

def norm_search(t):
    """تطبيع استعلام بحث: norm_ar ثم حذف اللقب/النوع من الطرفين فقط (مش من النص) قبل التقطيع."""
    return " ".join(split_query(t)[0])

def toint(v, default=0):
    try: return int(v)
    except (TypeError, ValueError): raise E(400, "قيمة رقمية غير صحيحة")

def wa_to_local(wa_id):
    """WhatsApp sender id (e.g. 201012345678) -> local Egyptian mobile (01012345678), or None."""
    d = re.sub(r"\D", "", str(wa_id or "").translate(AR_DIGITS))
    if d.startswith("20") and len(d) == 12: d = "0" + d[2:]
    return d if PHONE.match(d) else None

def wa_codes(text): return re.findall(r"(?<!\d)\d{6}(?!\d)", str(text or "").translate(AR_DIGITS))  # Arabic-Indic digits accepted

def wa_link(code): return "https://wa.me/20%s?text=%s" % (WA_NUMBER.lstrip("0"), quote("كود التحقق من لاقينو: " + code))

def _wa_stored(code, salt):
    if not salt: return code  # salt NULL = legacy plaintext row (codes live 10 minutes)
    try: return hp(code, salt)
    except ValueError: return ""  # ملح تالف في القاعدة = لا تطابق، بدل إسقاط الـ webhook بخطأ 500


# --- restructure stage: shared exact-identical helpers (moved from modules, behavior unchanged) ---
def clamp_int(v, d, lo, hi):
    try: return max(lo, min(int(v), hi))
    except (TypeError, ValueError): return d


def strict_int(v):
    return None if isinstance(v, bool) or not isinstance(v, int) else v


def contains_phone_number(text):
    """8 أرقام متتالية فأكثر (بعد توحيد الأرقام العربية وإزالة الفواصل) تُعدّ رقم هاتف: التواصل يتم عبر المنصة فقط."""
    t = str(text or "").translate(str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789"))
    return bool(re.search(r"\d{8,}", re.sub(r"(?<=\d)[\s.\-_/]+(?=\d)", "", t)))

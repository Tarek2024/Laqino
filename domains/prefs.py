"""تفضيلات المستخدم (اللغة + الوضع الداكن) ورسائل الباك اند بالإنجليزي. وحدة مستقلة: لا تستورد server.py ولا تلمس
جداول الدليفري/الروشتات. الجدول user_prefs يُنشأ عند أول استخدام (CREATE IF NOT EXISTS) فلا حاجة لتعديل السكيما."""
import json, os, re, time

LANGS = ("ar", "en")
THEMES = ("light", "dark")
_DDL = "CREATE TABLE IF NOT EXISTS user_prefs(user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE, lang TEXT, theme TEXT, updated_at INTEGER NOT NULL DEFAULT 0)"


def install(c):
    """إنشاء الجدول وقت الإقلاع (server.init). ممنوع DDL على مسار الطلب — قفل DDL في core/guarded_sqlite.py."""
    c.execute(_DDL)


def _ensure(c):
    return bool(c.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='user_prefs'").fetchone())


def get(c, uid):
    if not _ensure(c): return {"lang": None, "theme": None}
    r = c.execute("SELECT lang,theme FROM user_prefs WHERE user_id=?", (uid,)).fetchone()
    return {"lang": r["lang"] if r else None, "theme": r["theme"] if r else None}


def save(c, uid, d):
    """يحفظ lang/theme المرسلة فقط. يرجع (ok, error_message_ar)."""
    lang, theme = d.get("lang"), d.get("theme")
    if lang is not None and lang not in LANGS: return False, "اللغة غير صالحة"
    if theme is not None and theme not in THEMES: return False, "الوضع غير صالح"
    if lang is None and theme is None: return False, "لا توجد تعديلات"
    _ensure(c)
    cur = get(c, uid)
    c.execute("INSERT INTO user_prefs(user_id,lang,theme,updated_at) VALUES(?,?,?,?) ON CONFLICT(user_id) DO UPDATE SET lang=excluded.lang,theme=excluded.theme,updated_at=excluded.updated_at",
              (uid, lang or cur["lang"], theme or cur["theme"], int(time.time())))
    c.commit()
    return True, None


# ---- رسائل الأخطاء/النجاح بالإنجليزي ----
_EN = None
_PATS = None


def _load():
    global _EN, _PATS
    if _EN is not None: return
    try:
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "i18n_messages_en.json"), encoding="utf-8") as f: _EN = json.load(f)
    except (OSError, ValueError): _EN = {}
    _PATS = []
    for ar, en in _EN.items():
        if "%s" in ar or "%d" in ar:
            parts = [re.escape(p) for p in re.split(r"%[sd]", ar)]
            _PATS.append((re.compile("^" + "(.*?)".join(parts) + "$", re.S), en))


def wants_en(headers):
    try: return (headers.get("X-Lang") or "").strip().lower() == "en"
    except Exception: return False


def wants_ar(headers):
    """الطلب طالب عربي صريح (X-Lang: ar) — بيتحكم في ترتيب الاسم المعروض بس."""
    try: return (headers.get("X-Lang") or "").strip().lower() == "ar"
    except Exception: return False


def tr(msg, lang):
    """يترجم رسالة عربية للعميل لو lang == 'en' وهي في القاموس؛ غير كده ترجع كما هي."""
    if lang != "en" or not isinstance(msg, str): return msg
    _load()
    if msg in _EN: return _EN[msg]
    for rx, en in _PATS:
        m = rx.match(msg)
        if m:
            it = iter(m.groups())
            return re.sub(r"%[sd]", lambda _: next(it, ""), en)
    return msg

import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""حارس: إعادة بناء أي جدول في SQLite بتمر من مسار واحد — core.rebuild.rebuild_table.

عيب 8 ديسمبر 2026 (no such table: main.rx_offers_old): rx.py كان بيعمل RENAME → CREATE → INSERT SELECT → DROP
بإيده، فماكانش بياخد حماية fk_safe/legacy_alter_table أبدًا، والـRENAME (SQLite ≥3.25) أعاد كتابة جسم trigger
خلاه يقرأ من الجدول المؤقت. التست ده بيفشل لو أي ملف بره core/rebuild.py فيه نمط إعادة بناء يدوي.

الفحص على نص الملف بعد التطبيع (سطر ملزوق بسطر، والسلاسل الملزوقة/المضافة بتتوصل) وبعد شيل الكومنتات
والـdocstrings — فالنمط المقسوم على سطرين أو المكتوب بـ«ALTER TABLE » + t + « RENAME TO » بيتمسك،
والتوثيق اللي بيذكر النمط الممنوع ما بيفشّلش الحارس.

المستثنى: core/rebuild.py (المسار الآمن نفسه)، ومجلد tests/ (اختبارات بتحاكي قواعد قديمة عن قصد).
"""
import ast, io, os, re, sys, tokenize

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALLOWED = {os.path.join("core", "rebuild.py")}
# tests/ مستثنى بقرار المالك (8 ديسمبر 2026): التستات بتحاكي قواعد قديمة عن قصد (بتعمل rx_offers_old
# وlistings_new بنفسها عشان تختبر الترقية)، فوجود النمط جواها مقصود ومش مخالفة. الحارس بيخص كود الإنتاج.
SKIP_DIRS = {".git", "tests", "node_modules", "__pycache__", ".venv", "venv", "static", "downloads"}

_SUFFIX = r"(?:new|old|legacy|bak|backup|copy|tmp|temp)"
PATTERNS = (
    ("RENAME يدوي", re.compile(r"ALTER\s+TABLE\s+[^\s;]{1,120}?\s+RENAME\s+TO\b", re.I)),
    ("جدول مؤقت/نسخة (_new/_old/_legacy/_bak)", re.compile(r"CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?[\"'`]?\w+_%s\b" % _SUFFIX, re.I)),
    ("نسخ من جدول مؤقت", re.compile(r"INSERT\s+(?:OR\s+\w+\s+)?INTO\s+[\"'`]?\w+[\"'`]?\s*\([^)]*\)\s*SELECT\b[^;]{0,600}?\bFROM\s+[\"'`]?\w+_%s\b" % _SUFFIX, re.I)),
    ("مسح جدول مؤقت", re.compile(r"DROP\s+TABLE\s+(?:IF\s+EXISTS\s+)?[\"'`]?\w+_%s\b" % _SUFFIX, re.I)),
)


def _blank_comments(src):
    lines = src.splitlines()
    try:
        toks = list(tokenize.generate_tokens(io.StringIO(src).readline))
    except (tokenize.TokenError, IndentationError, SyntaxError):
        return lines
    for t in toks:
        if t.type == tokenize.COMMENT:
            r, c = t.start
            lines[r - 1] = lines[r - 1][:c]
    return lines


def _doc_lines(src):
    try:
        tree = ast.parse(src)
    except SyntaxError:
        return set()
    out = set()
    for node in ast.walk(tree):
        if isinstance(node, (ast.Module, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            body = getattr(node, "body", [])
            if body and isinstance(body[0], ast.Expr) and isinstance(body[0].value, ast.Constant) and isinstance(body[0].value.value, str):
                d = body[0].value
                out.update(range(d.lineno, (getattr(d, "end_lineno", None) or d.lineno) + 1))
    return out


def normalize(src):
    """(نص مطبّع، بدايات السطور) — الكومنتات والـdocstrings مشمولة بالشيل، والسطور متوصلة بمسافة."""
    docs = _doc_lines(src)
    lines = _blank_comments(src)
    text, starts = "", []
    for i, line in enumerate(lines, 1):
        code = "" if i in docs else line
        # التطبيع لكل سطر لوحده عشان أرقام السطور تفضل صح (السطور بتتوصل بمسافة فالنمط المقسوم بيتمسك)
        code = re.sub(r"[\"']\s*[\"']", "", code)      # سلسلتين ملزوقتين
        code = re.sub(r"[\"']\s*\+\s*", " ", code)    # " +  ← بتشيل علامة السلسلة وتسيبلنا المتغيّر
        code = re.sub(r"\s*\+\s*[\"']", " ", code)    # + "
        code = code.replace('"', " ").replace("'", " ")
        starts.append(len(text))
        text += code + " "
    return text, starts


def _line_of(starts, pos):
    lo, hi = 0, len(starts) - 1
    while lo < hi:
        mid = (lo + hi + 1) // 2
        if starts[mid] <= pos: lo = mid
        else: hi = mid - 1
    return lo + 1


def scan_source(src):
    text, starts = normalize(src)
    hits = []
    for label, rx in PATTERNS:
        for m in rx.finditer(text):
            hits.append((_line_of(starts, m.start()), label, m.group(0)[:160].strip()))
    hits.sort()
    return hits


# ───── فحص الحارس نفسه: الأنماط اللي كان بيفوّتها + الإيجابية الكاذبة ─────
SELF_TESTS = {
    "RENAME مقسوم على سطرين": (
        'def f(c):\n    c.execute("ALTER TABLE listings "\n              "RENAME TO listings_old")\n', True),
    "إعادة بناء باسم محايد (_bak)": (
        'def f(c):\n'
        '    c.execute("CREATE TABLE listings_bak AS SELECT * FROM listings")\n'
        '    c.execute("DROP TABLE listings")\n'
        '    c.execute("CREATE TABLE listings(id INTEGER PRIMARY KEY)")\n'
        '    c.execute("INSERT INTO listings(id) SELECT id FROM listings_bak")\n'
        '    c.execute("DROP TABLE listings_bak")\n', True),
    "RENAME مبني بـ«+» على متغيّر": (
        'def f(c, t, tmp):\n    c.execute("ALTER TABLE " + t + " RENAME TO " + tmp)\n', True),
    "توثيق بيذكر النمط الممنوع (ما يفشّلش)": (
        'def f():\n    """ممنوع ALTER TABLE listings RENAME TO listings_old أو CREATE TABLE x_new هنا."""\n    return 1\n', False),
    "كومنت بيذكر النمط الممنوع (ما يفشّلش)": (
        'def f():\n    # ALTER TABLE listings RENAME TO listings_old\n    return 1\n', False),
}

for name, (src, should_hit) in SELF_TESTS.items():
    got = scan_source(src)
    if should_hit and not got:
        print("FAIL حارس مسار إعادة البناء ما مسكش النمط: %s" % name); sys.exit(1)
    if not should_hit and got:
        print("FAIL إيجابية كاذبة (%s): %s" % (name, got)); sys.exit(1)
print("PASS الحارس بيمسك الأنماط الثلاثة اللي كان بيفوّتها، وما بيفشّلش على توثيق/كومنت")
print("PASS الحارس نفسه: %d نمط محروس" % len(PATTERNS))

hits = []
for base, dirs, files in os.walk(ROOT):
    dirs[:] = [d for d in dirs if d not in SKIP_DIRS and not d.startswith(".")]
    for fn in files:
        if not fn.endswith(".py"): continue
        path = os.path.join(base, fn)
        rel = os.path.relpath(path, ROOT)
        if rel in ALLOWED: continue
        try:
            src = open(path, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        for line, label, snippet in scan_source(src):
            hits.append((rel, line, label, snippet))

if hits:
    print("")
    print("FAIL %d: إعادة بناء جدول مكتوب بالإيد برة المسار الآمن (core.rebuild.rebuild_table)" % len(hits))
    print("")
    for rel, line, label, snippet in hits:
        print("  %s:%d — %s" % (rel, line, label))
        print("      %s" % snippet)
    print("""
ده مش «تست وقع» — ده ترحيل جدول مكتوب بالإيد، وبيلف على قاعدة البرودكشن وقت النشر.
لو عدّى، فيه احتمالين حقيقيين:
  • السيرفر ما يقومش بعد النشر، وإعادة التشغيل تدخل crash loop. ده بالظبط اللي حصل 8 ديسمبر 2026:
    الـRENAME اليدوي في rx.py خلّى trigger ntf_rx_access يقرأ من rx_offers_old، فأي تحويل روشتة
    (POST /api/admin/prescriptions/<id>/forward-many) رجع 500 «no such table: main.rx_offers_old».
  • صفوف سليمة تضيع أو تقعد مركونة في جدول قديم (_old / _legacy / _new / _bak) ومش بتوصل للجدول الحقيقي.

البديل — core.rebuild.rebuild_table(c, "<table>", "<DDL الجديد>", COLUMNS, source={...}):
    from core.rebuild import rebuild_table
    rebuild_table(c, "rx_offers", OFFERS_DDL, OFFER_COLUMNS, defaults=OFFER_DEFAULTS)
  وبيغطي: PRAGMA legacy_alter_table=ON (فأجسام triggers/views ما بتتغيّرش)، معاملة واحدة + rollback،
  مقارنة عدد الصفوف قبل/بعد، PRAGMA foreign_key_check للجدول نفسه (اليتيم القديم ما يمنعش الإقلاع
  والمخالفة الجديدة تتراجع)، إرجاع triggers الجدول زي ما كانت، ودمج بقايا _old/_legacy/_new.
  أمثلة حقيقية: server.py (medicine_inquiries)، market.py (listings)، rx.py (rx_offers)، order_offers.""")
    sys.exit(1)

print("PASS كل إعادة بناء جدول في المشروع بتمر من core.rebuild.rebuild_table")
print("ALL PASSED")

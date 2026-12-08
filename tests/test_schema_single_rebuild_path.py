import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""حارس: إعادة بناء أي جدول في SQLite بتمر من مسار واحد — core.rebuild.rebuild_table.

عيب 8 ديسمبر 2026 (no such table: main.rx_offers_old): rx.py كان بيعمل RENAME → CREATE → INSERT SELECT → DROP
بإيده، فماكانش بياخد حماية fk_safe/legacy_alter_table أبدًا، والـRENAME (SQLite ≥3.25) أعاد كتابة جسم trigger
خلاه يقرأ من الجدول المؤقت. التست ده بيفشل لو أي ملف بره core/rebuild.py فيه نمط إعادة بناء يدوي.

المستثنى: core/rebuild.py (المسار الآمن نفسه)، ومجلد tests/ (اختبارات بتحاكي قواعد قديمة عن قصد).
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALLOWED = {os.path.join("core", "rebuild.py")}
# tests/ مستثنى بقرار المالك (8 ديسمبر 2026): التستات بتحاكي قواعد قديمة عن قصد (بتعمل rx_offers_old
# وlistings_new بنفسها عشان تختبر الترقية)، فوجود النمط جواها مقصود ومش مخالفة. الحارس بيخص كود الإنتاج.
SKIP_DIRS = {".git", "tests", "node_modules", "__pycache__", ".venv", "venv", "static", "downloads"}

PATTERNS = (
    ("RENAME يدوي", re.compile(r"ALTER\s+TABLE\s+[\w\"'%{}()\[\] .]+\s+RENAME\s+TO", re.I)),
    ("جدول مؤقت _new/_old/_legacy", re.compile(r"CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?[\"']?\w+_(?:new|old|legacy)\b", re.I)),
    ("نسخ من جدول مؤقت", re.compile(r"INSERT\s+INTO\s+[\"']?\w+[\"']?\s*\([^)]*\)\s*SELECT\b.*\bFROM\s+[\"']?\w+_(?:old|legacy|new)\b", re.I)),
    ("مسح جدول مؤقت", re.compile(r"DROP\s+TABLE\s+(?:IF\s+EXISTS\s+)?[\"']?\w+_(?:old|legacy|new)\b", re.I)),
)

hits = []
for base, dirs, files in os.walk(ROOT):
    dirs[:] = [d for d in dirs if d not in SKIP_DIRS and not d.startswith(".")]
    for fn in files:
        if not fn.endswith(".py"): continue
        path = os.path.join(base, fn)
        rel = os.path.relpath(path, ROOT)
        if rel in ALLOWED: continue
        try:
            lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
        except OSError:
            continue
        for i, line in enumerate(lines, 1):
            if line.lstrip().startswith("#"): continue
            for label, rx in PATTERNS:
                if rx.search(line):
                    hits.append((rel, i, label, line.strip()))

if hits:
    print("FAIL %d إعادة بناء جدول يدوية برة core/rebuild.py:" % len(hits))
    for rel, i, label, line in hits:
        print("  %s:%d — %s" % (rel, i, label))
        print("      %s" % line[:160])
    print("""
البديل: core.rebuild.rebuild_table(c, "<table>", "<DDL الجديد>", COLUMNS, source={...})
  • بيحوّل الـRENAME لـPRAGMA legacy_alter_table=ON (فأجسام triggers/views ما بتتغيّرش)،
  • معاملة واحدة + rollback، ومقارنة عدد الصفوف قبل/بعد،
  • PRAGMA foreign_key_check للجدول نفسه قبل/بعد (اليتيم القديم ما يمنعش الإقلاع، والمخالفة الجديدة تتراجع)،
  • بيرجّع triggers الجدول زي ما كانت، وبيجمّع بقايا _old/_legacy.
مثال حقيقي: server.py (medicine_inquiries) و market.py (listings) و rx.py (rx_offers) و order_offers.""")
    sys.exit(1)

print("PASS كل إعادة بناء جدول في المشروع بتمر من core.rebuild.rebuild_table")
print("ALL PASSED")

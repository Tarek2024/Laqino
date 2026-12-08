"""Read-only release/cache and documentation inventory check.

Run from the repository root: python3 check_versions.py
This check does not build Android, contact Firebase, or deploy anything.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CURRENT_DOCS = {
    "README.md", "README_UPDATE.md", "STATUS.md",
    "PROJECT_STATE.md", "HANDOFF.md",
}
OUT_OF_SCOPE_DOCS = {
    "android/README_ANDROID.md",
    "testenv/README.txt",
    # تطبيق الأدمن (فلاتر) — مش جزء من التطبيق المنشور ولا من جرد التوثيق، زي design-previews
    "admin-flutter/README.md",
}
ARCHIVE_EXACT = {
    "docs/archive/README_HISTORY.md", "docs/archive/PHASE18_HANDOFF.md", "docs/archive/UPDATE-INSTRUCTIONS.txt",
    "docs/ROADMAP.md", "docs/PROJECT_STATUS.md", "docs/CONSOLIDATED_REPORT.md",
    "docs/archive/CHANGES_PHASE11.md", "docs/archive/PROJECT_REVIEW_PHASE19.md",
    "docs/archive/RX_AUTO_DISTRIBUTION_PHASE53.md", "docs/archive/TEST_RESULTS_2026-10-23.md", "docs/archive/TEST_RESULTS_PHASE48.md",
    "docs/archive/BACKUP_AND_ROLLBACK_PHASE48.md", "docs/archive/PATCH_README.txt",
}
ARCHIVE_PREFIXES = (
    "README_UPDATE_PHASE", "BACKUP_AND_ROLLBACK_PHASE",
    "TEST_RESULTS_PHASE", "PHASE",
)
ARCHIVE_DIRS = ("docs/steps/", "docs/phases/", "docs/implementation/", "docs/archive/")
OPERATIONAL_DOCS = {
    "admin-app/README.md",  # README تطبيق لوحة الإدارة (wrapper APK): مرجع تشغيلي، مش مستند إصدار
    "CHANGELOG.md", "docs/COURIER_RECEIVING_AUDIT.md", "DEPLOY.md", "PLAN_PHARMACY_DELIVERY.md", "docs/SHOPS_PLAN.md",
    "docs/HOMEPAGE_ASYNC_TESTS.md", "docs/HOMEPAGE_DEBUG_NOTES.md",
    "docs/HOMEPAGE_RELIABILITY.md", "docs/HOMEPAGE_TEST_RUNBOOK.md",
    "docs/INDEX.md", "docs/WORKFLOW.md",
    "docs/audit/UNIFICATION-REPORT.md", "docs/audit/OWNER-DECISIONS.md", "docs/audit/INVENTORY-branches.txt",
    "docs/audit/DATA-SAFETY.md", "docs/audit/RESTRUCTURE-PLAN.md", "docs/audit/SCHEMA-REAL.txt", "docs/audit/FINAL-AUDIT-REPORT.md", "docs/audit/ORIGINALS-COMPARISON.md", "docs/audit/FOUNDATION-REPORT.md", "docs/NOTIFICATIONS.md", "docs/TESTING.md", "docs/DEPLOYMENT.md", "docs/ANDROID.md", "docs/SECURITY.md", "docs/MIGRATIONS.md", "docs/REFACTORING_PLAN.md", "docs/audit/STRUCTURE-CHANGELOG.md", "docs/audit/AUDIT-PROGRESS.md", "docs/audit/UNIFICATION-PLAN.md", "docs/audit/UNIFICATION-LOG.md", "docs/audit/BRANCH-MAPPING.md", "docs/audit/S2-VERIFICATION.md", "docs/audit/PROPOSAL-safe-preview-checks.md", "docs/audit/FEATURE-CATALOG.md",
    "docs/ARCHITECTURE.md", "docs/ENVIRONMENT.md", "docs/DATABASE.md", "docs/DEVELOPMENT.md", "docs/NEW_DEVELOPER.md", "docs/DELIVERY-NOTES.md",
    "docs/DECISIONS.md",  # سجل قرارات الفرع (سطر لكل قرار): مرجع تشغيلي، مش مستند إصدار
    "docs/FULL-CYCLE-REVIEW.md",  # قاعدة إلزامية: مراجعة دورة الجزء كاملة من الكود قبل أي تعديل — مرجع تشغيلي
    "docs/provider-delivery-map.md",  # خريطة «طلب المندوب من مؤسسة» في main (قراءة من الكود) — مرجع تشغيلي
    "docs/ADMIN_EN_FIELDS.md",  # حقول الاسم الإنجليزي (اختياري) في لوحة الإدارة — مرجع تشغيلي للواجهة/الـAPI
    "docs/PUSH_BROADCAST_API.md",  # عقد API إشعار العرض (رفع صورة + إرسال) — مرجع تشغيلي
    "docs/REGION-GOVERNANCE.md",  # قواعد حوكمة المنطقة (region_id الحاكم، ممنوع التغيير من GPS) — مرجع تشغيلي
    "docs/qa/rtl-chevrons-root-cause.md",
    "docs/qa/local-seed.md",  # بذرة قاعدة محلية للاختبارات — مرجع تشغيلي  # سبب جذري لبند أسهم RTL (قاعدة: السبب الجذري قبل أي إصلاح تاني) — مرجع تشغيلي
}

def classify_doc(relative):
    """Return current, historical, out-of-scope, or None (unclassified)."""
    name = Path(relative).name
    if relative in CURRENT_DOCS:
        return "current"
    if relative in OUT_OF_SCOPE_DOCS:
        return "out-of-scope"
    if relative in OPERATIONAL_DOCS:
        return "out-of-scope"
    if relative in ARCHIVE_EXACT or relative.startswith(ARCHIVE_DIRS):
        return "historical"
    if name.startswith(ARCHIVE_PREFIXES):
        return "historical"
    if re.match(r"^(?:PHASE|.*_PHASE)\d", name, re.I):
        return "historical"
    if relative.startswith("design-previews/"):  # معاينات تصميم Flutter (Concept A/B): مش جزء من التطبيق المنشور ولا من جرد التوثيق
        return "out-of-scope"
    if name.lower().startswith("readme"):
        return "unclassified"
    if relative.startswith("docs/") and Path(relative).suffix.lower() in {".md", ".txt", ".rst"}:
        return "unclassified"
    if relative in {"CHANGELOG.md", "docs/COURIER_RECEIVING_AUDIT.md", "DEPLOY.md", "PLAN_PHARMACY_DELIVERY.md", "docs/SHOPS_PLAN.md"}:
        return "out-of-scope"
    return "out-of-scope"

def has_archive_notice(text):
    head = "\n".join(text.splitlines()[:8]).upper()
    return "ARCHIVE" in head or "مؤرشف" in head or "أرشيف" in head

def run_check(root=ROOT):
    errors = []
    version_path = root / "VERSION"
    values = {}
    for line in version_path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if "=" not in line:
            errors.append(f"VERSION: malformed line: {line!r}")
            continue
        key, value = line.split("=", 1)
        key, value = key.strip(), value.strip()
        if key in values:
            errors.append(f"VERSION: duplicate key: {key}")
        values[key] = value
    release, cache = values.get("release", ""), values.get("cache", "")
    if set(values) != {"release", "cache"}:
        errors.append("VERSION: expected exactly release and cache keys")
    if not re.fullmatch(r"phase-\d+[a-zA-Z0-9_-]*", release):
        errors.append(f"VERSION: invalid release {release!r}")
    if not re.fullmatch(r"laqino-v\d+", cache):
        errors.append(f"VERSION: invalid cache {cache!r}")

    sw = (root / "static/sw.js").read_text(encoding="utf-8")
    matches = re.findall(r'\bconst\s+V\s*=\s*["\'](laqino-v\d+)["\']', sw)
    if len(matches) != 1:
        errors.append(f"static/sw.js: expected one cache declaration, found {len(matches)}")
    elif cache and matches[0] != cache:
        errors.append(f"static/sw.js: {matches[0]} != VERSION {cache}")

    counts = {"current": 0, "historical": 0, "out-of-scope": 0}
    doc_paths = sorted(
        p for p in root.rglob("*") if p.is_file()
        and p.suffix.lower() in {".md", ".txt", ".rst"}
        and not any(part in {".git", ".venv", "venv", "node_modules", "__pycache__"}
                    for part in p.relative_to(root).parts)
    )
    for path in doc_paths:
        relative = path.relative_to(root).as_posix()
        category = classify_doc(relative)
        if category == "unclassified":
            errors.append(f"{relative}: documentation has no explicit inventory classification")
            continue
        counts[category] += 1
        content = path.read_text(encoding="utf-8", errors="replace")
        if category == "historical" and not has_archive_notice(content):
            errors.append(f"{relative}: historical document lacks archive notice")

    for name in sorted(CURRENT_DOCS):
        path = root / name
        if not path.exists():
            errors.append(f"{name}: required current document is missing")
            continue
        head = "\n".join(path.read_text(encoding="utf-8").splitlines()[:16])
        if release and release not in head:
            errors.append(f"{name}: opening 16 lines omit {release}")
        if cache and cache not in head:
            errors.append(f"{name}: opening 16 lines omit {cache}")

    update_note = (root / "README_UPDATE.md").read_text(encoding="utf-8")
    if release not in update_note or cache not in update_note:
        errors.append("README_UPDATE.md: current release/cache reference is missing")

    return errors, counts, release, cache

if __name__ == "__main__":
    errors, counts, release, cache = run_check()
    print("DOCUMENT INVENTORY: " + ", ".join(f"{k}={v}" for k, v in counts.items()))
    if errors:
        print("\n".join("FAIL " + error for error in errors))
        sys.exit(1)
    print(f"OK release={release} cache={cache}; source, service worker and documentation inventory agree")

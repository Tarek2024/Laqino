import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""Guard the original delivery request page and delivery lifecycle against regressions."""
from pagesrc import page_text
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = page_text("index")

# SHA-256 fingerprints captured from main before the account-orders archive update; delivery_page refreshed after the approved vehicle-type picker (user approval 2026-12-03 13:14).
# These cover the customer-facing delivery form and its original lifecycle maps.
EXPECTED = {
    "delivery_page": "b072623cc97f1c9b39c725539b532873046e8cb46ac537f33b7c541379f26c45",  # أُحدث باعتماد المستخدم 13:14: اختيار نوع المركبة في deliv() (الاستثناء الوحيد المعتمد لخط التوصيل)
    "lifecycle": "16f19b88bdcd9a755c610dd4b8600689312b59b7634e757231e1fc01d27479ef",
}


def extract(start, end, label):
    first = SOURCE.find(start)
    if first < 0 or SOURCE.find(start, first + len(start)) >= 0:
        raise AssertionError(f"{label}: expected exactly one start marker")
    last = SOURCE.find(end, first + len(start))
    if last < 0:
        raise AssertionError(f"{label}: end marker not found")
    return SOURCE[first:last]


def verify(label, value):
    actual = hashlib.sha256(value.encode("utf-8")).hexdigest()
    ok = actual == EXPECTED[label]
    print(("PASS " if ok else "FAIL ") + label)
    if not ok:
        raise AssertionError(
            f"{label} changed: expected {EXPECTED[label]}, got {actual}"
        )


delivery_page = extract("async function deliv(){", "let RK=''", "delivery page")
lifecycle = extract("const STEP=", "const SHP=", "delivery lifecycle")

# The account-orders archive adds DELIVERY_PAST beside the original lifecycle
# maps. It is an archive filter, not a change to delivery stages or progress.
# Remove only that known addition before checking the original main fingerprint.
archive_filter = ",DELIVERY_PAST=['completed','cancelled']"
if lifecycle.count(archive_filter) != 1:
    raise AssertionError("delivery lifecycle: expected the account archive filter exactly once")
lifecycle = lifecycle.replace(archive_filter, "", 1)

verify("delivery_page", delivery_page)
verify("lifecycle", lifecycle)
print("ALL DELIVERY-UNCHANGED CHECKS PASSED")

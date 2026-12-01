import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# Phase 49: regression tests for prescription image count, compression, and quota separation.
from pagesrc import page_text
from pathlib import Path
import rx

root = Path(__file__).resolve().parent.parent
html = page_text("index")
server = (root / "server.py").read_text(encoding="utf-8")
sw = (root / "static" / "sw.js").read_text(encoding="utf-8")
checks = [
    ("server-side prescription cap is five images", rx.MAX_IMAGES == 5),
    ("client preview allows up to five images", "rxChosen.length>=5" in html and "الحد الأقصى 5 صور للطلب الواحد" in html),
    ("client sends at most five images", "if(fs.length>5)throw 'الحد الأقصى 5 صور للطلب الواحد'" in html),
    ("prescription photos are compressed while preserving more detail before upload", "const compressed=await rxShrink(f)" in html and "await imgB64(compressed)" in html),
    ("old prescription images are excluded from generic file quota", "id NOT IN (SELECT file_id FROM prescriptions WHERE file_id IS NOT NULL)" in server and "id NOT IN (SELECT file_id FROM rx_images)" in server),
    ("service worker cache matches VERSION", "cache=" in (root / "VERSION").read_text(encoding="utf-8") and next((line.split("=", 1)[1].strip() for line in (root / "VERSION").read_text(encoding="utf-8").splitlines() if line.startswith("cache=")), "") in sw),
]
for name, passed in checks:
    print(("PASS " if passed else "FAIL ") + name)
assert all(passed for _, passed in checks)

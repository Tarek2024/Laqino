#!/usr/bin/env bash
# عدّاء مجموعة الاختبارات الكاملة — نفس أسلوب CI: كل سكربت في عملية منعزلة بمهلة.
# يستثني الملفات المدرجة في tests-quarantine.txt (قائمة مؤقتة تصغر ولا تكبر، ويُفرض ذلك هنا).
# الاستخدام: bash run_tests.sh — يخرج برمز غير صفري عند أي فشل، فيمنع النشر.
set -uo pipefail
export LAQINO_WA_VERIFY=0
cd "$(dirname "$0")"

# القائمة صارت فارغة؛ الحد صفر: أي استثناء جديد يوقف البوابة.
MAX_QUARANTINED=0

quarantine_file="$(mktemp)"; failures="$(mktemp)"
trap 'rm -f "$quarantine_file" "$failures"' EXIT
tr -d '\r' < tests-quarantine.txt | sed 's/[[:space:]]*$//' > "$quarantine_file"
qcount="$(grep -cE '^test_[^[:space:]]*\.py$' "$quarantine_file" || true)"
if [ "$qcount" -gt "$MAX_QUARANTINED" ]; then
  echo "tests-quarantine.txt كبرت ($qcount > $MAX_QUARANTINED) — القائمة مؤقتة وتصغر فقط؛ أصلح الاختبار بدل استثنائه." >&2
  exit 1
fi

# فحص أولي (11 ديسمبر 2026): ٥٣ ملف فيهم مسار «SKIP playwright not installed» وبيخرجوا بكود صفر.
# من غير الفحص ده، بيئة ناقصة playwright بتطلّع بوابة خضرا وهي متخطية ربع فحوص الواجهة.
# الفحص بيفشل البوابة قبل أي اختبار — الفشل يبان، مش يتخطى.
python3 tool/gate_preflight.py || { echo "البوابة متوقفة: playwright/chromium مش جاهزين." >&2; exit 1; }

total=0; failed=0; quarantined=0
shopt -s nullglob
for f in tests/test_*.py; do
  total=$((total+1))
  if grep -qx "$(basename "$f")" "$quarantine_file" 2>/dev/null; then
    quarantined=$((quarantined+1)); echo "QUARANTINED $f"; continue
  fi
  echo "TEST $f"
  timeout 180s python3 "$f"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    failed=$((failed+1)); printf '%s (exit %s)\\n' "$f" "$rc" | tee -a "$failures"
  fi
done
echo "TOTAL=$total FAILED=$failed QUARANTINED=$quarantined"
if [ "$failed" -ne 0 ]; then
  echo "== الفاشلة =="; cat "$failures"
  exit 1
fi

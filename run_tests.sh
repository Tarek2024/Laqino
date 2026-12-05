#!/usr/bin/env bash
# عدّاء مجموعة الاختبارات الكاملة — نفس أسلوب CI: كل سكربت في عملية منعزلة بمهلة.
# يستثني الملفات المدرجة في tests-quarantine.txt (قائمة مؤقتة تصغر ولا تكبر، ويُفرض ذلك هنا).
# الاستخدام: bash run_tests.sh — يخرج برمز غير صفري عند أي فشل، فيمنع النشر.
# LAQINO_STRICT_SKIP=1: أي اختبار بيتخطّى (SKIP) بيفشل البوابة — ما عدا الاستثناءات المصرّح بها تحت.
set -uo pipefail
export LAQINO_WA_VERIFY=0
cd "$(dirname "$0")"

# القائمة صارت فارغة؛ الحد صفر: أي استثناء جديد يوقف البوابة.
MAX_QUARANTINED=0

quarantine_file="$(mktemp)"; failures="$(mktemp)"
trap 'rm -f "$quarantine_file" "$failures" "$skips" "$allowed_file"' EXIT
tr -d '\r' < tests-quarantine.txt | sed 's/[[:space:]]*$//' > "$quarantine_file"
qcount="$(grep -cE '^test_[^[:space:]]*\.py$' "$quarantine_file" || true)"
if [ "$qcount" -gt "$MAX_QUARANTINED" ]; then
  echo "tests-quarantine.txt كبرت ($qcount > $MAX_QUARANTINED) — القائمة مؤقتة وتصغر فقط؛ أصلح الاختبار بدل استثنائه." >&2
  exit 1
fi

total=0; failed=0; quarantined=0; skipped=0; allowed=0
skips="$(mktemp)"; allowed_file="$(mktemp)"

# الاستثناءات المصرّح بها (موافقة المالك، 2026-12-05): مفيش غير واحد.
# فحص «الرجوع للسيرفر القديم» في test_notifications.py محتاج نسخة server.py من قبل الإشعارات،
# وهي مش موجودة في الريبو ولا في تاريخه (أقدم نسخة بتستورد svc.py اللي اتشال).
# المطابقة بالبادئة: اسم الملف + نص سطر الـ SKIP. أي SKIP تاني = فشل في الوضع الصارم.
ALLOWED_SKIPS=(
  "test_notifications.py:SKIP rollback-with-old-server checks"
)
is_allowed_skip() {
  local key="$1" a
  for a in "${ALLOWED_SKIPS[@]}"; do
    case "$key" in "$a"*) return 0 ;; esac
  done
  return 1
}
shopt -s nullglob
for f in tests/test_*.py; do
  total=$((total+1))
  if grep -qx "$(basename "$f")" "$quarantine_file" 2>/dev/null; then
    quarantined=$((quarantined+1)); echo "QUARANTINED $f"; continue
  fi
  echo "TEST $f"
  # بنسجّل اللي اتخطّى (SKIP) كرقم ظاهر بدل ما يعدّي كأنه نجح من غير ما حد ياخد باله.
  out="$(mktemp)"
  timeout 180s python3 "$f" > "$out" 2>&1
  rc=$?
  cat "$out"
  if grep -q '^SKIP' "$out"; then
    while IFS= read -r skip_line; do
      key="$(basename "$f"):$skip_line"
      if is_allowed_skip "$key"; then
        allowed=$((allowed+1)); printf '%s\n' "$key" >> "$allowed_file"
      else
        skipped=$((skipped+1)); printf '%s\n' "$key" >> "$skips"
      fi
    done < <(grep '^SKIP' "$out")
  fi
  rm -f "$out"
  if [ "$rc" -ne 0 ]; then
    failed=$((failed+1)); printf '%s (exit %s)\\n' "$f" "$rc" | tee -a "$failures"
  fi
done
echo "TOTAL=$total FAILED=$failed QUARANTINED=$quarantined SKIPPED=$skipped ALLOWED_SKIPS=$allowed"
if [ -s "$skips" ]; then echo "== المتخطاة =="; cat "$skips"; fi
if [ -s "$allowed_file" ]; then echo "== متخطاة مسموح بها (استثناء مصرّح به) =="; cat "$allowed_file"; fi
if [ "$skipped" -ne 0 ] && [ "${LAQINO_STRICT_SKIP:-0}" = "1" ]; then
  echo "في اختبارات اتخطّت (SKIPPED=$skipped). مع LAQINO_STRICT_SKIP=1 ده فشل: ثبّت المتصفح أو شيل الاختبار." >&2
  exit 1
fi
if [ "$failed" -ne 0 ]; then
  echo "== الفاشلة =="; cat "$failures"
  exit 1
fi

#!/bin/sh
# نسخة احتياطية متسقة (قاعدة البيانات + الصور) مع فحص سلامة. الاستخدام:  sh deploy/backup.sh [مجلد النسخ]
# تعمل مع Docker وتحفظ ملف laqino-<وقت>.tgz في المجلد المحدد (الافتراضي: الحالي). جدولها يوميًا بـ cron وانسخها خارج السيرفر.
# بدون Docker:  python3 backup_restore.py backup --out /مسار/النسخ --keep 14
set -e
OUT="${1:-.}"; TS=$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"
docker compose exec -T app python backup_restore.py backup --out /tmp/bk --keep 1 >/dev/null
docker compose exec -T app sh -c 'cat "/tmp/bk/$(ls /tmp/bk | grep -E "^laqino-.*[.]tgz$" | tail -1)"' > "$OUT/laqino-$TS.tgz"
tar tzf "$OUT/laqino-$TS.tgz" >/dev/null || { rm -f "$OUT/laqino-$TS.tgz"; echo "فشل التحقق من الأرشيف" >&2; exit 1; }
echo "تم: $OUT/laqino-$TS.tgz"

# تدوير: امسح النسخ الأقدم من ١٤ يوم بعد ما النسخة الجديدة اتكتبت واتأكدنا منها.
# DRY_RUN=1 بيطبع اللي هيتمسح من غير ما يمسح. KEEP_DAYS بيغيّر المدة.
KEEP_DAYS="${KEEP_DAYS:-14}"
HERE="$(cd "$(dirname "$0")" && pwd)"
if command -v python3 >/dev/null 2>&1; then
  if [ "${DRY_RUN:-0}" = "1" ]; then
    python3 "$HERE/../backup_rotate.py" --dir "$OUT" --days "$KEEP_DAYS"
  else
    python3 "$HERE/../backup_rotate.py" --dir "$OUT" --days "$KEEP_DAYS" --apply
  fi
else
  echo "تحذير: python3 مش موجود — التدوير ما اتعملش، النسخ القديمة لسه في $OUT" >&2
fi

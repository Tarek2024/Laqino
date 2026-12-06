#!/usr/bin/env bash
# أمر النشر المعرَّف داخل المستودع (P0). كان CI ينفّذ ssh root@HOST deploy وكلمة deploy
# لم تكن معرّفة في أي مكان؛ الآن محتوى النشر كله هنا قابل للمراجعة والاسترجاع.
# يُستدعى من .github/workflows/deploy.yml هكذا:
#   ssh root@$HOST "bash -s -- $GITHUB_SHA" < deploy/server-deploy.sh
# الخطوات: قفل ← تحقق من الفرع ← تثبيت الكوميت اللي عدّى البوابة ← بوابة الإصدار ← نسخة احتياطية ← بناء وتشغيل
# ← فحص صحة + مسار API حقيقي ← رجوع تلقائي (كود + قاعدة بيانات) عند أي فشل بعد السحب.
set -euo pipefail

# قفل ضد تشغيلين متزامنين (يدوي + CI)؛ مجموعة التزامن في CI تغطي CI وحده.
LOCK="${LAQINO_DEPLOY_LOCK:-/tmp/laqino-deploy.lock}"
exec 9>"$LOCK"
flock -n 9 || { echo "نشر آخر جارٍ بالفعل (القفل: $LOCK)" >&2; exit 1; }

# مكان نسخة التطبيق على السيرفر: يُضبط صراحة بـ LAQINO_APP_DIR أو يُخمَّن من المسارات الشائعة.
APP_DIR="${LAQINO_APP_DIR:-}"
if [ -z "$APP_DIR" ]; then
  for d in "$HOME/Laqino" /root/Laqino /opt/laqino "$HOME/laqino" /srv/laqino; do
    if [ -f "$d/server.py" ]; then APP_DIR="$d"; break; fi
  done
fi
[ -n "$APP_DIR" ] && [ -f "$APP_DIR/server.py" ] || { echo "لم يُعثر على نسخة التطبيق على السيرفر؛ اضبط LAQINO_APP_DIR" >&2; exit 1; }
cd "$APP_DIR"

# لا نشر إلا من الفرع المعتمد: سحب فرع مراجعة منسيّ كان سينشره إلى الإنتاج.
DEPLOY_BRANCH="${LAQINO_DEPLOY_BRANCH:-main}"
BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
[ "$BRANCH" = "$DEPLOY_BRANCH" ] || { echo "السيرفر على الفرع '$BRANCH' وليس '$DEPLOY_BRANCH' — أُوقف النشر؛ راجع نسخة السيرفر يدويًا" >&2; exit 1; }

# تثبيت الكوميت: بننزّل الكوميت اللي عدّى البوابة بالظبط، مش آخر main لحظة التنفيذ.
# الـworkflow بيبعته كأول argument: ssh root@$HOST "bash -s -- $GITHUB_SHA" < deploy/server-deploy.sh
# للتشغيل اليدوي: LAQINO_DEPLOY_SHA=<sha> bash deploy/server-deploy.sh
SHA="${1:-${LAQINO_DEPLOY_SHA:-}}"
[ -n "$SHA" ] || { echo "مفيش رقم كوميت للنشر (argument أو LAQINO_DEPLOY_SHA) — أُوقف النشر. مش بننشر آخر main تلقائيًا." >&2; exit 1; }

PREV="$(git rev-parse HEAD 2>/dev/null || echo none)"
# النسخ الاحتياطي خارج شجرة التطبيق: لا يظهر في git ولا في فحص الإصدار ولا في سياق بناء Docker.
BACKUP_DIR="${LAQINO_BACKUP_DIR:-$(dirname "$APP_DIR")/laqino-backups}"
BACKUP_TGZ=""
PULLED=0
echo "نسخة التطبيق: $APP_DIR (الفرع $BRANCH) — قبل النشر: $PREV"

rollback() {
  [ "$PREV" != none ] || { echo "لا يوجد التزام سابق للرجوع إليه" >&2; return 1; }
  echo "رجوع تلقائي إلى $PREV ..." >&2
  git reset --hard "$PREV"
  # الرجوع بالكود وحده لا يكفي: الهجرات لا ترجع بإعادة التعيين، فيُستعاد أيضًا
  # أرشيف ما قبل النشر (قاعدة البيانات + الرفوعات). الفشل هنا يوجّه للاسترداد اليدوي.
  if [ -n "$BACKUP_TGZ" ] && [ -f "$BACKUP_TGZ" ]; then
    docker compose stop app || true
    if docker compose run --rm --no-deps -T -v "$BACKUP_DIR:/bk:ro" app \
         python backup_restore.py restore --file "/bk/$(basename "$BACKUP_TGZ")" --force; then
      echo "استُعيدت قاعدة البيانات والرفوعات من $(basename "$BACKUP_TGZ")"
    else
      echo "تحذير: فشلت استعادة قاعدة البيانات — الاسترداد اليدوي من $BACKUP_TGZ" >&2
    fi
  else
    echo "لا يوجد أرشيف نسخة احتياطية للاستعادة منه" >&2
  fi
  docker compose up -d --build
}

on_error() {
  ec=$?
  trap - ERR
  echo "فشل النشر (رمز $ec)." >&2
  # الرجوع عند أي فشل بعد السحب، لا عند فشل فحص الصحة فقط: شجرة العمل على الالتزام
  # الجديد بينما الحاوية على القديم حالة غير متسقة تُفسد مرساة الرجوع اللاحقة.
  if [ "$PULLED" = 1 ]; then
    rollback || echo "الرجوع التلقائي فشل — تدخّل يدوي مطلوب. النسخة الاحتياطية: ${BACKUP_TGZ:-لم تُؤخذ}" >&2
  fi
  exit "$ec"
}
trap on_error ERR

git fetch --prune origin "+refs/heads/$DEPLOY_BRANCH:refs/remotes/origin/$DEPLOY_BRANCH"
TARGET="$(git rev-parse --verify --quiet "$SHA^{commit}" || true)"
[ -n "$TARGET" ] || { echo "الكوميت '$SHA' مش موجود بعد الـfetch — أُوقف النشر" >&2; exit 1; }
git merge-base --is-ancestor "$TARGET" "origin/$DEPLOY_BRANCH" || { echo "الكوميت $TARGET مش من سلالة origin/$DEPLOY_BRANCH — أُوقف النشر" >&2; exit 1; }
# reset --hard بيمسح في صمت أي كوميت محلي على السيرفر (هوت فيكس)، وgit pull --ff-only كان بيرفض.
# بنحذّر بالكوميتات اللي هتتمسح قبل التنفيذ؛ الرجوع التلقائي مش بيتأثر: PREV بيفضل موجود في الريبو
# بعد الـreset (reset مابيمسحش الأوبجكتس)، فـrollback بيعمل reset --hard "$PREV" عادي.
if [ "$PREV" != none ] && ! git merge-base --is-ancestor "$PREV" "$TARGET" 2>/dev/null; then
  echo "تحذير: على السيرفر كوميتات محلية مش على origin/$DEPLOY_BRANCH — الـreset إلى $TARGET هيمسحها:" >&2
  git log --oneline "$TARGET..$PREV" >&2 || true
fi
git reset --hard "$TARGET"
PULLED=1
python3 release_check.py

# تنبيه فقط (لا يوقف النشر): التحقق من رقم الهاتف عبر واتساب مطلوب في الإنتاج.
# الافتراضي في الكود صار 1 (قرار المالك #1)؛ التنبيه فقط لو ضُبط صراحةً على 0 في .env.
if grep -qsE '^LAQINO_WA_VERIFY=0' "$APP_DIR/.env"; then
  echo "تنبيه: LAQINO_WA_VERIFY=0 في .env — التسجيل يعمل بدون تحقق واتساب. احذف السطر أو اجعله 1 في الإنتاج." >&2
fi

# تنبيه فقط (لا يوقف النشر): LAQINO_VAPID_SUBJECT يجب أن يكون عنوان mailto: الرسمي الصحيح في الإنتاج.
# غيابه يعني استخدام العنوان الافتراضي الوهمي، وبعض الخدمات (Apple) ترفض Web Push معه. لا عنوان داخل الكود.
if ! grep -qsE '^LAQINO_VAPID_SUBJECT=mailto:[^ @]+@[^ @]+\.[^ @]+' "$APP_DIR/.env" || grep -qsE '^LAQINO_VAPID_SUBJECT=mailto:[^@]*@example\.' "$APP_DIR/.env"; then
  echo "تنبيه: LAQINO_VAPID_SUBJECT غير مضبوط (أو افتراضي) في .env — اضبطه على البريد الرسمي بصيغة mailto:name@domain قبل الاعتماد على Web Push." >&2
fi

# نقطة رجوع: نسخة احتياطية متسقة قبل أي تغيير. فشلها يوقف النشر (النشر بلا نسخة رجوع ممنوع).
mkdir -p "$BACKUP_DIR"
sh deploy/backup.sh "$BACKUP_DIR"
BACKUP_TGZ="$BACKUP_DIR/$(ls -t "$BACKUP_DIR" | grep -E '^laqino-.*\.tgz$' | head -1)"
[ -n "$BACKUP_TGZ" ] && [ -f "$BACKUP_TGZ" ] || { echo "لم يُعثر على أرشيف النسخة الاحتياطية في $BACKUP_DIR" >&2; exit 1; }

docker compose up -d --build

HEALTH_TRIES="${LAQINO_HEALTH_TRIES:-75}"  # 75×2s = 150s: أول إقلاع بعد هجرة على قاعدة كبيرة قد يبطئ
ok=0
for i in $(seq 1 "$HEALTH_TRIES"); do
  if docker compose exec -T app python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:8000/healthz',timeout=5)" >/dev/null 2>&1; then ok=1; break; fi
  sleep 2
done
# healthz وحده لا يثبت أن الـ API يخدم الطلبات؛ مسار حقيقي بعده.
if [ "$ok" = 1 ]; then
  docker compose exec -T app python -c "import json,urllib.request;d=json.load(urllib.request.urlopen('http://127.0.0.1:8000/api/features',timeout=5));assert isinstance(d,dict)" >/dev/null 2>&1 || ok=0
fi

if [ "$ok" != 1 ]; then
  echo "فشل فحص الصحة بعد النشر." >&2
  rollback || echo "الرجوع التلقائي فشل — تدخّل يدوي مطلوب." >&2
  exit 1
fi

# إطلاق «دايرة لاقينو» بعد نجاح تشغيل النسخة وفحص الصحة، مع الاحتفاظ بإمكانية
# الرجوع إلى النسخة الاحتياطية السابقة إذا تعذر تثبيت الإعداد.
echo "تفعيل دايرة لاقينو في قاعدة بيانات الإنتاج..."
docker compose exec -T app python -c "import os,sqlite3; p=os.environ.get('LAQINO_DB','/data/laqino.db'); c=sqlite3.connect(p); c.execute(\"INSERT INTO settings(key,value) VALUES('community_enabled','1') ON CONFLICT(key) DO UPDATE SET value='1'\"); c.commit(); v=c.execute(\"SELECT value FROM settings WHERE key='community_enabled'\").fetchone()[0]; c.close(); assert str(v).lower() in ('1','true'); print('community_enabled='+str(v))"
docker compose exec -T app python -c "import json,urllib.request; d=json.load(urllib.request.urlopen('http://127.0.0.1:8000/api/community/status',timeout=5)); assert d.get('enabled') is True; print('Community status: enabled')"

trap - ERR
echo "تم النشر بنجاح: $(git rev-parse --short HEAD)"

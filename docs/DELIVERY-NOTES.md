# ملاحظات حزمة التسليم

الغرض: ماذا تحتوي الحزمة، وكيف تُستخرج وتُشغَّل الاختبارات، ولماذا لا تحتاج صلاحية تنفيذ.

## المحتوى
- مجلد واحد `Laqino-Latest`: شجرة العمل + `.git` (الفرع `main`، ومراجع `origin/*` لأرشيف الفروع، والوسوم).
- لا نسخة ثانية من الكود في نفس الأرشيف، ولا `__pycache__` ولا `*.pyc`، ولا `*.db`، ولا `.env`، ولا مفاتيح توقيع.

## الصلاحيات
- المجلدات 0755 والملفات 0644.
- استثناء مقصود: `run_tests.sh` و`deploy/server-deploy.sh` بصلاحية 0755.
- git يسجّل هذين الملفين بالوضع 100755، والحزمة تحفظ الصلاحية في خصائص الملف. بعض أدوات الفك على ويندوز تُسقطها لأن أنظمة ملفات ويندوز لا تحفظ صلاحيات يونكس؛ ولهذا تظهر أحيانًا كملفين متغيّرين في `git status` بعد الفك.

## التشغيل
- الصلاحية غير مطلوبة لأي مسار آلي:
  - `.github/workflows/deploy.yml` يستدعي `bash run_tests.sh`.
  - النشر يمرّر `deploy/server-deploy.sh` عبر `ssh ... "bash -s" < deploy/server-deploy.sh`.
  - `deploy/preflight_update.sh` يُستدعى بـ `sh`.
  - `android/tools/build_aab.sh` يُستدعى بـ `sh`.
- على لينكس/ماك: `bash run_tests.sh` من جذر المستودع. ولإعادة +x إن أردت `./run_tests.sh`: `chmod +x run_tests.sh deploy/server-deploy.sh`.
- على ويندوز: شغّل `bash run_tests.sh` من Git Bash، واضبط `git config core.fileMode false` حتى يتوقف git عن إظهار الملفين كمتغيّرين بسبب الصلاحية.
- ملاحظة: `git update-index --chmod=+x` لا ينظّف الحالة إن كان الفهرس أصلًا 100755؛ الأنسب `chmod +x` أو `core.fileMode false`.

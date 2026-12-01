# التطوير والاختبار والبناء والنشر
## تشغيل محلي
```bash
pip install -r requirements.txt          # cryptography فقط
LAQINO_WA_VERIFY=0 LAQINO_ADMIN_PHONE=01000000000 LAQINO_ADMIN_PASSWORD='كلمة-قوية-طويلة-1' python3 server.py   # http://127.0.0.1:8000
```
## الاختبارات
- `pip install -r requirements-dev.txt && playwright install chromium` (اختبارات المتصفح) و Node 20 للاختبارات، وNode 22 أو أحدث لأدوات Android/Capacitor 8.
- `bash run_tests.sh` يشغّل كل `tests/test_*` معزولة بمهلة، ويضبط `LAQINO_WA_VERIFY=0`. القائمة المؤجلة `tests-quarantine.txt` تصغر فقط.
- اختبار واحد (من جذر المستودع): `LAQINO_WA_VERIFY=0 python3 tests/test_xxx.py`. كل اختبار يضيف الجذر إلى `sys.path` ويجعله مجلد العمل بنفسه. كل اختبار سكربت مستقل (يشغّل خادمًا مؤقتًا بقاعدة مؤقتة). الاختبارات الثقيلة قد تتعثر تحت التشغيل المتوازي؛ أعد تشغيلها منفردة.
- فحص الإصدار والتوثيق: `python3 check_versions.py` و`python3 release_check.py`.
## الواجهة
تعديل الصفحات في `static/*.html` و`static/js/*.js`. عند تغيير أي ملف في `SHELL` ارفع رقم الكاش في `VERSION` و`static/sw.js` ووثائق الإصدار معًا (`check_versions.py` يفرض الاتساق).
## Android
`android/README_ANDROID.md`. البناء يتم في GitHub Actions (`android-release-aab.yml`)، معرّف الحزمة `com.tarekmarket.app`. لا مفاتيح ولا `google-services.json` في المستودع.
## النشر
`DEPLOY.md` و`deploy/server-deploy.sh` (قفل، فرع main فقط، نسخة احتياطية DB+uploads، فحص صحة، رجوع تلقائي). النشر الأول والإنتاج بإشراف المالك.

نسخة التوحيد الحالية تُنظَّم محليًا على main فقط وفق تصحيح المالك 2026-11-30. التطوير الوظيفي الذي يقوم به المالك لاحقًا يكون في فرع مستقل. push إلى main يظل يشغّل deploy؛ لم يُنفَّذ push أو تعديل workflows.

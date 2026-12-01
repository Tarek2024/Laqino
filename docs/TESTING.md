# الاختبارات
## التشغيل
- الكل: `bash run_tests.sh` (كل ملف في عملية مستقلة، يضبط `LAQINO_WA_VERIFY=0`، يفشل عند أي فشل غير مستثنى).
- ملف واحد: `LAQINO_WA_VERIFY=0 python3 tests/test_xxx.py` من جذر المستودع.
- بوابة سريعة للتجهيز: `sh deploy/preflight_update.sh` (قراءة وقواعد مؤقتة فقط).
- المتطلبات: `pip install -r requirements-dev.txt` ثم `python -m playwright install --with-deps chromium` لاختبارات المتصفح.
## البنية
- `tests/`: كل `test_*.py` (200) + `testutil.py` و`imgutil.py` و`phase16_imgutil.py`. كل ملف يضع جذر المشروع على `sys.path` ويجعله مجلد العمل.
- في الجذر: `test_*.js` (عُدّة node للواجهة) و`pagesrc.py/js`.
- `tests-quarantine.txt`: قائمة مؤقتة تصغر ولا تكبر (الحد 2 في `run_tests.sh`). بعد مراجعة التسليم (2026-11-30) كانت فيها 3 اختبارات فاشلة فعليًا (تحديث الحالة أدناه): `test_phase4_chat` (خطأ CSP unsafe-eval من `wait_for_function` في الاختبار)، `test_phase91_market_ui`، `test_phase32_souq_card_opens`. المهلة 2026-12-14.
## المناطق (من أسماء الملفات؛ تصنيف تقريبي)
- مصادقة وصلاحيات: `test_phase44_auth_separation`، `test_registration_account_recovery`، `test_whatsapp_verify*`.
- روشتات وصيدليات: `test_phase47_*`، `test_phase59_*`، `test_phase62_*`، `test_step4_rx_browser`.
- محلات ومنتجات وطلبات: `test_phase68..69`، `test_phase84..87`، `test_phase95/96`.
- توصيل ومندوب: `test_phase9_medical_delivery`، `test_phase16_*`، `test_phase38_courier_profile`، `test_phase69_shop_delivery`.
- إشعارات: `test_phase8_fcm`، `test_phase90_fcm`، `test_phase30_push_resume`.
- واجهة/متصفح: ملفات `*_ui`/`*_browser`/`*_harness`.
- إصدار وتجهيز: `test_phase9_release_smoke`، `test_version_consistency`، `test_docker_modules`، `check_versions.py`، `release_check.py`.
## حدود معروفة
- تشغيل متوازٍ ثقيل يُفشل بشكل متقطع اختبارات متصفح (مثل `phase83_shop_identity`، `phase1_search`، `phase30_fts_search`، `phase59_rx_hide_leaks`)؛ تنجح عند تشغيلها منفردة. السبب في `phase83_shop_identity` خطأ CSP من `wait_for_function` وليس من الكود.
- لا اختبار بناء أندرويد ضمن المجموعة؛ البناء في workflows `android-*.yml` وموثق في `docs/ANDROID.md`.
- الاختبارات تستعمل قواعد مؤقتة فقط؛ لا تلمس الإنتاج.

## مراجعة الأساسيات 2026-11-30
- phase4_chat: فشل بنفس unsafe-eval على الأصل 685a0bb والحالي. استُبدلت انتظار hash بانتظار URL مكافئ، بلا تعديل CSP أو التطبيق. خرج من الحجر بعد نجاحه.
- phase83_shop_identity: نفس مشكلة wait_for_function المتقطعة؛ استُبدلت بانتظارات locator/expect تفحص نفس العدد والنص. لم يُضف للحجر.
- phase91_market_ui: الأصل نفسه يفشل مبكرًا في تأكيد local-services. الحالي قد يصل لتأكيد pushedTab الذي أبطلته تعديلات history السابقة؛ حُدث هذا التأكيد للتنفيذ الحالي، وبقي فشل local-services القديم ظاهرًا. لم يُغيَّر سلوك التطبيق لإرضائه.
- phase32_souq_card_opens: نفس مهلة tap في الأصل والحالي. وسم الصور موجود لكن مسار البحث/الرسم يحتاج مراجعة اختبار أعمق؛ لم نحذف التأكيد ولم نغير الكود. يبقى معزولًا.
الحد الحالي للحجر 2 لا 3. الأرقام القديمة أعلاه سجل الحالة السابقة؛ راجع التقرير النهائي لأحدث نتيجة.

آخر تحقق: 198/198 سكربت نشط نجح، منها 19 أُعيدت منفردة بعد تعثرات التوازي. 200 سكربت إجمالي، اثنان معزولان معلنان. لا يشمل ذلك build release أو اختبارات إنتاج.

## تحديث إغلاق الحجر 2026-11-30
phase91: تصحيح string assertions التي كانت تطلب backslash حرفيًا بدل علامات اقتباس HTML، وتجهيز home-sections عبر admin API في قاعدة الاختبار الجديدة قبل رحلة المتصفح. تأكيد Back/history الحالي باقٍ. phase32: commit الأصلي 1bf26aa أزال badges من metadata عمدًا، لذلك selector القديم غير صالح؛ اختيار الكارت بالعنوان المعروف بدل وسم عدد الصور، مع إبقاء 3 صور في API وثلاث thumbnails وتبديل الصورة وأزرار الكارت والتنقل. كلاهما نجح مرتين منفردًا. لا تعديل للتطبيق. قائمة الحجر الآن فارغة والحد صفر؛ الأرقام السابقة سجل تاريخي.

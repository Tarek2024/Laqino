# سجل مراحل الهيكلة (بنتائج الاختبارات الفعلية)
كل مرحلة: نقطة رجوع (tag) قبلها، بلا تغيير سلوك، بوابة كاملة بعدها (`/tmp` runner: كل ملف في عملية، `LAQINO_WA_VERIFY=0`، الملفات الفاشلة بحمل متوازٍ تُعاد منفردة).
| # | المرحلة | الملفات | السبب | نقطة الرجوع | النتيجة |
|---|---|---|---|---|---|
| 1 | اختبارات → `tests/` | 200 اختبار py + testutil/imgutil/phase16_imgutil؛ تعديل run_tests.sh وworkflows وDockerignore | فصل الاختبارات عن كود التشغيل | commit قبل `ed8c703` | 188/188 (6 flakes ثقل حمل نجحت منفردة) |
| 2 | تحذير VAPID | deploy/server-deploy.sh، release_check.py، ENVIRONMENT، DEPLOY، env.example | منع بقاء القيمة الوهمية في الإنتاج | tag `stable-before-stage-vapid` | release_check وcheck_versions OK |
| 3 | `fcm.py` → `domains/fcm.py` + shim | fcm.py (shim)، release_check (مسار القراءة) | نمط domains/ بحماية توافق (`sys.modules` يحفظ نفس الكائن) | `stable-before-stage-domains-pilot` | 188/188 (16 flakes منفردة نجحت) |
| 4 | `overview`, `lsocial`, `gsearch` → `domains/` + shims | 3 ملفات | نفسه | `stable-before-stage-domains-2` | 188/188 (19 flakes: 18 نجحت منفردة؛ `phase83_shop_identity` متقطع بنفس النسق على النسخة الأساسية) |
| 5 | تكرار D1 | `_b64u` في domains/fcm.py ← core/helpers | نسخة مطابقة حرفيًا | `stable-before-stage-dedup` | اختبارات fcm ناجحة |
| 6 | تكرار D2–D4 | `_int`(clamp) في exchange/products، `_int`(strict) في product_orders/shop_delivery، `_phone_in` في rx/svc ← core/helpers | مطابقة AST ولا اختبار يشير للأسماء القديمة | `stable-before-stage-dedup-2` | 188/188 (9 flakes منفردة نجحت) |
| 7 | إخراج 9 اختبارات من الاستثناء | tests-quarantine.txt، run_tests.sh (الحد 3) | نجحت مرتين متتاليتين؛ تشمل دورات المحلات والمنتجات | `stable-before-quarantine-shrink` | 9/9 نجاح مرتين؛ بقي 3 فاشلة فعليًا (مسجّلة في TESTING.md) |
| 8 | إصلاح مسارات | deploy/preflight_update.sh، DEPLOY.md | أشارا لمسارات الجذر القديمة بعد النقل (كانت مكسورة) | — | `sh deploy/preflight_update.sh` يمر |
## لم يُنفَّذ عمدًا
`_rm` (D5، متوسط)، نقل account/market/bulk_import، تقسيم server.py وindex.html، سلة الصيدلية المشتركة.

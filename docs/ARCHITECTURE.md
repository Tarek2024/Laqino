# هيكل المشروع والمعمارية

لاقينو تطبيق ويب (PWA) + غلاف Android (Capacitor) فوق **خادم Python واحد بلا إطار** (stdlib + `cryptography` فقط) وقاعدة SQLite واحدة.

## الخريطة حسب المسؤولية
| المسؤولية | الملفات | ملاحظات |
|---|---|---|
| نقطة الدخول والمصادقة والحسابات والجلسات والتحقق عبر واتساب والإدارة العامة | `server.py` | يحتوي SCHEMA والهجرات في `init()` ومسارات `/api/...` الأساسية |
| أدوات مشتركة (أخطاء `E`، تجزئة كلمات المرور، صور، توحيد عربي، واتساب) | `core/helpers.py` | يستوردها `server.py` |
| الحدود/المحافظات/ميزات التطبيق | `domains/regions.py`, `domains/features.py` | بداية فصل `server.py` إلى نطاقات |
| الإشعارات والتنبيهات | `notif.py`, `fcm.py` (أندرويد) | الدفع عبر Web Push في `server.py` |
| الصيدليات والروشتات والتسعير والمطالبات | `rx.py`, `products.py`, `product_orders.py`, `exchange.py` (سوق الصيدليات), `gsearch.py` (البحث الشامل) |
| التوصيل والمناديب والمحفظة | `provider_delivery.py` (دليفري الصيدليات), `shop_delivery.py`, `shop_delivery_stats.py`, جداول `couriers`/`delivery_orders`/`wallet_*` داخل `server.py` |
| المحلات والمطاعم | `shops.py`, `shop_bulk_import.py` |
| الأطباء والمعامل | جداول `doctors`/`labs`/`specialties` في `server.py`, استيراد Excel في `bulk_import.py` |
| الخدمات المحلية | `svc.py` |
| السوق (الإعلانات) والمحادثات والتواصل | `market.py`, `market_seed.py`, `chat.py`, `lsocial.py` |
| الإدارة العامة | `overview.py` + مسارات `/api/admin/...` في `server.py` وصفحتا `static/admin.html` |
| حذف الحساب (Google Play) | `account.py` |
| الواجهة الأمامية | `static/` (صفحات HTML + `static/js/*.js` + CSS + `sw.js` + `manifest.webmanifest`) |
| Android | `android/` (إعداد Capacitor، `tools/` أدوات البناء والفحص، `resources/` الأيقونة) |
| النشر | `Dockerfile`, `docker-compose.yml`, `deploy/` , `.github/workflows/` |
| الاختبارات | `tests/test_*.py` (+ مساعدات `tests/testutil.py` و`tests/imgutil.py`) ومشغّلات JS في الجذر (`test_*.js` + `pagesrc.*`) + `run_tests.sh` + `tests-quarantine.txt` |
| فحوص الإصدار | `release_check.py`, `check_versions.py` |

## نمط الوحدات
كل وحدة مستقلة تعرّف `handle(h, c, u, method, path, q)` وتعيد `True` إن عالجت الطلب. `server.py` يمرّر الطلب عليها بالترتيب (الترتيب مهم: `product_orders` قبل `products`). الوحدات لا تستورد `server.py` (تفادي الدوران).

## الواجهة الأمامية
الصفحات تحمّل سكربتاتها من `static/js/` وتتحكم `static/sw.js` في الكاش (`SHELL` + رقم الكاش `laqino-vNN` المطابق لـ`VERSION`). التنقل والرجوع: `static/shell.js` (حالة `{lq:1}`) وورقة المنطقة (`{lq:2}`).

## تحديث التنظيم الأساسي 2026-11-30
التنفيذ القانوني لـaccount وbulk_import داخل `domains/account.py` و`domains/bulk_import.py`، بجانب fcm/overview/lsocial/gsearch. الملفات الجذرية shims تعيد نفس كائن الوحدة، لذلك تبقى imports وحقن callbacks والـmonkeypatch كما كانت. لا تقرأ هذه الوحدات موارد نسبةً إلى __file__، وDocker ينسخ domains كاملًا.
الـbackend ما زال خادمًا واحدًا، والـfrontend كما هو في static/ مع السكربتات المنفصلة الموجودة سابقًا. لا تقسيم جديد لـserver.py أو index.html.
المطاعم حاليًا نوع `restaurants` داخل shops.SEED وتشترك في دورة المحلات، وليست دورة مستقلة قائمة بذاتها. دورة الصيدلية منفصلة، والسلة المشتركة مؤجلة. لم تُنشأ دورة مطاعم جديدة ولم يتغير مسار أي طلب. فصل المطاعم الكامل قرار وظيفي لاحق، لا ادعاء بأنه تحقق بتنظيم الملفات.

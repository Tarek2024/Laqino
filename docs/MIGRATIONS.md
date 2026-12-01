# تحديثات قاعدة البيانات (Migrations)
**لا يوجد نظام هجرات مرقّم.** المخطط يُنشأ ويُرقّى داخل الكود عند كل إقلاع (`init()` في `server.py` ثم `install()` في كل وحدة)، وكل خطوة idempotent. `PRAGMA user_version` = 0 (تحقق منه على قاعدة جديدة، `docs/audit/SCHEMA-REAL.txt`).
## الترتيب
1. `init()` يبدأ بـ`auto_backup()` (نسخة احتياطية قبل أي تغيير).
2. `CREATE TABLE/INDEX IF NOT EXISTS` من `SCHEMA` ثم `ALTER TABLE ... ADD COLUMN` داخل `try` (يتجاهل "عمود موجود").
3. وحدات تُركّب جداولها وtriggers عند الإقلاع: notif، exchange، products، product_orders، rx، svc، chat، shops، fcm، account.
## الخطوات الموجودة (من الكود، 2026-11-30)
- إضافات أعمدة: نحو 50 موضعًا. في `server.py` أسطر 264-355 (couriers.avatar_file_id، delivery_orders.request_key/fare_status/offer_fee/dropoff_lng، labs.photo_file_id، categories.description/icon/display_mode، regions.lng، region_fees.max_fee، prescriptions.kind، providers.lat/lng/distribution_enabled، listings.featured_until/anonymous، **phone_verifications.salt**)، و`account.py:21` (users.deleted_at)، و`chat.py:59-65`، و`shops.py:99-101`، و`svc.py:153-156`، و`rx.py:74`، و`provider_delivery.py:32`.
- إعادة بناء جدول (نسخ ثم استبدال): `market.py:95-102` (`listings_new` ← `listings`، مع عدّ الصفوف قبل الحذف) و`svc.py:138` (`service_requests_new`).
- تحديث بيانات واحد: `UPDATE phone_verifications SET expires=0 WHERE salt IS NULL` (`server.py:282`): ينهي أكواد التحقق النصية القديمة فورًا. كلمات المرور القديمة غير متأثرة (PBKDF2 بملح في `users.salt`).
- triggers الإشعارات تُحذف وتُنشأ من جديد عند كل إقلاع (`ntf_*`).
## قواعد
1. إضافة فقط. لا حذف أعمدة ولا تغيير نوع.
2. كل تغيير يُجرَّب على نسخة (`docs/audit/migration-proof/`، `docs/audit/DATA-SAFETY.md`).
3. نسخة احتياطية قبل النشر: `sh deploy/backup.sh`.
## نواقص (للمراجعة)
- لا سجل لإصدار المخطط (user_version) ولا ملفات ترقية منفصلة؛ اكتشاف المكرر/المفقود يدوي. مقترح مرحلة لاحقة: جدول `schema_migrations` بلا تغيير سلوكي (في `RESTRUCTURE-PLAN.md`).
- عدد الجداول: 81 جدول تطبيق و4 جداول FTS داخلية؛ صُحح DATABASE.md.

## بدائل user_version=0 (مقترح فقط، لم يُنفّذ)
- إبقاء الترقية الحالية idempotent مع فحص schema وفحص النسخ الاحتياطي. الأقل تغييرًا الآن، لكنه لا يسجل أي ترقية نُفذت ومتى.
- `PRAGMA user_version`: عدد صحيح تديره ترقية متسلسلة داخل transaction. بسيط، لكنه لا يحفظ اسم الترقية أو checksum أو وقتها، ولا يكفي وضع رقم بدل 0 دون التحقق من كل مخطط سابق.
- `schema_migrations(version, name, checksum, applied_at)`: سجل قابل للتدقيق، لكنه يحتاج خطة baseline للقواعد الموجودة وسياسة فشل/استئناف وعدم تعديل ملفات ترقية مطبقة.
التوصية اللاحقة: سجل migrations مرقّم بعد جرد schema الموجود، مع إبقاء التغييرات additive وتجربة نسخ ممثلة وrollback بالاستعادة. لا تغيير لرقم user_version أو لقاعدة إنتاج في هذه المرحلة. جُرّب تكرار init على قاعدة محلية ثم backup إلى نسخة وإعادة init، وفُحص integrity/foreign keys دون بيانات مستخدمين حقيقية.

# سلامة بيانات الإنتاج: إثبات (2026-11-30)

مقارنة baseline 685a0bb مع main (كل الملفات غير الاختبارات):

1. **مسار القاعدة والرفوعات:** لا تغيير. `LAQINO_DB` و`LAQINO_UPLOADS` يُقرآن من البيئة كما كانا؛ الـDockerfile يحتفظ بـ`LAQINO_DB=/data/laqino.db LAQINO_UPLOADS=/data/uploads` و`VOLUME /data`؛ `docker-compose.yml` لم يتغير. تغيّر Dockerfile فقط: تثبيت المتطلبات من requirements.txt ونسخ مجلدي core/domains (شيفرة).
2. **كل تغييرات المخطط في الشيفرة (غير الاختبارات):** سطر واحد فقط: `ALTER TABLE phone_verifications ADD COLUMN salt TEXT` (إضافة عمود فارغ القيمة، لا يمس البيانات). لا DROP ولا DELETE ولا إعادة إنشاء جداول ولا VACUUM. الفهرس `ix_listings_owner_id` موجود في baseline أيضًا.
3. **الكتابات الجديدة على بيانات:** `UPDATE phone_verifications SET expires=0 WHERE salt IS NULL` (تنتهي صلاحية أكواد تحقق واتساب المعلّقة القديمة عند أول تشغيل؛ بيانات مؤقتة وليست حسابات)، وصف `audit_log` جديد لعمليات الأدمن، وتحديث `attempts`.
4. **الرفوعات:** لا تغيير في مسارات أو أسماء الملفات.
5. **deploy/server-deploy.sh:** يوقف النشر إن لم يكن السيرفر على `main`، ويأخذ نسخة احتياطية (قاعدة + uploads عبر backup_restore.py) قبل أي بناء ويوقف النشر إن فشلت، ثم عند أي فشل بعد السحب يرجع الكود ويستعيد النسخة (قاعدة + رفوعات) تلقائيًا.

## إثبات على بيانات موجودة (docs/audit/migration-proof)
- قاعدة بُنيت بكود baseline (85 جدولًا): 4 حسابات حقيقية عبر API + صفوف في providers وshops وshop_items وdelivery_orders وprescriptions وnotifications وchat وlistings وcouriers وwallet_entries وproduct_orders وfiles وdoctors وlabs وservice_providers وغيرها (3 لكل جدول) + 3 ملفات رفع.
- شُغّل كود main على **نسخة** منها (الأصل لم يُلمس): 
  - لا جداول مفقودة ولا جديدة؛ كل الجداول بنفس العدد والمحتوى (hash)، عدا `sessions` (جلسات الدخول الجديدة).
  - العمود الوحيد المضاف: `phone_verifications.salt`.
  - كل الحسابات القديمة دخلت بكلمات مرورها؛ `/api/me` والإشعارات وطلباتي والـfeatures ولوحة الأدمن والمستخدمون والمناطق وhealthz كلها 200.
  - ملفات الرفع بنفس الـhash (لم يتغير شيء). `PRAGMA integrity_check` = ok.
  - دورة نسخ احتياطي ثم استعادة بـbackup_restore.py: كل الجداول والملفات متطابقة.
- قيد: البيانات المُولَّدة اصطناعية بحجم صغير؛ ولا يغني عن التجربة على نسخة من القاعدة الحقيقية.

## بنود المالك قبل النشر
1. خذ نسخة احتياطية قابلة للاستعادة من القاعدة الحقيقية ومجلد uploads (`sh deploy/backup.sh <dir>`) وانسخها خارج السيرفر، وجرّب فتحها.
2. شغّل main على **نسخة** من القاعدة الحقيقية (docs/audit/migration-proof/verify.py نموذج) وتأكد من الدخول والطلبات قبل النشر.
3. لا تغيّر LAQINO_DB ولا مسار uploads في .env.

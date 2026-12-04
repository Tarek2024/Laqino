-- صورة الصيدلية (لوجو/غلاف): إضافة فقط، nullable، بدون تغيير أي عمود موجود.
-- لا يُشغَّل يدويًا: init() في server.py بيعمل نفس الـALTER تلقائيًا (idempotent) عند تشغيل التطبيق.
ALTER TABLE providers ADD COLUMN logo_file_id INTEGER;
ALTER TABLE providers ADD COLUMN cover_file_id INTEGER;
-- تراجع (SQLite >= 3.35): ALTER TABLE providers DROP COLUMN logo_file_id; ALTER TABLE providers DROP COLUMN cover_file_id;
-- أو ببساطة تجاهل العمودين (الكود القديم ما بيقراهمش).

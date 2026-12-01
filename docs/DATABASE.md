# قاعدة البيانات والهجرات
SQLite واحدة (`LAQINO_DB`). المخطط في `SCHEMA` داخل `server.py` ويُنفَّذ في `init()` عند كل إقلاع بـ`CREATE TABLE/INDEX IF NOT EXISTS`، وتُضاف الأعمدة الجديدة بـ`ALTER TABLE ... ADD COLUMN` داخل `init()` (وحدات مثل `account.ensure_column`). **قاعدة الهجرة: إضافة فقط؛ لا DROP ولا حذف بيانات.** لا يوجد رقم إصدار مخطط؛ كل خطوة idempotent.

## الجداول (81 جدول تطبيق، منها جدول FTS الافتراضي، و4 جداول FTS داخلية إضافية)
- **مستخدمون وجلسات:** users, sessions, password_resets, phone_verifications (عمود salt مضاف في main), throttle, settings, audit_log
- **مناطق:** regions, region_fees, region_neighbors
- **سوق:** categories, category_fields, listings, listing_images, listing_favorites, listing_reports, market_files, exchange_deals/images/reports, home_campaigns
- **صيدليات وروشتات:** providers, prescriptions, prescription_access/responses, rx_* (claims, items, offers, quotes, images, completed, seen, search_links…), medicine_inquiries, inquiry_responses, product_offers, product_orders, product_images, provider_stock, medical_delivery_links
- **توصيل ومحفظة:** couriers, courier_documents, delivery_orders, order_events, order_offers, shop_delivery_links, wallet_entries, wallet_adjustments, topup_requests
- **محلات:** shop_types, shop_categories, shops, shop_items, shop_item_options, shop_item_images
- **أطباء ومعامل وخدمات:** doctors, labs, specialties, service_providers, service_types, service_requests (+events, images, invites, quotes), service_ratings, service_rating_reports, ratings
- **محادثات وإشعارات:** chat_threads, chat_messages, chat_reports, notifications, push_subs, push_keys, fcm_tokens
- **ملفات:** files

## قبل أي هجرة جديدة
1. إضافة فقط. 2. اختبار على نسخة (انظر `docs/audit/migration-proof/` و`docs/audit/DATA-SAFETY.md`). 3. نسخة احتياطية: `sh deploy/backup.sh`.

فحص نسخة تجريبية 2026-11-30: 142 مفتاحًا أجنبيًا و69 فهرسًا. الجداول الداخلية الأربعة تخص listings_fts ولا تمثل أربعة نطاقات عمل إضافية. التفاصيل: `docs/audit/SCHEMA-REAL.txt`.

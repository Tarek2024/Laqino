# بذرة QA محلية (قاعدة فاضية)

`tool/seed_qa.py` بيبني قاعدة محلية فاضية كاملة: منطقة 13 مفعّلة، 3 محلات معتمدة
بأصناف وأسعار (واحد مقفول)، صيدلية معتمدة بمخزون، إعلانين في السوق، عميل عنده طلب
مفتوح + مكتمل وسلة 135 (35 صنف محل + 100 رد روشتة)، وحسابين لعزل الإشعارات.

    LAQINO_DB=/tmp/laqino-qa.db LAQINO_UPLOADS=/tmp/laqino-qa-uploads python3 tool/seed_qa.py
    LAQINO_DB=/tmp/laqino-qa.db LAQINO_UPLOADS=/tmp/laqino-qa-uploads PORT=8123 python3 server.py
    flutter run --dart-define=API_BASE=http://127.0.0.1:8123

كلمة السر لكل الحسابات `QaPass#2026` (المدير `QaAdmin#2026`). ممنوع استخدام أي نسخة
من قاعدة الإنتاج أو staging: البذرة بتتبني من الصفر كل مرة.

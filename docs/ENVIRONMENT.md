# متغيرات البيئة (مستخرجة من الشيفرة)
لا أسرار داخل الشيفرة. تُوضع في `.env` على السيرفر (قالب: `deploy/env.example`) ولا تدخل git. الإعداد dev/test/prod كله بمتغيرات البيئة (لا ملفات إعداد منفصلة).

| المتغير | الافتراضي | الغرض | بيئة |
|---|---|---|---|
| `LAQINO_DB` | `laqino.db` (Docker: `/data/laqino.db`) | مسار قاعدة SQLite. **لا يُغيَّر في الإنتاج** | كل |
| `LAQINO_UPLOADS` | `uploads` (Docker: `/data/uploads`) | مجلد الصور والمرفقات. **لا يُغيَّر في الإنتاج** | كل |
| `LAQINO_COMMUNITY_UPLOADS` | غير مضبوط؛ الافتراضي مجلد `community_private` بجوار مجلد الرفع | مسار مستقل لصور بطاقات وبلاغات «الدايرة» الخاصة؛ يُمرر إلى `COMMUNITY_PRIVATE_DIR` ويظل خارج `/api/files`. في الإنتاج يُفضّل ضبطه على مجلد دائم مثل `/data/community_private` بصلاحية `0700` | اختياري |
| `HOST` / `PORT` | `0.0.0.0` / `8000` | عنوان الخادم | كل |
| `LAQINO_ADMIN_PHONE` / `LAQINO_ADMIN_PASSWORD` | لا شيء | إنشاء حساب الأدمن أول تشغيل (كلمة ضعيفة ترفض الإقلاع) | إنتاج |
| `LAQINO_WA_VERIFY` | `1` | تحقق الهاتف عبر واتساب إلزامي. `0` للتطوير/الاختبارات فقط | إنتاج=1 |
| `LAQINO_WA_NUMBER` | `01017011170` | رقم واتساب لاقينو الذي يُرسل له العميل الكود | إنتاج |
| `LAQINO_WA_VERIFY_TOKEN` / `LAQINO_WA_APP_SECRET` | فارغ | ربط WhatsApp Cloud API (webhook `/api/wa/webhook`) | اختياري |
| `LAQINO_LOG_HMAC_KEY` | فارغ (البصمة ترجع لـsha256 بلا مفتاح) | مفتاح سري لبصمة رقم الحساب في `error_log` (HMAC-SHA256). بدونه رقم الموبايل في السجل يمكن كسره بجدول جاهز لأن مساحة الأرقام صغيرة | إنتاج (مستحسن) |
| `LAQINO_FCM_SERVICE_ACCOUNT` | فارغ (الإشعارات معطلة) | مسار ملف حساب خدمة Firebase داخل `/data`، خارج git | اختياري |
| `LAQINO_CONTACT_NAME` / `LAQINO_SUPPORT_EMAIL` | `Laqino` / `Laqino100@gmail.com` | صفحات الخصوصية والشروط | إنتاج |
| `LAQINO_REG_PER_HOUR` / `LAQINO_REG_PER_DAY` | `5` / `200` | حدود التسجيل لكل IP وعامة | إنتاج |
| `LAQINO_RX_CLAIM_SWEEP_SECONDS` | `15` (أدنى 5) | مهلة كنس مطالبات الروشتات | إنتاج |
| `LAQINO_SEARCH_EXPIRY_SWEEP_SECONDS` | `60` (أدنى 5) | كل كام ثانية يفحص اللي بيكنس طلبات الدليفري اللي عدّت نافذة بحثها ولسه `searching` فيلغيها | إنتاج |
| `LAQINO_AUTO_BACKUP` | `1` | نسخة تلقائية عند الإقلاع؛ `0` تعطّلها | كل |
| `LAQINO_MAX_WORKERS` | `64` | سقف خيوط الطلبات المتزامنة في السيرفر. الزايد بياخد 503 فورًا مع `Retry-After` بدل ما يتكدّس؛ زوّده لو حمولتك أكبر ومعه راقب الذاكرة | إنتاج |
| `LAQINO_APK_PATH` | `static/laqino.apk` | مسار ملف الـAPK اللي `/download` بيقدّمه من السيرفر نفسه. لو الملف مش موجود، المسار بيرجّع تحويل 302 لمكان الإصدار على GitHub بدل ما يسحب الملف جوه الطلب | اختياري |
| `LAQINO_VAPID_SUBJECT` | `mailto:admin@example.com` (قيمة وهمية افتراضية؛ **يجب ضبطه في الإنتاج على عنوان mailto: الرسمي**، يُكتب في `.env` فقط وليس في الكود) | موضوع Web Push. `release_check.py` و`server-deploy.sh` يطبعان تنبيهًا (لا يوقفان) لو غير مضبوط | إنتاج |
| `LAQINO_PUSH_ALLOW_ANY` / `LAQINO_FCM_ALLOW_ANY` / `LAQINO_FCM_BASE` / `LAQINO_TEST_PRESENCE` | غير مضبوطة | **للاختبارات فقط**، لا تُضبط في الإنتاج | اختبار |
| `DOMAIN` | — | نطاق Caddy في `deploy/env.example` | نشر |

أسرار CI (GitHub Secrets، لا في الشيفرة): `GOOGLE_SERVICES_JSON` وأسرار التوقيع. أرقام/بريد افتراضية في الشيفرة (رقم الواتساب وبريد الدعم) بيانات اتصال عامة وليست أسرارًا ويمكن تجاوزها بالمتغيرات.

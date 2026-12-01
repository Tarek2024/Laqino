# الإشعارات: Web Push (VAPID) مقابل FCM (أندرويد)
نظامان منفصلان يعملان معًا. كلاهما "بلا بيانات": الإشعار يوقظ الجهاز، والجهاز يسأل الخادم عن الحالة الفعلية.

| | Web Push (المتصفح/PWA) | FCM (تطبيق أندرويد) |
|---|---|---|
| الكود | `server.py` (`_push_to_users`، `vapid_header`) | `domains/fcm.py` (shim جذري `fcm.py`) |
| جدول الأجهزة | `push_subs` | `fcm_tokens` |
| المفاتيح | زوج VAPID يُولَّد عند أول استخدام ويُخزَّن في `push_keys` (صف واحد). **المفتاح الخاص داخل القاعدة فيدخل النسخ الاحتياطي** | حساب خدمة Firebase: ملف JSON خارج المستودع، مساره في `LAQINO_FCM_SERVICE_ACCOUNT` |
| متغير البيئة | `LAQINO_VAPID_SUBJECT` = عنوان `mailto:` الرسمي للتواصل (لا يوضع في الكود) | `LAQINO_FCM_SERVICE_ACCOUNT` (بدونه الميزة مقفولة: التسجيل يرجع 503) |
| تسجيل جهاز | `POST /api/push/subscribe` و`/api/courier/push/subscribe` | `POST /api/fcm/register` |
| إلغاء | `/api/push/unsubscribe` و`/api/courier/push/unsubscribe` | `POST /api/fcm/unregister` (لا يحذف إلا صاحب التوكن) |
| توكن منتهي | يُحذف الاشتراك عند ردّ 404 أو 410 | يُحذف التوكن عند 404/UNREGISTERED |
| حد الأجهزة | — | آخر 5 توكنات لكل مستخدم |
| نقل جهاز بين حسابين | — | يُسمح ويُسجَّل في `audit_log` (`fcm.token.transfer`) |
| ملاحظات | `POST /api/push/state` عام عمدًا (sw.js لا يقرأ توكن الدخول) ويُفتاح بنقطة نهاية الجهاز نفسه | ttl بين 30 ثانية وساعة، `collapse_key` = نوع الإشعار لمنع التكرار |

## LAQINO_VAPID_SUBJECT
- الافتراضي في الكود قيمة وهمية (`mailto:admin@example.com`). تغييرها في الإنتاج **إعداد بيئة** في `.env` على السيرفر، وليس تعديل كود.
- القيمة التي ذكرها المالك كبريد رسمي: `mailto:Laqino100@gmail.com` (قوله، لم يُتحقق من الصندوق). تُوضع في `.env` على السيرفر فقط.
- `release_check.py` و`deploy/server-deploy.sh` يطبعان تنبيهًا (لا يوقفان) لو غير مضبوط أو افتراضي.
- تغيير الـsubject لا يغيّر مفتاح VAPID ولا يُبطل الاشتراكات الموجودة.

## أنواع الإشعارات (kinds)
`order` (طلب توصيل/مندوب)، `chat`، `medical` (طلبات الصيدلية)، `product` (طلبات المنتجات)، `inquiry`، وغيرها مبنية على triggers في `notif.py`/`exchange.py`/`products.py`/`product_orders.py`. هوكات لا تُحذف رغم أنها تبدو خاملة: medical_push, chat_push, rx_claim_worker, product_order_push, product_customer_push, inquiry_push.

## ما لم يُتحقق منه
- وصول إشعار فعلي لجهاز أندرويد حقيقي (يحتاج google-services.json وحساب خدمة).
- السلوك مع التطبيق مغلقًا/في الخلفية على جهاز حقيقي.
- الاختبارات التي تغطي الأجزاء المذكورة: `tests/test_phase8_fcm.py`، `tests/test_phase90_fcm.py`، `tests/test_phase30_push_resume.py`، `tests/test_sw_push_*` (خادم Google وهمي محلي).

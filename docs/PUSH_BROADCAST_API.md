# إشعار عرض (Push Broadcast) — مواصفات الـAPI

الغرض: الإدارة فقط (role=admin، الموظف staff ممنوع) تبعت إشعار لكل المستخدمين: عنوان، نص، صورة كبيرة اختيارية، ووجهة فتح اختيارية. الواجهة جاهزة في تبويب «إشعار عرض» (static/js/admin.js، V.broadcast) وتتكلم بالعقد ده بالظبط.
أصحاب المحلات/الصيدليات ملهمش أي endpoint هنا.

## 1) رفع الصورة (موجود فعلًا)
`POST /api/files` {data: base64} يرجع {id}. بيتملك لحساب الأدمن. الواجهة بترفعها قبل الإرسال، ولو الإرسال فشل بتمسحها بـ `POST /api/files/<id>/delete`. حد الواجهة: JPG/PNG حتى 1 ميجا.

## 2) GET /api/admin/push/broadcast/audience
admin فقط. يرجع عدد المستلمين للتأكيد:
`{"users": 120, "devices": 85}`
- users: كل الحسابات النشطة غير المحذوفة/غير المجهّلة.
- devices: مجموع fcm_tokens + push_subs لهؤلاء المستخدمين.

## 3) POST /api/admin/push/broadcast
admin فقط (need(u,"admin")). Body JSON:
| حقل | قواعد |
|---|---|
| title | نص، بعد strip من 2 إلى 65 حرف، مطلوب |
| body | نص، 2 إلى 240، مطلوب |
| image_file_id | اختياري (null). لازم الملف يبقى مملوك للأدمن اللي بيرسل وصورة JPG/PNG حتى 1 ميجا، وإلا 400 |
| destination_type | `none` أو `screen` أو `listing` |
| destination_value | none: يتجاهل ويتخزن ""؛ screen: مفتاح من HOME_CAMPAIGN_SCREENS (نفس /api/admin/home-campaign-targets)؛ listing: رقم إعلان سوق approved ومرئي (نفس تحقق home-campaigns) |
| confirm | لازم true، وإلا 400 (حماية من إرسال بالغلط) |
| client_token | نص 8 إلى 64، مطلوب. منع التكرار: نفس التوكن مرة تانية يرجع نفس الإرسال بدون بث جديد (200) |

نجاح: `202 {"id": 2, "status": "queued", "recipients": 120}`.
أخطاء (رسالة عربية في error كالعادة): 400 تحقق، 403 لغير الأدمن، 429 لو في بث شغال حاليًا أو اتبعت بث خلال آخر 10 دقائق أو تعدى 5 بث في اليوم (الأرقام ثوابت قابلة للضبط).

التنفيذ على السيرفر:
1. يسجل صف في جدول جديد `push_broadcasts` (الأعمدة تحت) ويكتب audit(`push.broadcast`, id, العنوان فقط).
2. يرجّع الرد فورًا ويكمل البث في خيط خلفي على دفعات (مثل PUSH_WORKERS) بدون ما يعطل الطلبات. لو السيرفر وقع أثناء الإرسال يتعلم الصف failed/partial عند الإقلاع (status='sending' قديم يتحول partial).
3. صف في `notifications` لكل مستخدم مستهدف (kind='broadcast', title, body, link=href، ref_type='broadcast', ref_id=id) عشان يظهر في صندوق الإشعارات حتى لو الجهاز مش مسجل. INSERT OR IGNORE على (user,ref_type,ref_id) عشان التكرار.
4. FCM لكل token: message فيه
   - notification: {title, body, image: "https://<host>/api/push/broadcast/<id>/image"} (image بس لو في صورة)
   - data: {kind:"broadcast", broadcast_id:"<id>", url:"<href>"} (url بس لو في وجهة)
   - android: priority HIGH, ttl حتى 86400s, collapse_key "broadcast_<id>", notification.channel_id=CHANNEL
   fcm.build_message الحالي بيسمح بـurl من قائمة ثابتة وبنص TEXTS ثابت: لازم نوع جديد `broadcast` يمرر title/body/image من الإدخال (بعد التحقق فوق) بدل TEXTS، ويسمح بـurl المحسوبة هنا. توكنات ميتة (UNREGISTERED) تتمسح كالمعتاد.
5. Web Push: push_send بدون payload، فالمتصفح هيعرض النص العام «عندك تحديث جديد». اختياري لاحقًا: /api/push/state يرجع `broadcast:{title,body,image_url,url}` لآخر بث غير معروض لنفس الجهاز لو sw.js اتعدّل. مش مطلوب في النسخة الأولى (sw.js ما اتلمسش).
6. href من destination: screen → HOME_CAMPAIGN_SCREENS[val]["href"] (مثلًا "/?screen=medical.products")، listing → "/market.html#/l/<id>"، none → بدون url. لازم التطبيق (Flutter/native) يفتح الـhref ده من data.url؛ لو شاشة معينة مش مدعومة في routing التطبيق فالإشعار يفتح الرئيسية.
7. تحديث الصف بالعدادات بعد كل دفعة: sent (نجح fcm/web)، failed، وفي النهاية status: `sent` (failed=0) أو `partial` أو `failed` (ولا واحد نجح وفي مستهدفين).

## 4) GET /api/admin/push/broadcasts?limit=30&before_id=
admin فقط. الأحدث أول. limit افتراضي 30، أقصى 100.
```
{"items":[{"id":2,"title":"..","body":"..","image_url":"/api/push/broadcast/2/image"|null,
 "destination_type":"screen","destination_value":"medical.products",
 "status":"queued|sending|sent|partial|failed","created_at":1790001000,"finished_at":null,
 "created_by":5,"created_by_name":"..","recipients":120,"sent":0,"failed":0}],
 "next_before_id": null}
```
`GET /api/admin/push/broadcasts/<id>` اختياري لنفس العنصر.

## 5) GET /api/push/broadcast/<id>/image  (عام بدون توكن)
لازم يكون عام لأن الجهاز بينزل صورة الإشعار بدون Authorization. يخدم فقط صور صفوف push_broadcasts (مش أي ملف)، Content-Type الصح، `Cache-Control: public, max-age=86400`، 404 لو مفيش صورة. يفضل السيرفر يصغّر/يضغط لـ ≤ 1 ميجا لو الملف أكبر. الصورة نفسها مش حساسة (مادة تسويقية).

## 6) الجدول
```
push_broadcasts(id PK, title, body, image_file_id NULL, destination_type, destination_value,
 status, recipients INT, sent INT, failed INT, client_token UNIQUE, created_by REFERENCES users(id),
 created_at INT, finished_at INT NULL)
```
مسح حساب الأدمن لا يمسح السجل (created_by بدون CASCADE). الصورة تفضل طالما الصف موجود: ملف الصورة ما يتمسحش بمسح ملفات الأدمن العادي.

## 7) اختبارات مطلوبة من السيرفر
- غير أدمن (customer/staff/pharmacy) → 403 على الثلاثة.
- confirm غير true، عنوان قصير، destination غير صالح، صورة مش بتاعة الأدمن → 400.
- نفس client_token مرتين → بث واحد.
- بث تاني خلال 10 دقائق → 429.
- fcm.send متبدّل في الاختبار: بيستقبل title/body/image/url الصح لكل token، وصف notifications لكل مستخدم، وعدادات sent/failed صحيحة، وتوكن ميت يتمسح.
- GET صورة عام بدون توكن للصف فقط، و404 لملف مش بث.

## 8) ما بعد النشر
لا تغيير في أي سلوك قائم. الإشعارات التشغيلية (طلبات/رسائل) عملية بدون payload وما اتغيّرتش.

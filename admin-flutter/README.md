# إدارة لاقينو — تطبيق الأدمن بفلاتر

تطبيق أندرويد native (Flutter) للأدمن، بديل غلاف الـWebView القديم في `admin-app/`.
نفس الباكدج `com.tarekmarket.app.admin` ونفس تطبيق Firebase «إدارة لاجينو»
(مشروع `laqino-e48cf`) عشان يثبت فوق القديم من غير أي إعداد Firebase جديد.

## الشاشات

1. **دخول** — رقم الموبايل + كلمة المرور (`POST /api/login`)، وبعدها يتأكد من الدور
   عبر `GET /api/me`. أي حساب مش إداري بيترفض ويتمسح، والتطبيق مبيروحش لأي واجهة
   مستخدم في أي حالة (لا deep link ولا زر ولا fallback).
2. **طلبات الدليفري** — `GET /api/admin/orders`، شرائح فلتر بالحالة، سحب للتحديث،
   وتفاصيل الطلب في شيت من تحت.
3. **الروشتات** — `GET /api/admin/prescriptions?status=...` مع صور الروشتة (بالتوكن)،
   وأكشن **توجيه لصيدلية** (`/forward`) و**إغلاق بسبب** (`/reject`) متاحين في أي وقت
   وفي الوضع اليدوي والتلقائي.
4. **الإشعارات** — جرس اللوحة `GET /api/admin/notifications` + تعليم كمقروء.

## الإشعارات (push)

- `firebase_messaging` + قناة `laqino_alerts` (نفس اللي السيرفر بيبعت عليها).
- التوكن بيتسجل عند فتح التطبيق على `POST /api/fcm/register` بنفس العقد:
  `{"token": "<fcm-token>", "platform": "android"}`، ويتشال عند الخروج
  (`/api/fcm/unregister`).
- الضغط على الإشعار بيفتح القسم الصح: `admin_delivery` → طلبات الدليفري،
  `admin_rx` → الروشتات.
- **مهم:** الإرسال من السيرفر (`fcm.notify_admins`) موجود على `main` بس **مش منشور**
  على الإنتاج لحد ما الإصدار اللي عليه البوابة الحمرا ينزل. والتطبيق بيسجّل التوكن
  عادي، والإشعارات هتوصل أول ما الإصدار يتنشر ومفتاح service account بتاع
  `laqino-e48cf` يتحط على السيرفر.

## البناء

الـworkflow: `.github/workflows/admin-flutter-apk.yml` — بيشتغل على push لفرع
`feat/admin-flutter-app` (وكمان يدوي من Actions). بيشغّل `flutter analyze` +
`flutter test` قبل البناء، وبيوقّع بمفتاح الإصدار من أسرار المستودع
(`ANDROID_KEYSTORE_BASE64` / `ANDROID_KEYSTORE_PASSWORD` / `ANDROID_KEY_ALIAS` /
`ANDROID_KEY_PASSWORD`) — ومن غيرهم بيطلع بمفتاح الديبج مع تحذير.
الـAPK بيتحط كـartifact اسمه `laqino-admin-flutter-apk`.

محليًا:

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

## الاختبارات

- `test/admin_guard_test.dart`: مفيش جلسة → دخول أدمن؛ حساب عميل → رفض ومسح الجلسة؛
  401 → دخول أدمن تاني؛ أدمن → شاشة الإدارة؛ أكشن الروشتة ظاهر في الوضعين؛
  التوجيه بيبعت `provider_id` الصح.
- `test/api_client_test.dart`: عقد الـAPI بالحرف (login/me/orders/prescriptions/
  notifications/fcm register/unregister/forward/reject/providers/صور).

## ملاحظات

- الـAPI الافتراضي الإنتاج (`https://laqino.tech`)، وينفع تغيّره وقت البناء:
  `flutter build apk --dart-define=API_BASE=https://...`.
- مفيش أي تعديل على `main` ولا على فروع الإصدار ولا على أي workflow موجود؛
  كل الشغل جوه `admin-flutter/` + ملف workflow جديد باسمه.

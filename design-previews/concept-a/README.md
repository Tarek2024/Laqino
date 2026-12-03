# لاقينو — معاينة تصميم (Concept A)

معاينة تصميم تفاعلية (RTL) لشاشات تطبيق لاقينو — التصور A المعتمد: تسجيل الدخول
باللوجو الحقيقي، الرئيسية، المطاعم وصفحة المطعم، السوق (تبويبا السوق / المحلات)،
السلة كرحلة متعددة المحلات، الصيدلية والرعاية، تتبع الطلب، وحسابي.
## وضعين للتشغيل

- **وضع الديمو (قبل تسجيل الدخول):** كل البيانات تجريبية ثابتة جوه التطبيق (`lib/data.dart`).
  ده وضع معاينة التصميم بس.
- **الوضع المتصل (بعد دخول حقيقي):** التطبيق بيكلم باك اند لاقينو الفعلي عن طريق
  `laqino_api` (`lib/live.dart` + `screens/live_screens.dart`). أغلب الشاشات ليها
  نسخة متصلة بتتفعل لما `live.active` يبقى true (دخول، رئيسية، سوق، مطاعم، سلة وتتبع،
  صيدلية وروشتات، دردشة، إشعارات، لوحات المندوب والصيدلية والمحل، انضمام، حسابي).
- **الدايرة (circle)** لسه شاشات ديمو بس، من غير ربط API، وبتظهر في الوضع المتصل
  فقط لو السيرفر مفعّل `community_enabled`.
- نجاح بناء الـAPK وتطابق الشاشات المتصلة مع النسخة الحقيقية بيتأكدوا بالتجربة على
  جهاز؛ مفيش ضمان في الـREADME ده بيهم.

## التشغيل

```sh
flutter pub get
flutter run
```

أو كويب:

```sh
flutter build web --release --no-web-resources-cdn
python3 -m http.server 8123 --directory build/web
```

## هوية النسخة التجريبية

الهوية `com.tarekmarket.preview` والاسم «لاقينو تجريبي» — نسخة معاينة بس،
ومتحلش أبدًا محل تطبيق لاقينو على Google Play.

## ربط laqino_api

نقطة الربط الواحدة لكل بيانات الشاشات هي `lib/data.dart` (الكلاس `DemoOrder`
+ قوائم الديمو) — مفيش داتا ديمو متبعترة في الويدجتس. الـ dependency مفعّلة
في `pubspec.yaml` (`laqino_api: path: ../laqino_api` + `http: ^1.2.0`)،
وهي **بتحل في تخطيط الريبو** (`design-previews/concept-a` و`design-previews/laqino_api`
أخوات على فرع `design/ui-ux-phase`). الاستيراد دايمًا بالـ prefix:

```dart
import 'package:laqino_api/laqino_api.dart' as api;
```

لأن `MenuItem` و`CartLine` (وكمان `Shop`) بيتعارضوا مع أسماء موجودة في المشروع.
الكلاسات المتاحة: `LaqinoApi`, `ApiError`, `Shop`, `MenuItem`, `Cart`,
`CartShop`, `CartLine`, `CartOrder`, `CartStop` — ومربوطة في `lib/data.dart`
كـ type aliases (`ApiShop`، `ApiMenuItem`، ...) عشان التفعيل يبقى مباشر.
الـ base URL بيتحدد بـ `--dart-define=API_BASE`. أحمد هو اللي بيعمل
`flutter pub get` بعد ما يطبّق الباتش. ملحوظة: `flutter pub get` هيتكسر
على أي جهاز مش نازل عليه مجلد الحزمة جنب المشروع — ده متوقع، لأن الربط
بيحل في تخطيط الريبو مش محليًا.

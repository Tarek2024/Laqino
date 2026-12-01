# تطبيق أندرويد
المرجع القديم: `android/README_ANDROID.md`. هذا الملف يسجّل ما بُني وتحقق منه فعليًا.
## الهوية
`com.tarekmarket.app` (هوية Google Play المعتمدة بحسب المالك، 2026-11-30). موجودة في `android/capacitor.config.json`، وworkflows الأندرويد الثلاثة، و`tools/check_manifest.py`، والاختبارات. لا استخدام نشط لـ`com.laqino.app` إلا في توثيق تاريخي (`docs/phases/phase-08-README.md`، `docs/archive/`) وفي ملاحظة التوحيد.
## هيكل
غلاف Capacitor 8 يفتح `https://laqino.tech`؛ مجلد `android/` فيه الإعدادات فقط. مشروع Gradle يُولَّد بـ`npx cap add android` عند البناء (غير مرفوع). الإضافات: geolocation، push-notifications.
## بناء مُجرَّب (debug، بلا توقيع، في نسخة مؤقتة، 2026-11-30)
- المتطلبات التي نجحت: JDK 21، Android SDK platform 36 وbuild-tools 36.0.0، Gradle 8.14.3 (wrapper).
- `npm install` ← `npx cap add android` ← `npx cap sync android` ← `./gradlew assembleDebug` نجح (app-debug.apk ≈ 5.9 MB) ← `./gradlew bundleDebug` نجح (app-debug.aab ≈ 5.1 MB).
- `aapt2 dump badging`: package=com.tarekmarket.app، versionCode=1، versionName=1.0، target/compileSdk=36، صلاحيات: INTERNET, ACCESS_NETWORK_STATE, ACCESS_FINE/COARSE_LOCATION, POST_NOTIFICATIONS, WAKE_LOCK, c2dm RECEIVE.
- JDK 11 المتوفر افتراضيًا لا يكفي لـCapacitor 8؛ المطلوب JDK 21.
## ما لم يتحقق
- **لا يوجد AAB release موقّع.** المتاح debug فقط. بناء release يحتاج أسرار التوقيع وGOOGLE_SERVICES_JSON (عند المالك). `tools/check_manifest.py` يفشل بدونهما (متوقع).
- Firebase/FCM على جهاز حقيقي، سلوك زر الرجوع، الأيقونة النهائية على جهاز، توافق versionCode مع النسخة المنشورة في Play (الـworkflow يشتق versionCode من `VERSION` ويرفض غير التصاعدي، لكن آخر versionCode منشور غير معروف).
## الإصدار
`android-release-aab.yml` (يدوي): يبني AAB موقّعًا من أسرار GitHub. خيار `publish_stable_apk` افتراضيه false (لا يحدّث صفحة تحميل APK الدائمة إلا بتفعيله). لا تغيّر مفتاح التوقيع ولا هوية Play بلا موافقة المالك.

مراجعة الأساسيات 2026-11-30: البحث لم يجد com.laqino.app في إعداد أو اختبار أو build script نشط؛ الباقي توثيق تاريخي. أعيد assembleDebug وbundleDebug بنجاح في نسخة بناء مؤقتة، بلا تغيير مفتاح. لا يثبت ذلك توقيع release أو قابلية تحديث نسخة Play: يلزم versionCode الحالي والتحقق من شهادة التوقيع الأصلية لدى المالك. لم يُشغّل release build أو رفع.

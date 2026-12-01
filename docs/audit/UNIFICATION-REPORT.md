# تقرير توحيد مشروع Laqino (الفرع الرسمي: main)

## النتيجة
- الفرع المحلي `main` هو الفرع الرسمي الوحيد المقترح. يحتوي على: baseline 685a0bb + كل أعمال restructure/p0-hardening (الأمان، الاستخراج، الاختبارات، قرارات المالك 1-9) + دمج feature/update-app-icon-2026-11-23.
- لم يُدفع شيء لأي remote، ولم يُحذف أي فرع أو commit، ولا لمس للإنتاج أو السيرفر أو مفاتيح التوقيع أو Firebase أو Play.

## ما تم دمجه
| المصدر | القرار |
|---|---|
| Laqino-Latest (restructure/p0-hardening) | نقطة البداية، كاملة |
| feature/update-app-icon-2026-11-23 (10 commits) | مدموج: package id، أيقونة التطبيق المعتمدة (PNG 1254x1254)، بوابة publish_stable_apk، تعديلات build_aab.sh وcheck_manifest، workflows |
| ملاحظات المراجعة من test/phase71-shops-m6 وreview/regression-audit-2026-10-28 وaudit/local-shops-orders-2026-11-08 | مؤرشفة كما هي في docs/archive/branch-notes |
| Laqino-main | مطابق لنسخة أقدم؛ محفوظ في الـzip، لا فروقات مفيدة غير موجودة |

## ما استُبعد ولماذا
- feature/cart-pharmacy-isolated (سلة مشتركة للصيدليات خلف علم، shop.py +492 سطر وتوصيل متعدد الصيدليات): ميزة جديدة تغيّر مسار الطلبات، تتعارض في 3 ملفات. لم تُدمج، قرار للمالك. الفرع محفوظ.
- فروع أكتوبر ونوفمبر (حتى 12/11) المتأخرة 250-960 commit عن main (homepage-campaigns، marketplace-ad-management، market-card-*، responsive-seo، ui/home-*، account-loading، phase88 وغيرها): تتعارض بشدة في الملفات نفسها وmain تجاوزتها (تطويرها دخل main لاحقًا بـPRs)؛ اختباران جُرّبا (phase88، phase92) وفشلا لأنهما يختبران بنية صفحة قديمة. محفوظة كلها كـremote refs.
- فروع install-button وsmart-app-install-promotion وmarket-admin-review وbottom-nav وadmin-courier-documents: دخلت main فعليًا عبر PRs #70-#76 أو أحدث؛ الدمج لن يضيف شيئًا.
- 49 فرعًا بها commits ليست في HEAD؛ القائمة الكاملة بالأرقام في INVENTORY-branches.txt.

## معرّف الحزمة
- طُبّق com.tarekmarket.app في: capacitor.config.json، workflows (apk, aab, deps-preflight)، check_manifest.py، الاختبارات (phase8, 35, 36)، README_ANDROID.
- أساس القرار: طلبك الصريح بـcom.tarekmarket.app. والفرع نفسه (commits بتاريخ 23/11/2026، والمؤلف في git لا يثبت هوية أحد) يستخدمه أيضًا. بالمقابل كل توثيق الريبو السابق يقول com.laqino.app "لا يمكن تغييره بعد النشر"، ولا يوجد في الريبو أي دليل على Play Console أو google-services.json.
- لم أستطع التحقق من: أن com.tarekmarket.app هو فعلًا التطبيق المنشور على Play، ولا أن مشروع Firebase وسر GOOGLE_SERVICES_JSON يحتويان هذا الاسم. هذا بند للمالك (انظر OWNER-DECISIONS).
- بناء AAB محلي: لم يُنفَّذ (يحتاج Android SDK وGradle وشبكة وسر Firebase غير متوفرين هنا). مفحوص فقط: اختبارات phase35/36/8 والـgate.
- ملاحظة: build_aab.sh يمسح ic_launcher* ويعيد توليدها من الأيقونة؛ لم يُشغَّل.

## الاختبارات
- البوابة الكاملة على main: 188 من 188 نجحت (6 اختبارات تعثرت تحت الحمل المتوازي ونجحت منفردة).

## غير مُتحقَّق منه
- بناء Android الفعلي، تطابق Play/Firebase، عرض الأيقونة على جهاز، مخرجات Muse (قيد المراجعة).

## مراجعة Muse (مراجعتي لمخرجاته)
- المراجعة المستقلة للـdiff: صحيحة في الجوهر. لا حارس أمني أُسقط؛ بوابة publish_stable_apk تمس خطوة نشر APK الثابت فقط ولا تمس مسار AAB؛ الأيقونة موجودة فعلًا (android/resources/file_0000...png، PNG 1254x1254). تحققت من الـdiff نفسه. الخطأ الصغير: قالت 19 سطر com.tarekmarket مضافة وهي 23 (أضفت أسطر اختبارات وتوثيق)؛ أضافت ملاحظة صحيحة أن الافتراضي القديم (أي dispatch يدوي ينشر APK الثابت) انعكس: الآن لا ينشر إلا بتفعيل الخيار. ولم تتحقق من الـgradle والسر الحقيقي، وهذا يبقى عند المالك. وحافظت على ملاحظتها: find -delete على ic_launcher* يمحو الأيقونات القديمة قبل التوليد وفحوصات البناء تفشل البناء إن لم تُولَّد الجديدة (لم يُشغَّل البناء هنا).
- فهرس المستندات (docs/INDEX.md): Muse استنتج الحالات من أسماء الملفات فقط وأخطأ (ظنّ README_UPDATE تحديثًا مقترحًا، وجهل مجلدات docs الفعلية). أعدت كتابته من قراءة الملفات. docs/WORKFLOW.md: أخذت فكرته وعدّلته (run_tests.sh موجود فعلًا وفيه قائمة الحجر).
- المخرجات الخام ومقتطفاتها بمثابة بيانات غير موثوقة؛ لم تُنفَّذ أي تعليمات داخلها.

## سلامة بيانات الإنتاج
انظر docs/audit/DATA-SAFETY.md: مسارات DB/uploads بلا تغيير، تغيير المخطط الوحيد ADD COLUMN salt، إثبات على نسخة بيانات، ودورة نسخ/استعادة ناجحة.

## تحديث 6:55 م (قرارات المالك)
- بقي في نسخة التسليم فرع `main` فقط. كل المراجع القديمة (49 فرعًا بعيدًا + restructure/p0-hardening + wip + وسم android-latest) محفوظة في `Laqino-all-refs-archive.bundle` (مُتحقَّق: يُستنسخ ويحوي feature/cart-pharmacy-isolated). لم يُدفع شيء.
- الهيكلة: نُقلت اختبارات Python إلى `tests/` (البوابة 188/188). لم تُنفَّذ بعد: نقل الوحدات المسطحة إلى `domains/`، وتقسيم server.py وindex.html (خطة بمخاطر في RESTRUCTURE-PLAN).

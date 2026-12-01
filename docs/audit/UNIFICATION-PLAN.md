# خطة توحيد main — Laqino

الإصدار: 1 — 2026-11-30
خط الأساس: `main` = `1c4c4cb` (phase-113 / laqino-v161)، شجرة نظيفة، 92 فرعًا بعيدًا.

## 1. الهدف

مشروع واحد كامل: كل وظيفة مطلوبة من الأصل والفروع موجودة في `main`، بأفضل تنفيذ متاح، بلا وظائف مكررة وبلا تنفيذين متعارضين لنفس الوظيفة، والاختبارات والتوثيق منظمين، و`main` هو المصدر الرسمي الوحيد. الفروع القديمة تبقى مرجعًا وأرشيفًا لا تُدمج حرفيًا.

النتيجة المسلَّمة في نهاية الخطة: شجرة `main` موحدة + `docs/audit/FEATURE-CATALOG.md` (قائمة وظائف قانونية واحدة) + `docs/audit/BRANCH-MAPPING.md` (قرار كل فرع ودليله) + `UNIFICATION-LOG.md` (سجل المراحل) + بوابة اختبار خضراء + ZIP وsha256 ووسوم تراجع. لا رفع ولا نشر: أنت ترفع.

## 2. القواعد غير القابلة للتفاوض

1. `main` وحده المصدر الرسمي. لا دمج جماعي للفروع، ولا دمج فرع كامل بلا فحص وظيفة وظيفة.
2. لا push، لا deploy، لا SSH، لا إنتاج، لا قاعدة بيانات إنتاج، لا رفع ملفات، لا توقيع، لا Firebase، لا أسرار. لا طلب أي من هذه الملفات ولا عدّها نقصًا.
3. لا تغيير في `.github/workflows/deploy.yml`، ولا workflow جديد إلا بقرارك الصريح.
4. لا تغيير في `applicationId`/`package`/`android/`/التوقيع. الحزمة الرسمية `com.tarekmarket.app` (تأكيدك 2026-11-30 23:40).
5. السلة المشتركة (`feature/cart-pharmacy-isolated`) تبقى مؤجلة. لا تُدمج إلا بقرار جديد صريح منك.
6. كل مرحلة: تغيير صغير + اختبار يثبته + وسم تراجع + سطر في `UNIFICATION-LOG.md`. لا مرحلة بلا بوابة خضراء.
7. أي تغيير سلوك أو تعارض حقيقي: توقف واسأل قبل التنفيذ بخيارات قصيرة، لا تخمين.
8. لا تُحذف ميزة حيّة أو hook يعمل. ما يبدو ميتًا لكنه يعمل (medical_push, chat_push, rx_claim_worker, product_order_push, product_customer_push, inquiry_push) لا يُمس.
9. الفروع لا تُحذف ولا تُعدّل: مرجع وأرشيف فقط.

## 3. ما ثبت في الفحص (خط الأساس)

- 92 فرعًا بعيدًا (بلا HEAD): 26 سلفًا داخل تاريخ `main`، 16 مكافئ patch (تغييرها موجود فعليًا)، 49 غير محسوم = نطاق هذه الخطة.
- الـ49 تحمل 502 commit غير مثبت بالوراثة أو بـpatch-id.
- `main` أعيد تنظيمه قبل هذه الخطة: واجهة مقسمة إلى `static/js/*.js` و`static/*.css`، اختبارات في `tests/` (203 ملفًا)، `run_tests.sh` (كل سكربت في عملية منعزلة، `MAX_QUARANTINED=0`)، `check_versions.py`، و`docs/` مفهرسة.
- لذلك معظم الفروع القديمة تعدّل `static/index.html` أو `static/admin.html` بنسختهما القديمة (JS مضمّن)، بينما `main` الحالي يعدّل `static/js/index.js` و`static/js/admin.js`. أي منفذ حقيقي يُترجم إلى البنية الحالية، ولا يُطبّق كـcherry-pick أعمى.
- فحص المحتوى الوظيفي لكل فرع على شجرة `main` الحالية أعطى التصنيف المبدئي التالي:

| الفرع | SHA | القرار | الدليل | المرحلة |
|---|---|---|---|---|
| `audit/local-shops-orders-2026-11-08` | `e3d9600` | **A** | وثيقة تدقيق فقط؛ تُؤرشف في S1 | S1 |
| `review/regression-audit-2026-10-28` | `4b97286` | **A** | وثيقة تدقيق فقط؛ تُؤرشف في S1 | S1 |
| `test/phase71-shops-m6` | `070f2f7` | **A** | وثيقة توافق فقط؛ تُؤرشف في S1 | S1 |
| `android-apk-workflow` | `b8c6a68` | **A** | workflow موجود في main ويستخدم com.tarekmarket.app؛ القديم استخدم com.laqino.app | S2 |
| `feature/admin-courier-documents-anytime` | `0ce49a8` | **A** | عرض المستندات موجود في static/js/admin.js وserver.py | S2 |
| `feature/android-aab-release-prep` | `7628585` | **A** | تحديثات android/README_ANDROID.md مدموجة في main | S2 |
| `feature/bottom-nav-shops-direct-20261112` | `33c1efd` | **A** | تبويب المحلات المباشر موجود، وtest_phase11_nav_ui.py موجود | S2 |
| `feature/homepage-clean-footer-sheet-20261112` | `50e2b30` | **A** | homeQuickSheet (دعم/شركاء/قانوني) موجود، وtest_phase106 موجود | S2 |
| `feature/marketplace-ad-management` | `0775b24` | **A** | server.py + market-enhancements.css + test_phase_marketplace_ad_management.py موجودة | S2 |
| `feature/smart-app-install-promotion-20261121` | `15c1347` | **A** | app-install-prompt.js وworkflow الأندرويد موجودان | S2 |
| `feature/smart-home-campaign-destinations-20261112` | `864b06a` | **A** | وجهات الحملة موجودة في admin.js (destination/campaign) وserver.py | S2 |
| `fix-market-publish-clothing-price` | `e949376` | **A** | market_seed.py يعرّف price كحقل إلزامي لـsouq-clothing | S2 |
| `fix-phase88-delivery-card-refresh` | `a42b847` | **A** | request_key/randomUUID وتحديث كارت الطلب موجودان في static/js/index.js | S2 |
| `fix/direct-login-cta-main` | `ccdfa78` | **A** | authBox موجود، وtest_phase44_auth_separation.py موجود | S2 |
| `fix/featured-marketplace-ad-display` | `5e09c3b` | **A** | CSS الإعلان المميز وشارته موجودة في market-enhancements.css | S2 |
| `fix/home-dark-mode-only` | `7d5c597` | **A** | CSS الوضع الداكن موجود في app.css | S2 |
| `fix/home-install-button-clear-mascot-gap` | `8cbaa7f` | **A** | قاعدة laq-home-install-fixed موجودة في app-install-prompt.js | S2 |
| `fix/market-admin-review-details` | `b277bf5` | **A** | تفاصيل مراجعة الإعلان موجودة في server.py وadmin.js | S2 |
| `fix/market-home-images-add-listing-featured-guard` | `57acc1a` | **A** | حارس featured واختصار النشر موجودان | S2 |
| `fix/phase109-authenticated-support-sheet` | `97db5ef` | **A** | sheet الدعم موجود، وtest_phase106 موجود | S2 |
| `polish-doctor-lab-profiles-review` | `94d4b05` | **A** | تحسينات app.css موجودة | S2 |
| `provider-profiles-3d-phase1` | `8adbeac` | **A** | provider-profile3d موجود في app.css وindex.js | S2 |
| `review/account-orders-archive-20261111` | `0cd565d` | **A** | acctFull/pastOrders موجودة، وtest_phase95_account_orders_archive.py موجود | S2 |
| `safe-courier-region-admin-phase67` | `d96abce` | **A** | server.py + admin.js + test_phase67_courier_region_admin.py موجودة | S2 |
| `safe/responsive-seo-review` | `49a3c86` | **A** | كل ملفات robots/sitemap/theme/SEO موجودة (تطابق 98%) | S2 |
| `codex/market-chat-improvements-2026-10-27` | `95bf20e` | **B** | خصوصية المجهول/contact_mode موجودة في chat.py وserver.py بنسخة أحدث | S3 |
| `debug-registration-flow` | `b78bc4f` | **B** | تغييرات server.py موجودة، وtest_registration_account_recovery.py موجود في main؛ واجهة admin أعيد بناؤها | S3 |
| `doctor-directory-profile-redesign` | `9b953e2` | **B** | ملفات الطبيب/المعمل والتنقل الطبي موجودة في static/js/index.js بتصميم أحدث | S3 |
| `feature/homepage-campaigns-admin-20261111` | `e8c32e2` | **B** | إدارة الحملات موجودة في admin.js/server.py؛ الفرع مكرر مع ui/home-integrated-ad-mascot | S3 |
| `feature/market-chat-homepage-improvements` | `d1b96cb` | **B** | واجهة السوق أعيد بناؤها (market.js/market-ui.css)؛ CSS الفرع تجاوزه الحالي | S3 |
| `fix-account-loading-root-cause-20261103` | `36fc2f3` | **B** | تحميل الحساب أعيد بناؤه؛ اختبار phase88 القديم استُبدل باختبارات أحدث | S3 |
| `fix/chat-contrast-market-publish-page-v115` | `d570e5c` | **B** | صفحة النشر وإصلاحات التباين تجاوزها market-ui/market-enhancements الحالية | S3 |
| `fix/home-market-ad-direct-link` | `d5b3ed0` | **B** | رابط الإعلان أعيد بناؤه داخل index.js الحالي | S3 |
| `fix/home-market-ad-navigation` | `53ec133` | **B** | تنقل/عرض إعلانات الرئيسية تجاوزه تصميم الرئيسية الحالي | S3 |
| `fix/market-actions-final-v111` | `4aec89a` | **B** | أزرار السوق وCSS تجاوزها market-ui.css الحالي | S3 |
| `fix/market-card-clean-meta-v112` | `9cb879e` | **B** | بيانات كارت السوق أعيد بناؤها في market.js | S3 |
| `fix/market-controls-visibility-cache-v110` | `3a78047` | **B** | كاش v110 قديم؛ الحالي laqino-v161 | S3 |
| `fix/publish-navigation-cleanup-v116` | `5489280` | **B** | تنظيف التنقل تجاوزه إعادة بناء السوق | S3 |
| `review/account-orders-archive-phase94-20261111` | `a22e320` | **B** | تنظيم الطلبات استُبدل بنسخة phase95 | S3 |
| `review/account-orders-history-20261111` | `a038cef` | **B** | تجميع السجل موجود؛ test_phase92 غير موجود في main (تغطية مفقودة، C3) | S3 |
| `tests/align-legacy-suite-main` | `656e8c1` | **B** | الاختبارات موجودة في tests/ وطُوّرت بعد الفرع | S3 |
| `ui/home-integrated-ad-mascot-20261111` | `7ff3473` | **B** | تصميم الرئيسية الحالي أحدث؛ الفرع مكرر مع homepage-campaigns-admin | S3 |
| `test/responsive-seo-ci` | `74eeef7` | **C** | workflow safe-preview-checks.yml غير موجود في main؛ مرشح منفذ CI فقط | S4 |
| `feature/account-courier-shop-panels` | `8674a06` | **D** | لوحات pnls موجودة؛ كتلة courier-join غير موجودة، وتعارضها مع فرع revert يحتاج قرار المالك | S6 |
| `feature/cart-pharmacy-isolated` | `90ee57a` | **D** | السلة المشتركة مؤجلة بقرار سابق؛ لا تُدمج إلا بقرار صريح جديد | S6 |
| `hotfix/revert-courier-shop-panel-change` | `f3ea6b8` | **D** | فرع تراجع متناقض مع feature/account-courier-shop-panels؛ يحتاج قرار المالك | S6 |
| `restore-before-phase88` | `74873e4` | **D** | فرع استعادة متناقض؛ main هو حالة ما بعد phase88 | S6 |
| `restore-phase88-updates` | `7df3779` | **D** | فرع استعادة متناقض مع restore-before-phase88 | S6 |
| `rollback-phase88-account-loading` | `fb0e72a` | **D** | فرع rollback متناقض؛ يحتاج قرار المالك | S6 |
## 4. طريقة التصنيف

| القرار | المعنى | ما يلزم لإغلاقه |
|---|---|---|
| **A** | الوظيفة موجودة في `main` بنفس السلوك أو أحدث | إثبات: اختبار `main` المرشح ينجح + ربط الـhunk التنفيذي بموضعه الحالي |
| **B** | الوظيفة موجودة لكن بتنفيذ أحدث استبدل تنفيذ الفرع | إثبات: موضع التنفيذ الأحدث + اختبار + سطر mapping في `BRANCH-MAPPING.md` |
| **C** | الوظيفة غير موجودة | منفذ صغير باختباره، أو إغلاق بقرارك |
| **D** | قرار مالك مطلوب (تعارض أو تأجيل) | سؤالك وجوابك، ثم إغلاق موثق |

التصنيف أعلاه مبدئي مبني على: الوراثة، patch-id، وجود المحتوى الوظيفي في شجرة `main`، ووجود الاختبارات. لا يُعتبر أي صف مغلقًا قبل تشغيل اختباره في المرحلة S2 وتسجيل النتيجة. الصف الذي يفشل اختباره أو يثبت نقصه يتحول إلى **C** ويُنقل إلى S4.

## 5. المراحل

الترتيب من الأقل خطرًا إلى الأكثر. كل مرحلة مستقلة ويمكن إيقاف الخطة عندها.

### S0 — تأسيس وأمان (لا تغيير سلوك)
- وسم تراجع على الحالة الحالية: `pre-unify-1c4c4cb`.
- إضافة `docs/audit/UNIFICATION-PLAN.md` و`docs/audit/UNIFICATION-LOG.md` و`docs/audit/BRANCH-MAPPING.md` (هيكل) وتحديث `AUDIT-PROGRESS.md`.
- نسخة ZIP + sha256 عند أول تغيير كود (لا تُنتج نسخة لكل commit توثيقي).
- البوابة: `python3 check_versions.py` + `py_compile` للملفات المتأثرة (لا كود متأثر).
- التراجع: `git reset --hard pre-unify-1c4c4cb`.
- المخاطر: صفر تقريبًا (ملفات docs فقط). التبعيات: لا شيء.

### S1 — أرشفة الفروع كوثائق (docs فقط)
- نقل وثائق الفروع ذات القيمة إلى `docs/archive/branches/`: تدقيق دورة طلب المحل، توافق shops phase71، تدقيق regression، ملاحظات أندرويد، وثائق موثوقية الرئيسية.
- `docs/archive/branches/INDEX.md`: 49 فرعًا، SHA، القرار، أين الدليل.
- البوابة: `check_versions.py` (فهرس docs) + مراجعة أن لا مسار كود تغيّر.
- المخاطر: منخفضة. التبعيات: S0.

### S2 — مصفوفة التحقق (لا تغيير سلوك)
- تشغيل `bash run_tests.sh` كاملًا مرة واحدة كخط أساس وتسجيل المدة والنتيجة.
- لكل صف من صفوف قائمة الاستلام (64 صفًا): تشغيل اختبار `main` المرشح، وتسجيل النتيجة في `UNIFICATION-LOG.md` وفي عمود الإثبات في `BRANCH-MAPPING.md`.
- أي صف بلا اختبار وبلا إثبات وجود → يُصنّف C ويُضاف إلى S4.
- البوابة: خط أساس أخضر 100% قبل أي تعديل كود.
- المخاطر: لا تغيير كود؛ الوقت فقط (المجموعة الكاملة ثقيلة، تُشغّل مرة واحدة هنا).
- التبعيات: S1.

### S3 — إغلاق B رسميًا (docs)
- سطر mapping لكل فرع B: الفرع والـcommit → موضع التنفيذ الأحدث في `main` → الاختبار المثبت.
- تحديث `INVENTORY-branches.txt` بالقرار النهائي لكل فرع.
- البوابة: `check_versions.py`.
- المخاطر: صفر. التبعيات: S2.

### S4 — منافذ صغيرة (كود، منفذ واحد لكل مرة)
- **C1** `test/responsive-seo-ci`: إضافة `.github/workflows/safe-preview-checks.yml` (فحص فقط، بلا نشر). يحتاج قرارك لأنه ملف workflow.
- **C2** فروق دقيقة تثبتها S2 (أمثلة مرشحة: كتلة `courier-join` في بطاقة المحل، إظهار أدوات السوق، تفاصيل مراجعة الإعلان). كل منفذ: patch صغير + اختبار + لقطة شاشة عند تغيير واجهة.
- **C3** تغطية اختبارات مفقودة: `test_phase92_account_orders.py` ونسخة محدثة من اختبار تحميل الحساب (اختبار فقط، بلا تغيير سلوك).
- لكل منفذ: وسم `unify-s4-<id>`، بوابة = الاختبار المعني + الاختبارات المتأثرة + `py_compile`.
- المخاطر: متوسطة منخفضة. التبعيات: S2 (تحديد القائمة النهائية).

### S5 — منافذ متوسطة (فارغة حاليًا)
لا شيء مرشح بعد. تُفتح فقط إذا كشفت S2 نقصًا وظيفيًا حقيقيًا في ميزة كاملة. كل منفذ هنا بخطة فرعية قبل التنفيذ.

### S6 — قرارات المالك (موقوف حتى جوابك)
- السلة المشتركة: تبقى مؤجلة أو تُضمّن بخطة منفصلة (server.py + shop.py + courier/pharmacy/index + اختباران، ~895 سطرًا).
- أزواج rollback/restore: `restore-before-phase88` / `restore-phase88-updates` / `rollback-phase88-account-loading` — أي حالة هي الصحيحة؟ `main` الحالي هو حالة ما بعد phase88.
- `feature/account-courier-shop-panels` مقابل `hotfix/revert-courier-shop-panel-change`: أي موضع لبطاقة المحل والمندوب هو المطلوب؟

### S7 — الإصدار الموحد
- `FEATURE-CATALOG.md` نهائي: قائمة وظائف واحدة بلا تكرار، كل وظيفة بمالكها في الكود واختبارها.
- تحديث `VERSION` و`static/sw.js` عند أي تغيير واجهة (يحتاج قرارك على الرقم: phase-114؟).
- البوابة الكاملة: `run_tests.sh` + `check_versions.py`.
- ZIP + sha256 + وسم `unified-v2-<sha>` + `UNIFICATION-LOG.md` نهائي.

## 6. خريطة المسارات (للترجمة عند أي منفذ)

| في الفرع القديم | في `main` الحالي |
|---|---|
| `static/index.html` (JS مضمّن) | `static/js/index.js` (+ `shell.js`, `native.js`, `location.js`) |
| `static/admin.html` (JS مضمّن) | `static/js/admin.js` + `static/js/admin-b.js` |
| `static/market.html` | `static/js/market.js` + `static/market-ui.css` + `static/market-enhancements.css` |
| `test_phaseNN_*.py` في الجذر | `tests/test_phaseNN_*.py` |
| `VERSION` + `static/sw.js` cache | نفس الملفين، والقيمة الحالية phase-113 / laqino-v161 |

## 7. بوابة الاختبار

- `bash run_tests.sh`: كل `tests/test_*.py` في عملية منعزلة بمهلة 180 ثانية، `LAQINO_WA_VERIFY=0`، وفشل أي اختبار يوقف البوابة. قائمة الاستثناءات `tests-quarantine.txt` بسقف 0: لا تُضاف اختبارات إليها.
- `python3 check_versions.py`: تطابق `VERSION` مع `sw.js` وفهرس docs.
- للمراحل التوثيقية: `check_versions.py` + `py_compile` بدل المجموعة الكاملة.
- أي اختبار جديد يُضاف إلى `tests/` ويُشغّل ضمن المجموعة، لا خارجه.

## 8. القرارات المطلوبة منك

1. **السلة المشتركة**: تبقى مؤجلة؟ (توصيتي: نعم، وتُغلق كـD موثق.)
2. **أزواج rollback/restore** (ثلاثة فروع): نعتبرها تاريخًا فقط ونغلقها على أساس أن `main` الحالي هو الصحيح؟
3. **بطاقة المحل/المندوب**: `main` الحالي (لوحات `pnls` + طلب الانضمام في الحساب) هو المطلوب، أم موضع فرع `account-courier-shop-panels`؟
4. **workflow الفحص الجديد** `safe-preview-checks.yml` (فحص فقط، بلا نشر): أضيفه أم أتركه خارجًا؟
5. **رقم الإصدار**: أرفع `VERSION` إلى phase-114 مع كاش جديد عند أول تغيير واجهة؟
6. **أرشيف الفروع في المستودع**: أضيف `docs/archive/branches/` أم تريد المستودع بلا أرشيف إضافي؟
7. **تأكيد الحزمة**: `com.tarekmarket.app` ثابتة ولا نلمس `android/` أو التوقيع أو Firebase (مثبت منك 23:40).

## 9. سجل التنفيذ والاستكمال

- `docs/audit/UNIFICATION-LOG.md`: سطر لكل مرحلة ومنفذ (التاريخ، الملفات، الاختبارات، النتيجة، الوسم، sha256 إن وُجد).
- `docs/audit/AUDIT-PROGRESS.md`: الحالة الحالية وأين توقفت الخطة لتُستأنف في تشغيل لاحق.
- `docs/audit/BRANCH-MAPPING.md`: جدول الـ49 بقرارها ودليلها.

## 10. تعريف الاكتمال

1. كل فرع من الـ49 له قرار نهائي A/B/C/D ودليل مكتوب.
2. كل C إما منفذ باختباره أو مغلق بقرارك.
3. `run_tests.sh` و`check_versions.py` خضراوان على `main`.
4. `FEATURE-CATALOG.md` يسرد كل وظيفة مرة واحدة، ولا وظيفتين متعارضتين لنفس الوظيفة.
5. `main` واحد نظيف، بلا push، والفروع البعيدة كما هي.
6. ZIP نهائي + sha256 + وسوم تراجع، وجاهز لترفعْه أنت.

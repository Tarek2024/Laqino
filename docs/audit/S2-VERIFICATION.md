# S2 — مصفوفة التحقق (64 صفًا)

خط الأساس: `main` = `12102ca` (كود مطابق لـ`1c4c4cb`). المصدر: `bash run_tests.sh` كاملًا.

نتيجة البوابة: **TOTAL=200 FAILED=0 QUARANTINED=0**


| المعرف | الفرع | الوظيفة | اختبارات main | النتيجة |
|---|---|---|---|---|
| BR01-F01 | `android-apk-workflow` | بناء debug APK يدوي وإعداد npm | test_phase35_capacitor8.py | PASS |
| BR02-F01 | `audit/local-shops-orders-2026-11-08` | ملاحظات تدقيق دورة طلب المحل | test_phase69_shop_delivery.py<br>test_phase84_shop_order_courier.py<br>test_phase85_shop_cycle.py | PASS |
| BR03-F01 | `codex/market-chat-improvements-2026-10-27` | خصوصية الإعلان المجهول والمحادثة | test_phase4_chat.py<br>test_phase91_market_ui.py | PASS |
| BR03-F02 | `codex/market-chat-improvements-2026-10-27` | تنقل chat وسياق الإعلان وتخطيط السوق وتحمل فشل قسم الرئيسية | test_homepage_resilience.py<br>test_phase91_market_ui.py | PASS |
| BR04-F01 | `debug-registration-flow` | إعادة محاولات التحقق ومنع polling المكرر | test_registration_account_recovery.py<br>test_whatsapp_verify_ui.py | PASS |
| BR04-F02 | `debug-registration-flow` | تفعيل حساب إداري وإعداد كلمة مرور لمرة واحدة | test_registration_account_recovery.py | PASS |
| BR04-F03 | `debug-registration-flow` | سلامة JavaScript لوحة users | test_task3_panels_browser.py | PASS |
| BR05-F01 | `doctor-directory-profile-redesign` | دليل الأطباء بلا سقف قديم وتجديد القائمة | test_phase10_ui.py | PASS |
| BR05-F02 | `doctor-directory-profile-redesign` | ملفات طبيب/معمل وتنقل طبي وresponsive | test_phase10_ui.py<br>test_back_stack_index.py | PASS |
| BR06-F01 | `feature/account-courier-shop-panels` | بطاقة لوحة محل ومكان تقديم المندوب للضيف/المسجل | test_task2_role_cards.py<br>test_task3_panels_browser.py | PASS |
| BR07-F01 | `feature/admin-courier-documents-anytime` | بحث كل المناديب وعرض مستندات عند الطلب | test_courier_documents_ui.py | PASS |
| BR08-F01 | `feature/android-aab-release-prep` | دليل AAB متسق مع build tools | test_phase36_aab_prep.py | PASS |
| BR09-F01 | `feature/bottom-nav-shops-direct-20261112` | تبويب محلات مباشر بدل الخدمات | test_phase11_nav_ui.py<br>test_back_stack_index.py | PASS |
| BR10-F01 | `feature/cart-pharmacy-isolated` | سلة مشتركة وfeature flag وواجهات medicine/rx/products | — | لا اختبار (C3) |
| BR10-F02 | `feature/cart-pharmacy-isolated` | checkout متعدد الصيدليات وdispatch isolation | — | لا اختبار (C3) |
| BR11-F01 | `feature/homepage-campaigns-admin-20261111` | إدارة الحملات وCRUD وصور وصلاحيات | test_home_campaigns.py<br>test_home_campaigns_admin_ui.py | PASS |
| BR11-F02 | `feature/homepage-campaigns-admin-20261111` | تحميل رئيسية resilient وتشخيص/async | test_homepage_contract.py<br>test_homepage_resilience.py<br>test_homepage_settings_resilience.py | PASS |
| BR11-F03 | `feature/homepage-campaigns-admin-20261111` | workflows واختبارات baseline للرئيسية | test_version_consistency.py | PASS |
| BR12-F01 | `feature/homepage-clean-footer-sheet-20261112` | ورقة دعم/شركاء وقانوني وصلاحية رابط الصيدلية | test_phase106_home_footer_sheet.py | PASS |
| BR13-F01 | `feature/market-chat-homepage-improvements` | روابط إعلانات الرئيسية وإجراءات السوق responsive | test_phase_marketplace_ad_management.py<br>test_phase91_market_ui.py | PASS |
| BR14-F01 | `feature/marketplace-ad-management` | إدارة إعلان وتعديل وحالة condition وصلاحيات | test_phase_marketplace_ad_management.py | PASS |
| BR14-F02 | `feature/marketplace-ad-management` | featured ذهبي وترتيب وكاش CSS | test_phase_marketplace_ad_management.py<br>test_phase30_featured.py | PASS |
| BR15-F01 | `feature/smart-app-install-promotion-20261121` | دعوة تثبيت ذكية APK/PWA وظروف الإظهار | test_phase9_release_smoke.py | PASS |
| BR15-F02 | `feature/smart-app-install-promotion-20261121` | دعم رابط APK وCI/توثيق إصدار | test_phase36_aab_prep.py | PASS |
| BR16-F01 | `feature/smart-home-campaign-destinations-20261112` | اختيار وجهات حملة ذكية وdeep link طبي/رفع روشتة | test_home_campaigns.py<br>test_home_campaigns_admin_ui.py | PASS |
| BR17-F01 | `fix-account-loading-root-cause-20261103` | تحميل account وتقليل refresh واستعلامات وفهارس | test_phase95_account_orders_archive.py | PASS |
| BR17-F02 | `fix-account-loading-root-cause-20261103` | حالة profile/metadata عند التنقل | test_registration_account_recovery.py<br>test_phase95_account_orders_archive.py | PASS |
| BR18-F01 | `fix-market-publish-clothing-price` | سعر الملابس وحفظ route النشر أثناء rerender | test_phase_marketplace_ad_management.py | PASS |
| BR19-F01 | `fix-phase88-delivery-card-refresh` | تحديث كارت الطلب بعد الإنشاء وتقدم الحالة | test_phase95_account_orders_archive.py | PASS |
| BR20-F01 | `fix/chat-contrast-market-publish-page-v115` | تباين chat وصفحة نشر مستقلة | test_phase_marketplace_ad_management.py<br>test_phase4_chat.py | PASS |
| BR21-F01 | `fix/direct-login-cta-main` | زر تسجيل دخول التوصيل يفتح auth | test_phase44_auth_separation.py | PASS |
| BR22-F01 | `fix/featured-marketplace-ad-display` | التمييز الإداري والترتيب وشارة الإعلان | test_phase_marketplace_ad_management.py<br>test_phase30_featured.py | PASS |
| BR23-F01 | `fix/home-dark-mode-only` | ألوان كروت الرئيسية dark فقط | test_phase91_market_ui.py | PASS |
| BR24-F01 | `fix/home-install-button-clear-mascot-gap` | موضع زر التثبيت وعدم تغطية الماسكوت | test_phase9_release_smoke.py | PASS |
| BR25-F01 | `fix/home-market-ad-direct-link` | رابط native مباشر لإعلان الرئيسية | test_phase_marketplace_ad_management.py | PASS |
| BR26-F01 | `fix/home-market-ad-navigation` | روابط وإعلانات رئيسية responsive | test_phase_marketplace_ad_management.py<br>test_phase91_market_ui.py | PASS |
| BR27-F01 | `fix/market-actions-final-v111` | أزرار السوق ظاهرة وإزالة metadata زائد | test_phase_marketplace_ad_management.py<br>test_phase32_souq_card_opens.py | PASS |
| BR28-F01 | `fix/market-admin-review-details` | تفاصيل وصور وlabels لمراجعة إعلان الأدمن | test_phase_marketplace_ad_management.py | PASS |
| BR29-F01 | `fix/market-card-clean-meta-v112` | بيانات الناشر فقط وروابط الرئيسية وcache مدمج | test_phase_marketplace_ad_management.py<br>test_phase32_souq_card_opens.py | PASS |
| BR30-F01 | `fix/market-controls-visibility-cache-v110` | إظهار أزرار السوق وكسر cache CSS القديم | test_phase91_market_ui.py | PASS |
| BR31-F01 | `fix/market-home-images-add-listing-featured-guard` | صورة إعلان الرئيسية واختصار النشر وfeatured strict | test_phase_marketplace_ad_management.py | PASS |
| BR32-F01 | `fix/phase109-authenticated-support-sheet` | منع ReferenceError في support sheet للمسجل | test_phase106_home_footer_sheet.py | PASS |
| BR33-F01 | `fix/publish-navigation-cleanup-v116` | الخروج من publish mode من تبويب السوق وتنظيف explainer | test_phase_marketplace_ad_management.py<br>test_phase11_nav_ui.py | PASS |
| BR34-F01 | `hotfix/revert-courier-shop-panel-change` | التراجع عن موضع المندوب وبطاقة shop السابقة | test_task2_role_cards.py | PASS |
| BR35-F01 | `polish-doctor-lab-profiles-review` | تحسين header ملفات طبيب/معمل وSpace keyboard | test_phase10_ui.py | PASS |
| BR36-F01 | `provider-profiles-3d-phase1` | هوية 3D وتفاعل كارت المعمل وفصل زر التواصل | test_phase10_ui.py | PASS |
| BR37-F01 | `restore-before-phase88` | إعادة server/docs/cache إلى قبل phase88 | test_phase95_account_orders_archive.py | PASS |
| BR38-F01 | `restore-phase88-updates` | استعادة server/docs/cache قبل rollback | test_phase95_account_orders_archive.py | PASS |
| BR39-F01 | `review/account-orders-archive-20261111` | فصل الطلبات الحالية/السابقة وحفظ state | test_phase95_account_orders_archive.py | PASS |
| BR39-F02 | `review/account-orders-archive-20261111` | اختبار archive وتشغيله في CI | test_phase95_account_orders_archive.py | PASS |
| BR40-F01 | `review/account-orders-archive-phase94-20261111` | تنظيم حالي/سابق للطلبات في الحساب | test_phase95_account_orders_archive.py | PASS |
| BR41-F01 | `review/account-orders-history-20261111` | تجميع سجل طلبات التوصيل وheading | test_phase95_account_orders_archive.py | PASS |
| BR41-F02 | `review/account-orders-history-20261111` | اختبار phase92 ودمجه في CI | — | لا اختبار (C3) |
| BR42-F01 | `review/regression-audit-2026-10-28` | وثيقة تدقيق regression فقط | test_phase_marketplace_ad_management.py | PASS |
| BR43-F01 | `rollback-phase88-account-loading` | استعادة rendering سابق وحذف اختبار88 القديم | test_phase95_account_orders_archive.py<br>test_phase96_delivery_unchanged.py | PASS |
| BR44-F01 | `safe-courier-region-admin-phase67` | تحرير مناطق المندوب admin وهرمية active | test_phase67_courier_region_admin.py | PASS |
| BR45-F01 | `safe/responsive-seo-review` | responsive لكل الصفحات | test_phase17_responsive_ui.py<br>test_task3_panels_browser.py | PASS |
| BR45-F02 | `safe/responsive-seo-review` | SEO/robots/sitemap/noindex/legal metadata | test_phase9_release_smoke.py | PASS |
| BR46-F01 | `test/phase71-shops-m6` | وثيقة توافق shops phase71 فقط | test_phase70_shops_browse.py<br>test_phase71_shops_hardening.py | PASS |
| BR47-F01 | `test/responsive-seo-ci` | workflow checks غير ناشر | test_version_consistency.py | PASS |
| BR47-F02 | `test/responsive-seo-ci` | responsive/SEO/وثائق موروثة | test_phase17_responsive_ui.py | PASS |
| BR48-F01 | `tests/align-legacy-suite-main` | مواءمة اختبار مستندات المندوب والتنقل الطبي | test_courier_documents_ui.py<br>test_phase12_home_ui.py | PASS |
| BR49-F01 | `ui/home-integrated-ad-mascot-20261111` | حملات مدمجة وماسكوت وصور وحركة | test_home_campaigns.py<br>test_homepage_contract.py | PASS |
| BR49-F02 | `ui/home-integrated-ad-mascot-20261111` | تشخيص وasync واختبارات/وثائق رئيسية | test_homepage_resilience.py<br>test_homepage_settings_resilience.py | PASS |

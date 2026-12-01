# FEATURE-CATALOG — قائمة الوظائف القانونية في main

الغرض: مرجع واحد يمنع تكرار الوظائف أو تعارض تنفيذين لنفس الوظيفة. كل صف = وظيفة واحدة، لها تنفيذ قانوني واحد واختبارات تثبتها.

- عمود «التنفيذ القانوني» = الملف الذي فيه الكود الفعلي.
- عمود «شيم/توافق» = ملف بقي للتوافق فقط ويعيد تصدير نفس كائن الوحدة (`sys.modules` alias)، فلا يوجد تنفيذ ثانٍ. مؤكد بالكود: `account.py`, `fcm.py`, `bulk_import.py`, `overview.py`, `gsearch.py`, `lsocial.py` كلها شيم إلى `domains/`.
- workflows الأندرويد الثلاثة قائمة ولم تُعدّل؛ «لا workflow إضافي» تعني لا ملف جديد ولا تعديل، لا حذف القائم.
- خط الأساس: `main` بعد S4. لا تنفيذ ثانٍ لأي صف؛ الفروع التي كررت أي صف مغلقة في `docs/audit/BRANCH-MAPPING.md`.

| # | الوظيفة | التنفيذ القانوني | شيم/توافق | الاختبارات المثبتة |
|---|---|---|---|---|
| 1 | تسجيل حساب وتحقّق واتساب | `server.py (register/login/verify)، static/js/register.js` | domains/account.py (account.py شيم) | test_phase44_auth_separation, test_registration_account_recovery, test_register_limit, test_whatsapp_verify |
| 2 | جلسات وصلاحيات وأمان | `server.py (sessions/throttle/headers)، Caddyfile` | — | test_phase11_security, test_phase34_permissions, test_phase31_hardening, test_phase30_login_lockout |
| 3 | استعادة كلمة المرور | `server.py`، `static/js/index.js` | — | test_password_reset |
| 4 | حذف الحساب | `server.py`، `static/js/index.js` | — | test_phase32_delete_account, test_phase39_delete_with_avatar |
| 5 | حساب المستخدم وطلباته (حالي/سابق) | `static/js/index.js (acctFull/mine/pastOrders)` | — | test_phase92_account_orders, test_phase95_account_orders_archive |
| 6 | التوصيل: إنشاء طلب وبحث مندوب وأجرة | `provider_delivery.py، server.py (/delivery/*)` | — | test_phase22_delivery_cycle, test_phase25_fare, test_phase27_customer_offer, test_phase10_dispatch, test_phase96_delivery_unchanged |
| 7 | التوصيل: تتبع مباشر وحالات | `static/js/index.js، static/js/courier.js، notif.py` | — | test_phase26_live_tracker_browser, test_phase22_location, test_phase9_location_resolution |
| 8 | دورة حياة المندوب ومستنداته ومحفظته | `server.py، static/js/admin.js، static/js/courier.js` | — | test_phase16_courier_accounts, test_phase16_courier_wallet, test_phase16_topup_safeguards, test_phase16_wallet_adjust, test_phase38_courier_profile, test_courier_documents |
| 9 | المحلات: كتالوج وصور وهوية | `shops.py، static/js/shop.js، static/js/shops.js` | — | test_phase66_shops, test_phase68_shop_items, test_phase82_shop_images, test_phase83_shop_identity, test_phase70_shops_browse, test_phase71_shops_hardening |
| 10 | المحلات: طلبات ومندوب المحل وإحصاءات | `shop_delivery.py، shop_delivery_stats.py` | — | test_phase69_shop_delivery, test_phase84_shop_order_courier, test_phase85_shop_cycle, test_phase79_shop_delivery_stats, test_phase86_customer_bill |
| 11 | المحلات: لوحة المحل واستيراد الكتالوج | `shop_bulk_import.py، static/js/shop.js` | — | test_phase67_shops_admin, test_phase68_shop_panel, test_shop_bulk_import, test_shop_categories |
| 12 | السوق: نشر وإعلانات وإدارة | `market.py، static/js/market.js` | — | test_phase_marketplace_ad_management, test_phase91_market_ui, test_phase30_featured, test_phase32_souq_card_opens |
| 13 | السوق: مراجعة إدارية وتصنيفات | `server.py (/api/admin/*)، static/js/admin.js، market_seed.py` | — | test_phase9_admin_cats, test_phase11_categories, test_phase22_expiry_categories |
| 14 | المحادثات والخصوصية | `chat.py` | — | test_phase4_chat, test_phase4_chat_ui, test_step1_chat_images |
| 15 | الروشتة: رفع وتوزيع وعروض واستلام | `rx.py، static/js/pharmacy.js` | — | test_phase3_rx, test_phase52_rx_auto_distribution_integration, test_phase53_rx_broadcast_accept, test_phase62_rx_quote_cards, test_phase49_rx_upload_limits, test_phase58_rx_optional_delivery |
| 16 | المنتجات وطلبات الصيدلية | `products.py، product_orders.py` | — | test_phase87_product_orders, test_phase2_products |
| 17 | الطبي: أطباء ومعامل وتنقل | `server.py (/medical/*, /doctors, /labs)، static/js/index.js` | — | test_phase10_doctors, test_phase11_labs, test_phase46_medical_ui, test_phase35_med_top |
| 18 | الرئيسية وشرائحها وحملاتها | `server.py (home-sections, home_campaigns)، static/js/index.js` | — | test_phase18_home_sections, test_home_campaigns, test_homepage_contract, test_homepage_resilience |
| 19 | إدارة الحملات ووجهاتها | `static/js/admin.js، server.py` | — | test_home_campaigns_admin_ui, test_homepage_settings_resilience |
| 20 | الإشعارات: Web Push وFCM وجرس | `notif.py، static/notif.js` | domains/fcm.py (fcm.py شيم) | test_notifications, test_phase90_fcm, test_phase4_sw_push, test_task4_notif_bell |
| 21 | العمال الخلفيون والمهام المجدولة | `server.py، rx.py، notif.py` | — | test_phase6_rx_claim_worker, test_phase13_rx_worker_lease, test_phase8_rx_claim_concurrency |
| 22 | لوحة الإدارة والمراجعة والمحافظ | `static/js/admin.js، static/js/admin-b.js، server.py (/api/admin/*)` | — | test_phase15_admin_nav, test_phase16_admin_courier_wallet, test_phase17_admin_claim_toggle, test_task6_admin_notifs |
| 23 | المناطق والنطاق الجغرافي | `domains/regions.py، server.py` | — | test_phase45_region_scope, test_phase67_courier_region_admin, test_phase9_region_fixes |
| 24 | الملفات والرفع والاستيراد | `server.py (/files)، static/js/index.js` | domains/bulk_import.py (bulk_import.py شيم) | test_phase50_upload_quota, test_phase23_import, test_phase16_images |
| 25 | الخدمات العامة والطلبات الاجتماعية | `svc.py، static/js/index.js` | domains/lsocial.py (lsocial.py شيم) | test_phase11_services, test_step2_service_requests, test_phase34_my_requests |
| 26 | PWA وservice worker والتثبيت | `static/sw.js، static/app-install-prompt.js، static/manifest.webmanifest` | — | test_deploy, test_phase21_app_shell |
| 27 | SEO والفهرسة | `static/robots.txt، static/sitemap.xml، رؤوس الصفحات` | — | test_seo_metadata |
| 28 | الصفحات القانونية والتواصل | `static/contact.html، privacy.html، terms.html، delete-account.html` | — | test_phase33_contact |
| 29 | ترحيلات قاعدة البيانات والمخطط | `server.py (init/migrations)` | — | test_phase16_migration, test_phase47_rx_schema_migration, test_setup_initial |
| 30 | سجل التدقيق الإداري | `server.py (/api/admin/audit)` | — | test_phase14_hardening |
| 31 | الأندرويد والتغليف (Capacitor، APK/AAB) | `android/، .github/workflows/android-apk.yml، android-release-aab.yml، android-deps-preflight.yml` | — | test_phase35_capacitor8, test_phase36_aab_prep |
| 32 | النسخ الاحتياطي والاستعادة | `backup_restore.py` | — | test_backup_restore |
| 33 | النظرة العامة والإحصاءات | `server.py (/overview)، static/js/admin.js` | domains/overview.py (overview.py شيم) | test_phase7_overview |
## ما لا يدخل القائمة

- `feature/cart-pharmacy-isolated` (سلة مشتركة بين الصيدليات): غير موجودة، ومؤجلة بقرار المالك.
- أزواج `restore-before-phase88` / `restore-phase88-updates` / `rollback-phase88-account-loading` / `hotfix/revert-courier-shop-panel-change`: تاريخ فقط؛ `main` الحالي هو المعتمد.
- أي workflow إضافي: لا يوجد ولا يُضاف إلا بقرار مالك؛ المقترح في `docs/audit/PROPOSAL-safe-preview-checks.md`.


## ملحق: اختبارات موجودة خارج هذا الجدول

اختبارات تغطي تفاصيل داخل الوظائف أعلاه (أو اختبارات تاريخية) ولم أُسندها لصف واحد، حتى لا أدّعي تغطية كاملة:

test_back_stack_index, test_back_stack_pages, test_courier_documents_ui, test_docker_modules, test_exchange, test_exchange_browser, test_native_back_guard, test_phase1, test_phase106_home_footer_sheet, test_phase10_push, test_phase10_ui, test_phase11_labs_ui, test_phase11_nav_ui, test_phase11_rx_no_pharmacy_notification, test_phase11_search_ui, test_phase11_services_ui, test_phase12_home_ui, test_phase12_rx_full_quote_closes_claim, test_phase13_window_ids, test_phase14_rx_deadline_notifications, test_phase15_rx_medical_push, test_phase16_compat, test_phase16_ui_browser, test_phase17_responsive_ui, test_phase1_search, test_phase2, test_phase20_ui_polish, test_phase22_location_browser, test_phase23_import_browser, test_phase25_fare_browser, test_phase27_customer_offer_browser, test_phase28_commission_and_delivery, test_phase3, test_phase30_fts_search, test_phase30_push_resume, test_phase33_replies_sorted, test_phase36_notif_opens_request, test_phase4, test_phase40_provider_delivery, test_phase40_provider_delivery_browser, test_phase47_rx_missing_items, test_phase4_browser, test_phase5, test_phase51_missing_search_photo_ui, test_phase55_rx_auto_complete, test_phase56_rx_hide_partial, test_phase56_rx_missing_item_search, test_phase56_rx_send_mode, test_phase56_rx_whole_redistribute, test_phase57_pharmacy_governorate, test_phase57_rx_admin_browser, test_phase57_rx_legacy_respond, test_phase57_rx_partial_rounds, test_phase59_rx_hide_leaks, test_phase59_rx_notif_dedupe, test_phase5_services, test_phase6, test_phase61_pharmacy_mobile_layout, test_phase64_rx_hide_partial_when_full, test_phase64_step1_replied_card, test_phase64_step2_kpi_tiles, test_phase64_step3_deeplink, test_phase69_shop_orders_ui, test_phase6_provider_accounts, test_phase6b_ratings, test_phase7, test_phase74_pd_m1, test_phase75_pd_m2, test_phase76_pd_m3, test_phase77_pd_m4, test_phase7_rx_notifications, test_phase8, test_phase82_step1, test_phase83_step2, test_phase89_hotfix_orders_list, test_phase8_fcm, test_phase8_native_browser, test_phase8b_listing_social, test_phase9, test_phase9_close_orders, test_phase9_close_orders_ui, test_phase9_contact, test_phase9_courier_ui, test_phase9_fixes, test_phase9_limits, test_phase9_medical_delivery, test_phase9_release_smoke, test_phase9_step4_ui, test_step1_chat_images_browser, test_step2_service_requests_browser, test_step3_quotes, test_step3_quotes_browser, test_step4_rx, test_step4_rx_browser, test_step5_ratings, test_step5_ratings_browser, test_step7_notifs, test_task2_role_cards, test_task3_panels_browser, test_version_consistency, test_whatsapp_verify_ui

الإجمالي: 202 ملف اختبار في `tests/`، منها 101 مذكور في الجدول و101 في هذا الملحق.

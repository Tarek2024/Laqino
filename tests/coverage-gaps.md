# تغطية ناقصة — ملفات محتاجة playwright مش متسطّب في بيئة المراجع

المراجع الأول شغّل السويب الكامل (376 ملف) على بيئة من غير مكتبة `playwright`، فالملفات دي
وقفت عند `ModuleNotFoundError: No module named 'playwright'` — مش فشل في المنتج.

في بيئة مهندس الدمج المكتبة متسطّبة (`playwright 1.52.0` + Chromium)، فالملفات دي بتشتغل
فعليًا هناك، ونتيجتها في تقرير البوابة النهائي. السجل هنا للتغطية بس: أي بيئة بلا playwright
لازم تعتبر الملفات دي **غير مغطّاة**، مش حمرا.

| # | الملف | السبب |
|---|---|---|
| 1 | tests/test_phase35_med_top.py | playwright مش متسطّب في بيئة المراجع |
| 2 | tests/test_phase83_shop_identity.py | playwright مش متسطّب في بيئة المراجع |
| 3 | tests/test_phase84_shop_order_courier.py | playwright مش متسطّب في بيئة المراجع |
| 4 | tests/test_phase85_shop_cycle.py | playwright مش متسطّب في بيئة المراجع |
| 5 | tests/test_phase86_customer_bill.py | playwright مش متسطّب في بيئة المراجع |
| 6 | tests/test_phase87_product_orders.py | playwright مش متسطّب في بيئة المراجع |
| 7 | tests/test_phase91_market_ui.py | playwright مش متسطّب في بيئة المراجع |
| 8 | tests/test_phase32_souq_card_opens.py | playwright مش متسطّب في بيئة المراجع |
| 9 | tests/test_phase33_replies_sorted.py | playwright مش متسطّب في بيئة المراجع |
| 10 | tests/test_phase34_my_requests.py | playwright مش متسطّب في بيئة المراجع |
| 11 | tests/test_phase36_notif_opens_request.py | playwright مش متسطّب في بيئة المراجع |
| 12 | tests/test_phase4_chat.py | playwright مش متسطّب في بيئة المراجع |

ملاحظة: الملفات اللي فيها جزء API + جزء متصفح (زي 83 و91) بيكمّل جزء الـAPI فيها قبل ما يوصل
للمتصفح، فالفشل عند المراجع كان عند سطر المتصفح، والفحوصات اللي قبله كانت بتعدّي.
| 13 | tests/test_phase95_account_orders_archive.py | playwright مش متسطّب في بيئة المراجع |

الملفات دي كلها فيها guard دلوقتي (قرار 9 ديسمبر 2026): لو `playwright` مش متسطّب، كل ملف بيطبع
`SKIP browser checks (playwright not installed)` وبيخرج بكود 0 — تغطية ناقصة معلنة، مش فشل صامت.

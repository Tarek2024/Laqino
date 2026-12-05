# خريطة «طلب المندوب من مؤسسة» في main (قراءة كاملة من الفرع main = bef0217)

كل ما في هذا الملف مأخوذ من كود main نفسه: `provider_delivery.py`، `shop_delivery.py`، `server.py`، `static/pdelivery.js`، `static/js/shop.js`، `static/pdelivery-admin.js`، والاختبارات `tests/test_phase40_provider_delivery.py`، `test_phase74_pd_m1.py`، `test_phase75_pd_m2.py`، `test_phase76_pd_m3.py`، `test_phase77_pd_m4.py`، `test_phase69_shop_delivery.py`، `test_phase79_shop_delivery_stats.py`.

## 1) الملفات ومن يملك ماذا

| ملف | مسؤوليته |
|---|---|
| `provider_delivery.py` | كل دورة «الصيدلية تطلب مندوب»: الإنشاء، القائمة، لوحة المتابعة، «تم التسليم» اليدوي، إعدادات الإدارة، لوحة إدارة لكل الصيدليات. |
| `shop_delivery.py` | نفس الشيء للمحلات (`shop_pickup`) + طلب العميل من المحل (`shop_order`). يعيد استخدام دوال `provider_delivery` (`timing`, `EVSQL`, `ACTIVE`, `MAX_OPEN`, `norm_phone`). |
| `server.py` | دورة المندوب العامة: المتاح، القبول، تغيير الحالة، التخلّي، المحفظة والعمولة، وتتابع الطلب من جهة العميل (قائمة/أجرة/تأكيد/إلغاء/اعتراض/تقييم). يوجّه `/api/provider/*` إلى `provider_delivery.handle` (سطر 980). |
| `static/pdelivery.js` | واجهة الويب للصيدلية: زر «اطلب دليفري» + قائمة المتابعة + «تم التسليم». |
| `static/js/shop.js` | نفس الشيء للمحل. |
| `static/pdelivery-admin.js` / `pdelivery-admin-dash.js` | مفاتيح الإدارة + لوحة إدارة الطلبات. |

## 2) الجداول والأعمدة

- `delivery_orders` هو الجدول الوحيد للطلبات. عمود `origin_type` يميّز النوع: `NULL` = طلب عادي، `provider_pickup` = صيدلية، `shop_pickup` = محل، `shop_order` = عميل بيطلب من محل، (`product_orders.ORIGIN` = طلب منتجات من صيدلية).
- أعمدة يضيفها `provider_delivery.install`: `origin_type`, `pd_cust_phone`, `pd_cust_norm`, `pd_price`, `pd_note`.
- `order_events(order_id, actor_id, from_status, to_status, at)` = تاريخ الحالات (كل الانتقالات).
- `order_offers` = عرض الطلب على مندوب بعينه (offered/expired/accepted/rejected/lost).
- `wallet_entries(kind='commission'|'reversal', ref_type='order', ref_id=order_id, amount سالب)` = العمولة المحصّلة. `UNIQUE(kind,ref_type,ref_id)` + `INSERT OR IGNORE` = عمولة واحدة لكل طلب.
- `shop_delivery_links(order_id, shop_id, kind, items_json, items_total, note, shop_status, shop_accepted_at, shop_ready_at)` = ربط طلب المحل بالمحل (وليس للصيدلية).
- `providers.delivery_enabled` (افتراضي 1) = مفتاح لكل صيدلية على حدة.

## 3) المفاتيح (settings) الافتراضية

| المفتاح | الافتراضي | المعنى |
|---|---|---|
| `provider_delivery_enabled` | `0` (مطفي) | يفتح/يقفل **الإنشاء** فقط. القوائم واللوحات تفضل شغالة والتاريخ مقروء. |
| `provider_delivery_commission` | `0` | عمولة ثابتة تُخصم من محفظة المندوب (0 = مجانية). |
| `provider_delivery_late_minutes` | `45` | حد التأخير لمرحلة التوصيل (من الاستلام للتسليم) بالدقائق؛ 0 = بلا إنذار. |
| `shop_delivery_enabled` | `0` | نفس الشيء للمحلات، ويشترط كذلك `shops_enabled`. |
| `shop_delivery_commission` | `0` | عمولة طلبات «المحل يطلب مندوب» فقط. |
| `shop_delivery_late_minutes` | 45 | حد التأخير للمحلات. |

## 4) كل الـ endpoints

### 4.1 الصيدلية (provider_delivery.py)

| المسار | الميثود | مين يقدر | بيرجّع |
|---|---|---|---|
| `/api/provider/delivery-request` | POST | صيدلية معتمدة (`providers.status='approved'`) | `{id, status:'searching'}` 201. لو نفس `request_key` رجّع `{id, status, duplicate:true}` 200. |
| `/api/provider/delivery-requests` | GET | نفسها | `{enabled, late_minutes, items:[...]}` — آخر 20 طلبًا لهذه الصيدلية بحقول: id, status, dropoff_text, pd_cust_phone, pd_price, pd_note, created_at, updated_at, courier_name, courier_phone, وأزمنة محسوبة (accepted_at, picked_at, heading_customer_at, delivered_at, accept_secs, pickup_secs, leg_secs, total_secs, late, fast, delivered_by, legacy, abandons). `courier_phone` يظهر أثناء نشاط الطلب فقط. |
| `/api/provider/delivery-requests/<id>/delivered` | POST | صيدلية معتمدة، صاحبة الطلب | `{id, status:'completed'}` — مسموح فقط من `picked_up` أو `heading_customer`، ولا يشترط المفتاح العام. |
| `/api/provider/delivery-dashboard` | GET | صيدلية معتمدة | ملخص + قائمة + فلتر تاريخ (`range=today|week|month|all` أو `from`/`to`) + `repeat_today` و`regular_month` (أرقام عملاء متكررة) + `has_more`/`before` للترقيم. لا يشترط المفتاح العام. |
| `/api/provider/delivery-order?id=` | GET | صيدلية معتمدة | طلب واحد + `events` (من/إلى/at/by=pharmacy|courier|system) + `courier_phone` أثناء النشاط. |
| `/api/provider/delivery-search?phone=` أو `?courier=` | GET | صيدلية معتمدة | بحث برقم عميل (مُطبَّع) مع عدّادات اليوم/الشهر/الإجمالي، أو باسم/رقم مندوب (رقم كامل فقط) مع ملخص. |
| `/api/provider/delivery-export` | GET | صيدلية معتمدة | CSV (بـ BOM، وحماية من معادلات Excel). |

### 4.2 الإدارة

| المسار | الميثود | مين | بيرجّع |
|---|---|---|---|
| `/api/admin/provider-delivery` | GET | admin فقط | `{enabled, commission, late_minutes}` |
| `/api/admin/provider-delivery` | POST | admin فقط | يضبط المفاتيح الثلاثة. يرفض enabled غير boolean، عمولة سالبة/أكبر من 100000/nan، late خارج 0..1440. |
| `/api/admin/provider-delivery/dashboard` | GET | admin فقط | ملخص كل الصيدليات + ترتيب صيدليات + ترتيب مناديب (بمن تخلّى فعلًا) + نسب إلغاء/تأخير + عمولة صافية + تنبيهات (رقم عميل عند صيدولتين+، مندوب تخلّى 3+). `sort=orders|cancel|late|commission`. |
| `/api/admin/provider-delivery/export` | GET | admin فقط | CSV لكل الصيدليات مع العمولة المحصّلة. |

### 4.3 المحلات (shop_delivery.py) — نفس المنطق

| المسار | الميثود | مين | ملاحظة |
|---|---|---|---|
| `/api/owner/shops/<id>/delivery-request` | POST | مالك المحل المعتمد | ينشئ `shop_pickup` + صف في `shop_delivery_links`. نفس حدود الصيدلية. |
| `/api/owner/shops/<id>/delivery-requests` | GET | مالك المحل | نفس حقول قائمة الصيدلية، و`delivered_by` بتصير `shop`. |
| `/api/owner/shops/<id>/delivery-requests/<oid>/delivered` | POST | مالك المحل | «تم التسليم» يدويًا، بعد الاستلام فقط. |
| `/api/owner/shops/<id>/orders` (+ `accept`/`ready`/`reject`) | GET/POST | مالك المحل | دورة طلب العميل من المحل (`shop_order`) — لا علاقة لها بطلب المندوب. |
| `/api/admin/shop-delivery` | GET (admin/staff) / POST (admin) | | مفاتيح المحلات. |

### 4.4 دورة المندوب والعميل (server.py) — مشتركة لكل الأنواع

| المسار | الميثود | مين | ملاحظة |
|---|---|---|---|
| `/api/courier/online` | POST | مندوب | `{online:bool}` = «مستقبل طلبات». |
| `/api/courier/heartbeat` | POST | مندوب | يجدد الاتصال فقط. |
| `/api/courier/available` | GET | مندوب متصل | يعرض الطلبات في نطاق منطقته (+المجاورة بعد التوسّع) اللي **رصيده الحر يغطي عمولتها**، وينشئ `order_offers`. |
| `/api/courier/orders/<id>/accept` | POST | مندوب | `counter` للطلب العادي. لطلبات المؤسسات: `fare_status='approved'` مباشرة وبلا أجرة. |
| `/api/courier/orders/<id>/fare` | POST | مندوب | للطلب العادي فقط. على طلب مؤسسة = 409. |
| `/api/courier/orders/<id>/status` | POST | المندوب الحالي | `{to:...}` ويُفحص التسلسل. |
| `/api/courier/orders/<id>/release` | POST | المندوب الحالي | تخلّي قبل الاستلام فقط → يرجع searching. |
| `/api/courier/orders` | GET | مندوب | طلباته، ومعها `pd_cust_phone/pd_price/pd_note` لطلبات المؤسسات **أثناء نشاطها فقط**. |
| `/api/courier/wallet` | GET | مندوب | الرصيد (بما فيه الحر). |
| `/api/courier/topups` + `/api/admin/topups/<id>/review` | POST | مندوب / admin | شحن المحفظة (لازم قبل قبول طلب بعمولة). |
| `/api/delivery/orders` | GET | العميل (أو الصيدلية/المحل بصفتهما صاحب الطلب) | كل طلباته. |
| `/api/delivery/orders/<id>/fare/approve|reject` | POST | صاحب الطلب | للطلب العادي (`fare_status='proposed'`) فقط. |
| `/api/delivery/orders/<id>/cancel` | POST | صاحب الطلب | من `searching/assigned/heading_pickup` فقط. **دي الطريقة اللي الصيدلية تلغي بيها طلبها.** |
| `/api/delivery/orders/<id>/confirm` | POST | صاحب الطلب | من `awaiting_confirmation` فقط (لا تُستخدم في طلبات المؤسسات). |
| `/api/delivery/orders/<id>/dispute` / `/rate` | POST | صاحب الطلب | اعتراض/تقييم. |

## 5) حالات الطلب ومن يحرّكها (طلب المؤسسة)

`searching` (الإنشاء) → `assigned` (قبول المندوب) → `heading_pickup` (المندوب) → `picked_up` (المندوب، **هنا تُحصّل العمولة**) → `heading_customer` (المندوب) → `completed` (المندوب، أو الصيدلية/المحل يدويًا من `picked_up`/`heading_customer`).
- `cancelled`: صاحب الطلب من `searching/assigned/heading_pickup`، أو المندوب بـ release (يرجع `searching` مش إلغاء).
- لا يوجد `awaiting_confirmation` ولا رمز تسليم في طلبات المؤسسات — الطلب يقفل عند التسليم للعميل.
- الانتقالات مقيّدة بـ `provider_delivery.NEXT`؛ أي قفزة = 409، وأي تغيير بعد الإغلاق = 409.

## 6) الأجرة في كل حالة

| النوع | من يحدد الأجرة | هل فيه تفاوض؟ |
|---|---|---|
| طلب عادي (`origin_type NULL`) | المندوب يقترح أجرة المنطقة (أو يعدّلها) → العميل يوافق → `approved` | نعم |
| طلب عميل من محل (`shop_order`) | نفس الطلب العادي (أجرة المنطقة ثابتة، والمندوب يقترح ويوافق العميل) | نعم |
| صيدلية تطلب مندوب (`provider_pickup`) | لا أجرة في main: `fee=0` مثبّتة في كود الإنشاء، و`fare_status='approved'` من الإنشاء (تفاصيل في القسم 12) | لا، خالص |
| محل يطلب مندوب (`shop_pickup`) | نفس الشيء: `fee=0`, `approved` | لا |

## 7) العمولة

- تُحسب وقت الإنشاء: `comm_type='fixed'`, `comm_value = settings.provider_delivery_commission` (أو `shop_delivery_commission` للمحل)، وتُخزَّن في `delivery_orders.commission`.
- تُخصم مرة واحدة عند **`picked_up`** (الاستلام من المؤسسة) كقيد سالب في `wallet_entries`؛ `charge_commission` idempotent فلا تُخصم مرتين عند التسليم أو التأكيد.
- الطلب العادي يُحصَّل عند `completed`/`awaiting_confirmation`.
- حارس مسبق: المندوب لا يستطيع قبول طلب عمولته أكبر من رصيده الحر (402)، والطلب لا يُعرض له أصلًا في `/courier/available`.
- لو المفتاح اتقفل بعد الإنشاء، العمولة المخزّنة تفضل زي ما هي.

## 8) الحدود والحمايات

- الإنشاء: مفتاح عام + `providers.delivery_enabled` + صيدلية معتمدة.
- سقف 10 طلبات مفتوحة لكل صاحب طلب (429).
- `request_key` إجباري عمليًا لمنع التكرار (ضغطة مزدوجة = نفس الطلب).
- `dropoff_text` اختياري في main (حتى لو فاضي)، حتى 300 حرف؛ رقم العميل يُطبَّع وإلا 400؛ السعر 0..1000000؛ الملاحظة حتى 500 حرف.
- منطقة: منطقة الصيدلية لو مفعّلة، وإلا المنطقة الافتراضية، وإلا 400.
- المندوب: لازم متصل + معتمد + ليس صاحب الطلب + رصيد كافٍ.
- عرض البيانات: `pd_cust_norm` و`courier_id` لا يُرجَعان في لوحات الصيدلية (`_public`)، ورقم المندوب يظهر أثناء النشاط فقط.

## 9) مين بيشوف إيه

- **الصيدلية**: قائمتها من `/provider/delivery-requests` (+ اللوحة والتصدير والبحث)، الحالة، اسم المندوب ورقمه أثناء النشاط، أزمنة القبول/الاستلام/التسليم، التأخير، السعر والملاحظة اللي كتبتها هي.
- **المندوب**: الطلب في المتاح، وبعد القبول: اسم الصيدلية وعنوانها + رقم العميل والسعر والملاحظة طول ما الطلب نشط.
- **العميل**: لا يرى طلب المؤسسة (هو ليس صاحب الطلب) — الطلب ملك الصيدلية. عميل طلب المؤسسة نفسه لا يدخل التطبيق هنا.

## 10) الموجود في main وغير موصول بتطبيق فلاتر

1. قائمة طلبات الصيدلية `/provider/delivery-requests` — التطبيق بيقرأ `/provider/deliveries` (مسار مختلف تمامًا: طلبات العملاء اللي جاية من ردود الصيدلية في `medical_delivery_links`).
2. زر «اطلب مندوب» نفسه — موجود في واجهة الويب (`static/pdelivery.js`) ومش موجود في التطبيق.
3. لوحة متابعة الصيدلية (ملخص/فلتر تاريخ/بحث/تصدير) ولوحة الإدارة بالكامل — ويب فقط.
4. «تم التسليم» اليدوي — ويب فقط.
5. نفس الشيء للمحل: `/owner/shops/<id>/delivery-request(s)` موجودة، والتطبيق بيستخدم مسار طلب العميل من المحل فقط.

## 11) الاختبارات اللي تغطي الجزء ده

`test_phase40_provider_delivery.py` (الإنشاء، الصلاحيات، القبول المباشر، منع التفاوض، التخلّي، الإلغاء، العمولة عند الاستلام، حد 10، إطفاء المفتاح)، `test_phase40_provider_delivery_browser.py`، `test_phase74_pd_m1.py` (رقم العميل/السعر/الملاحظة)، `test_phase75_pd_m2.py` (4 مراحل حتى التسليم، «تم التسليم» اليدوي، العمولة مرة واحدة، التأخير، الحالات القديمة)، `test_phase76_pd_m3.py` (اللوحة والبحث والتصدير)، `test_phase77_pd_m4.py` (لوحة الإدارة والتنبيهات)، `test_phase69_shop_delivery.py` و`test_phase79_shop_delivery_stats.py` (نفس الدورة للمحل).

## 12) هل أجرة «طلب المؤسسة» قابلة للتغيير من الإدارة؟ (تحقّق دقيق)

**لا. مفيش أي مفتاح في main يتحكم في أجرة طلب الصيدلية/المحل.** التفصيل:

- الأجرة تُكتب في سطر الـ INSERT داخل `provider_delivery.handle` (فرع POST) بالقيمة `fee=0` حرفيًا، ومعها `fare_status='approved'` و`comm_type='fixed'` و`comm_value=settings.provider_delivery_commission`. نفس الشيء في `shop_delivery.py` لطلب المحل (`fee=0`, `approved`).
- عند قبول المندوب: `pk_ = origin_type in PICKUP_KINDS` → `dflt = None` و`cm_ = commission`؛ يعني **لا تُقرأ `region_fees` ولا `offer_fee` ولا أي أجرة منطقة** لطلبات المؤسسات، ولا يتم أي `UPDATE fee`. (الطلب العادي فقط هو اللي بياخد أجرة المنطقة/`offer_fee`.)
- مفاتيح الإدارة الموجودة فعليًا لهذا الجزء هي ثلاثة فقط: `provider_delivery_enabled` (تشغيل/إيقاف الإنشاء)، `provider_delivery_commission` (عمولة المندوب)، `provider_delivery_late_minutes` (حد التأخير). وكلها عبر `GET|POST /api/admin/provider-delivery` وواجهة `static/pdelivery-admin.js`.
- مفيش أي مفتاح باسم فيه `fee` أو `fare` في المشروع كله يخص هذا الجزء (بحث شامل على كل ملفات `.py`: المفاتيح الوحيدة اللي فيها fee هي `community_fee_type/value` و`fee_type/fee_value` الخاصة بالمجتمع، وأجرة المنطقة `region_fees` للطلبات العادية).
- الحقل الوحيد المتعلق بالسعر في طلب المؤسسة هو `pd_price`: رقم اختياري بتكتبه الصيدلية عند الإنشاء (`price` في جسم الطلب) ويُعرض **للمندوب فقط** كمعلومة، ويدخل في تقارير اللوحة (`price_sum`, CSV). **وهو ليس أجرة ولا يُخصم من أحد ولا يغيّر `fee`.**
- أثر التغيير: بما إن العمولة تُقرأ وقت الإنشاء وتُخزَّن في `delivery_orders.commission`، أي تغيير في `provider_delivery_commission` **يأثر على الطلبات الجديدة فقط**، والطلبات المفتوحة تفضل بعمولتها القديمة (والاختبار `test_phase40` يؤكد ذلك: «admin sets fixed commission 5» ثم إنشاء طلب جديد). ومفيش أي أجرة تتغيّر أصلًا لأنها ثابتة صفر.

**الخلاصة اللي المفروض تُقال للمستخدم:** لو عايز أجرة على طلب المؤسسة (المؤسسة تدفع أو المندوب ياخد مبلغ ثابت غير العمولة)، دي حاجة **مش موجودة في main** ومحتاجة مفتاح جديد مثل `provider_delivery_fee` يُقرأ في الإنشاء ويُكتب في `fee`، مع تعديل واجهة الإدارة. أقرب حاجة موجودة دلوقتي هي العمولة (`provider_delivery_commission`) وهي **اللي بتتخصم من المندوب للمنصة**، مش فلوس بتتدفع للمندوب.

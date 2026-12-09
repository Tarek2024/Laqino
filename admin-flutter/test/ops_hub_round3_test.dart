import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/ops_hub_screen.dart';
import 'package:admin/widgets/auth_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// تيستات دفعة مراجعة الحدود (9 ديسمبر 2026) على مركز العمليات:
/// «حمّل المزيد» والوصول لما بعد أول صفحة، التحديث التلقائي، قفل التعيين لما كل المناديب محجوبين،
/// «كل المحطات اعتذرت»، الحجز اللي انتهت مهلته، السطور الفاضية، عدّاد الرجوع للبحث،
/// تداخل shop_order، بانر فشل التحديث، وهيكل التحميل.

class Api3 implements AdminApi {
  Api3(this.body, {this.couriers = const <OrderCourier>[], this.cartList = const <Courier>[]});

  Map<String, dynamic> body;
  List<OrderCourier> couriers;
  List<Courier> cartList;
  final List<int> limits = <int>[];
  final List<int> offsets = <int>[];
  int calls = 0;
  int courierCalls = 0;
  int cartCourierCalls = 0;
  /// لو موجودة: طلبات مناديب الطلبات بتفضل معلّقة لحد ما التيست يفتحها (لتجربة التزامن).
  Completer<List<OrderCourier>>? courierGate;
  ApiException? fail;
  Future<Feed>? pending;

  @override
  String get baseUrl => 'http://127.0.0.1:1';

  @override
  String? get token => 'test';

  /// لو موجودة: السيرفر المزيّف بيقطّع منها بالـlimit/offset زي السيرفر الحقيقي.
  List<Map<String, dynamic>>? pool;

  @override
  Future<Feed> notifications({int limit = 30, int offset = 0}) async {
    calls++;
    limits.add(limit);
    offsets.add(offset);
    if (pending != null) return pending!;
    if (fail != null) throw fail!;
    if (pool != null) {
      return Feed.fromJson(feedJson(pool!.skip(offset).take(limit).toList(), total: pool!.length));
    }
    return Feed.fromJson(body);
  }

  @override
  Future<List<OrderCourier>> orderCouriers(int id) async {
    courierCalls++;
    if (courierGate != null) return courierGate!.future;
    return couriers;
  }

  @override
  Future<List<Courier>> cartCouriers({int? orderId}) async {
    cartCourierCalls++;
    return cartList;
  }

  /// PNG 1×1 حقيقي — صور الروشتة بتتفك في الكارت فلازم بايتس صالحة.
  static final Uint8List _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  @override
  Future<Uint8List> image(int fileId) async => _png;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Map<String, dynamic> feedJson(List<Map<String, dynamic>> items, {int? total, Map<String, int>? counts, bool truncated = false}) =>
    <String, dynamic>{
      'unread': 0,
      'needs': counts?['needs'] ?? 0,
      'items': items,
      'total': total ?? items.length,
      'at': 1765000000,
      'counts': counts ?? <String, int>{'all': items.length},
      'truncated': truncated,
    };

Map<String, dynamic> delivery(int id, {String status = 'searching', String origin = '', String originName = '', int reassigns = 0, String dispute = '', String fareStatus = 'none'}) =>
    <String, dynamic>{
      'kind': origin.isEmpty ? 'delivery' : 'courier',
      'id': id,
      'status': status,
      'customer': 'عميل $id',
      'phone': '0100000000$id',
      'origin': origin,
      'origin_name': originName,
      'party': originName,
      'region': 'الدقي',
      'at': 1765000000,
      'reassigns': reassigns,
      'dispute_reason': dispute,
      'fare_status': fareStatus,
      'stops': <Map<String, dynamic>>[],
      'files': <Map<String, dynamic>>[],
    };

Future<void> pumpHub(WidgetTester tester, AdminApi api, {bool active = true, bool settle = true}) async {
  tester.view.physicalSize = const Size(860, 3200);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: OpsHubScreen(api: api, onSessionExpired: () {}, active: active)),
    ),
  ));
  if (settle) await tester.pumpAndSettle();
}

Future<void> disposeHub(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  testWidgets('١. معروض من أصل + «حمّل المزيد» بيوسّع الصفحة', (tester) async {
    final api = Api3(feedJson([delivery(1), delivery(2)], total: 5));
    await pumpHub(tester, api);

    expect(find.textContaining('معروض 2 من أصل 5'), findsOneWidget);
    expect(find.textContaining('لسه ما اتلحقتش'), findsOneWidget);

    await tester.tap(find.text('حمّل المزيد (2 من 5)'));
    await tester.pumpAndSettle();
    expect(api.offsets.last, 2, reason: 'الصفحة التانية بتتطلب بالـoffset مش بlimit أكبر');
    await disposeHub(tester);
  });

  testWidgets('٢. وقت التحميل الهيدر والفلاتر «—» مش أصفار', (tester) async {
    final api = Api3(feedJson([delivery(1)]));
    final gate = Completer<Feed>();
    api.pending = gate.future;
    await pumpHub(tester, api, settle: false);
    await tester.pump();

    expect(find.text('—'), findsOneWidget);
    expect(find.textContaining('إجمالي 0'), findsNothing);
    expect(find.textContaining('(—)'), findsWidgets);

    gate.complete(Feed.fromJson(feedJson([delivery(1)])));
    await tester.pumpAndSettle();
    await disposeHub(tester);
  });

  testWidgets('٣. التحديث التلقائي كل 30 ثانية، وبيقف لو الشاشة مش قدام', (tester) async {
    final api = Api3(feedJson([delivery(1)]));
    await pumpHub(tester, api);
    expect(api.calls, 1);

    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(api.calls, 2, reason: 'تحديث تلقائي كل 30 ثانية');

    await disposeHub(tester);
    final before = api.calls;
    await tester.pump(const Duration(seconds: 62));
    expect(api.calls, before, reason: 'بعد ما الشاشة تتقفل مفيش تحديث');
  });

  testWidgets('٣ب. تاب مش مختار = مفيش تحديث تلقائي', (tester) async {
    final api = Api3(feedJson([delivery(1)]));
    await pumpHub(tester, api, active: false);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(api.calls, 1);
    await disposeHub(tester);
  });

  testWidgets('٤. كل المناديب محجوبين → الزرار مقفول والسبب في الصف', (tester) async {
    final api = Api3(
      feedJson([delivery(1)]),
      couriers: const <OrderCourier>[
        OrderCourier(id: 7, name: 'مندوب أ', blocked: 'region'),
        OrderCourier(id: 8, name: 'مندوب ب', blocked: 'balance', availableBalance: 0),
      ],
    );
    await pumpHub(tester, api);
    await tester.tap(find.text('#1'));
    await tester.pumpAndSettle();

    expect(find.textContaining('مفيش مندوب متاح: كلهم محجوبين'), findsOneWidget);
    expect(find.text('تعيين مندوب'), findsNothing);
    await disposeHub(tester);
  });

  testWidgets('٤ب. فيه مندوب متاح → الزرار شغال ومفيش رسالة حجب', (tester) async {
    final api = Api3(
      feedJson([delivery(1)]),
      couriers: const <OrderCourier>[OrderCourier(id: 7, name: 'مندوب أ')],
    );
    await pumpHub(tester, api);
    await tester.tap(find.text('#1'));
    await tester.pumpAndSettle();

    expect(find.text('تعيين مندوب'), findsOneWidget);
    expect(find.textContaining('مفيش مندوب متاح'), findsNothing);
    await disposeHub(tester);
  });

  testWidgets('٥. كل المحطات اعتذرت → سطر أحمر صريح', (tester) async {
    final api = Api3(feedJson([
      <String, dynamic>{
        'kind': 'cart', 'id': 9, 'status': 'searching', 'customer': 'عميل', 'at': 1765000000,
        'party': 'محل أ', 'amount': 100, 'stops': <Map<String, dynamic>>[
          {'shop': 'محل أ', 'state': 'rejected'},
          {'shop': 'محل ب', 'state': 'rejected'},
        ],
        'stops_declined': true, 'files': <Map<String, dynamic>>[],
      }
    ]));
    await pumpHub(tester, api);
    expect(find.text('كل المحطات اعتذرت — مفيش حد يقدر ينفّذ'), findsOneWidget);
    await disposeHub(tester);
  });

  testWidgets('٦. حجز انتهت مهلته → «انتهت المهلة» من غير وقت فايت', (tester) async {
    final past = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3600;
    final api = Api3(feedJson([
      <String, dynamic>{
        'kind': 'rx', 'id': 5, 'status': 'pending', 'customer': 'عميل', 'at': 1765000000,
        'party': 'صيدلية النور', 'rx_kind': 'rx', 'files': <Map<String, dynamic>>[],
        'pharmacies': <Map<String, dynamic>>[
          {'pharmacy': 'صيدلية النور', 'state': 'سكت', 'reserved_until': past, 'sent_at': 1765000000, 'at': 1765000100},
        ],
        'rx_counts': <String, int>{'sent': 1},
      }
    ]));
    await pumpHub(tester, api);
    expect(find.textContaining('انتهت المهلة', findRichText: true), findsWidgets);
    expect(find.textContaining('محجوزة لحد', findRichText: true), findsNothing);
    await disposeHub(tester);
  });

  testWidgets('٧. مفيش سطور فاضية بشرطة', (tester) async {
    final api = Api3(feedJson([delivery(1)]));
    await pumpHub(tester, api);
    expect(find.text('—'), findsNothing, reason: '«المحل: —» ممنوع');
    expect(find.textContaining('المحل:', findRichText: true), findsNothing);
    await disposeHub(tester);
  });

  testWidgets('٨. عدّاد الرجوع للبحث بيظهر لما يكون أكبر من صفر', (tester) async {
    final api = Api3(feedJson([delivery(1, reassigns: 3)]));
    await pumpHub(tester, api);
    expect(find.textContaining('رجع للبحث 3 مرات', findRichText: true), findsOneWidget);

  });

  testWidgets('٨ب٢. مفيش عدّاد رجوع للبحث لما يكون صفر', (tester) async {
    final api2 = Api3(feedJson([delivery(2)]));
    await pumpHub(tester, api2);
    expect(find.textContaining('رجع للبحث', findRichText: true), findsNothing);
    await disposeHub(tester);
  });

  testWidgets('٨ب. سبب الاعتراض بيظهر في الصف', (tester) async {
    final api = Api3(feedJson([delivery(1, status: 'disputed', dispute: 'الطلب وصل ناقص')]));
    await pumpHub(tester, api);
    expect(find.textContaining('الطلب وصل ناقص', findRichText: true), findsOneWidget);
    await disposeHub(tester);
  });

  testWidgets('٩. shop_order داخل فلتر «طلبات دليفري» كمان', (tester) async {
    final api = Api3(feedJson([
      delivery(1),
      delivery(2, origin: 'shop_order', originName: 'مطعم البركة'),
    ]));
    await pumpHub(tester, api);
    await tester.tap(find.textContaining('طلبات دليفري').first);
    await tester.pumpAndSettle();
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#2'), findsOneWidget, reason: 'shop_order توصيل لعميل كمان');
    await disposeHub(tester);
  });

  testWidgets('١٠. فشل تحديث واللي على الشاشة قديم → بانر ثابت فوق مش آخر الليستة', (tester) async {
    // ٣٠ صف: لو البانر جوه الليستة كان هيبقى تحت ٣٠ كارت والأدمن ما يشوفهوش
    final api = Api3(feedJson([for (var i = 1; i <= 30; i++) delivery(i)]));
    await pumpHub(tester, api);
    api.fail = ApiException(500, 'السيرفر بيرجع خطأ (500)، جرّب بعد شوية');
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    final banner = find.textContaining('بيانات قديمة — التحديث فشل');
    expect(banner, findsOneWidget);
    expect(find.textContaining('آخر تحديث ناجح الساعة'), findsOneWidget);
    // مش جوه الليستة: ظاهر من غير أي سكرول
    expect(find.ancestor(of: banner, matching: find.byType(ListView)), findsNothing);
    expect(find.text('#1'), findsOneWidget, reason: 'الليستة لسه في أولها');
    await disposeHub(tester);
  });

  testWidgets('١٢. ملاحظة الروشتة وصورها وربطها بالأصل ظاهرة في الصف', (tester) async {
    final api = Api3(feedJson([
      <String, dynamic>{
        'kind': 'rx', 'id': 7, 'status': 'pending', 'customer': 'عميل', 'at': 1765000000,
        'party': 'صيدلية النور', 'rx_kind': 'item', 'note': 'خد الدوا مرتين في اليوم',
        'parent_rx': 3, 'searches': <int>[9],
        'files': <Map<String, dynamic>>[
          {'id': 21, 'mime': 'image/png', 'size': 20000},
        ],
        'pharmacies': <Map<String, dynamic>>[],
        'rx_counts': <String, int>{'sent': 1},
      }
    ]));
    await pumpHub(tester, api);
    expect(find.textContaining('خد الدوا مرتين في اليوم', findRichText: true), findsOneWidget);
    expect(find.textContaining('بحث نواقص على الروشتة', findRichText: true), findsOneWidget);
    expect(find.textContaining('أبحاث النواقص', findRichText: true), findsOneWidget);
    expect(find.byType(AuthImage), findsWidgets);
    await disposeHub(tester);
  });

  testWidgets('١٣. عمر المحطة بالدقايق في صف طلب السلة', (tester) async {
    final api = Api3(feedJson([
      <String, dynamic>{
        'kind': 'cart', 'id': 8, 'status': 'searching', 'customer': 'عميل', 'at': 1765000000,
        'party': 'محل أ', 'amount': 100,
        'stops': <Map<String, dynamic>>[
          {'shop': 'محل أ', 'state': 'new', 'minutes': 90},
        ],
        'files': <Map<String, dynamic>>[],
      }
    ]));
    await pumpHub(tester, api);
    await tester.tap(find.text('#8'));
    await tester.pumpAndSettle();
    expect(find.text('من 90 دقيقة'), findsOneWidget);
    await disposeHub(tester);
  });

  /// «حمّل المزيد» قاعد آخر الليستة، فالليستة لازم تتزحلق لحد ما يبان (الليستة lazy).
  Future<void> tapLoadMore(WidgetTester tester) async {
    final btn = find.textContaining('حمّل المزيد (');
    await tester.scrollUntilVisible(
      btn,
      1200,
      scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      maxScrolls: 300,
    );
    await tester.pumpAndSettle();
    await tester.tap(btn);
    await tester.pumpAndSettle();
  }

  testWidgets('١٤. التحديث التلقائي بيحافظ على الصفحات المحمّلة', (tester) async {
    final api = Api3(feedJson(const []));
    api.pool = [for (var i = 1; i <= 250; i++) delivery(i)];
    await pumpHub(tester, api);
    expect(find.textContaining('معروض 100 من أصل 250'), findsOneWidget);

    // ٣ صفحات: ١٠٠ + ١٠٠ + ٥٠
    await tapLoadMore(tester);
    await tapLoadMore(tester);
    expect(find.textContaining('معروض 250 من أصل 250'), findsOneWidget);

    // الصفوف اللي الأدمن واقف عليها دلوقتي — لازم تفضل موجودة بعد التحديث التلقائي
    final onScreen = tester
        .widgetList<Text>(find.textContaining(RegExp(r'^#\d+$')))
        .map((w) => w.data!)
        .toList();
    expect(onScreen, isNotEmpty);

    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    expect(api.limits.last, 250, reason: 'التحديث التلقائي بيطلب نفس عدد الصفوف المحمّلة مش ١٠٠ بس');
    expect(api.offsets.last, 0);
    expect(find.textContaining('معروض 250 من أصل 250'), findsOneWidget, reason: 'الصفحات المحمّلة ما اتمسحتش');
    for (final id in onScreen) {
      expect(find.text(id), findsWidgets, reason: 'الصف $id كان على الشاشة قبل التحديث ولازم يفضل');
    }
    await disposeHub(tester);
  });

  testWidgets('١٥. كشف المناديب بيتجدد لما الصف يتقفل ويتفتح بعد تحديث', (tester) async {
    final api = Api3(feedJson([delivery(1)]));
    api.couriers = const <OrderCourier>[OrderCourier(id: 7, name: 'مندوب أ')];
    await pumpHub(tester, api);

    await tester.tap(find.text('#1'));
    await tester.pumpAndSettle();
    expect(api.courierCalls, 1);
    expect(find.textContaining('كلهم محجوبين'), findsNothing);

    // الصف اتقفل، والمندوب اتحجز في الوقت ده
    await tester.tap(find.text('#1'));
    await tester.pumpAndSettle();
    api.couriers = const <OrderCourier>[OrderCourier(id: 7, name: 'مندوب أ', blocked: 'region')];

    // التحديث التلقائي بيجدد الصفوف المفتوحة بس، والصف ده كان مقفول
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(api.courierCalls, 1, reason: 'الصف المقفول مش بيتجدد في الخلفية');

    await tester.tap(find.text('#1'));
    await tester.pumpAndSettle();
    expect(api.courierCalls, 2, reason: 'إعادة الفتح لازم تجيب الكشف من جديد');
    expect(find.textContaining('كلهم محجوبين'), findsOneWidget, reason: 'المندوب بقى محجوب والشيت لازم يقولها');
    await disposeHub(tester);
  });

  testWidgets('١٦. «حمّل المزيد» بيقف عند ٦٠٠ صف ويقول الحقيقة', (tester) async {
    final api = Api3(feedJson(const []));
    api.pool = [for (var i = 1; i <= 800; i++) delivery(i)];
    await pumpHub(tester, api);

    for (var k = 0; k < 5; k++) {
      await tapLoadMore(tester);
    }
    expect(find.textContaining('معروض 600 من أصل 800'), findsOneWidget);
    expect(find.textContaining('أحداث أقدم، والحد الأقصى 600 صف'), findsOneWidget, reason: 'سطر العدّادات فوق بيقول السقف');

    // ملاحظة آخر الليستة (الليستة lazy، فلازم تتشاف بالسكرول)
    await tester.scrollUntilVisible(
      find.textContaining('الأقدم من كده مش بيتحمّل في الشاشة'),
      1200,
      scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      maxScrolls: 300,
    );
    await tester.pumpAndSettle();
    // النص ما يوعدش بتضييق الفلتر: الفلترة كلاينت، فتضييقه مش بيوصّل لأقدم من السقف
    expect(find.textContaining('الأقدم من كده مش بيتحمّل في الشاشة'), findsOneWidget);
    expect(find.textContaining('حمّل المزيد ('), findsNothing, reason: 'الزرار بيقف عند السقف');
    expect(find.textContaining('ضيّق الفلتر'), findsNothing);

    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(api.limits.last, 600, reason: 'التحديث بيطلب نفس الـ٦٠٠ اللي محمّلين');
    expect(find.textContaining('معروض 600 من أصل 800'), findsOneWidget, reason: 'مفيش قص مفاجئ للصفوف');
    expect(find.textContaining('أحداث أقدم، والحد الأقصى 600 صف'), findsOneWidget);
    await disposeHub(tester);
  });

  testWidgets('١٧. طلب توصيل #5 وطلب سلة #5 كشفهم بيتجاب الاتنين في نفس اللحظة', (tester) async {
    final api = Api3(feedJson([
      delivery(5),
      <String, dynamic>{
        'kind': 'cart', 'id': 5, 'status': 'searching', 'customer': 'عميل ٥', 'at': 1765000000,
        'party': 'محل أ', 'amount': 100,
        'stops': <Map<String, dynamic>>[],
        'files': <Map<String, dynamic>>[],
      },
    ]));
    api.courierGate = Completer<List<OrderCourier>>();
    await pumpHub(tester, api);

    // بنفتح الصفين قبل ما الأول يخلص: مفتاح الحارس لازم يكون النوع+الرقم مش الرقم لوحده
    await tester.tap(find.text('#5').first);
    await tester.pump();
    await tester.tap(find.text('#5').last);
    await tester.pump();

    expect(api.courierCalls, 1);
    expect(api.cartCourierCalls, 1, reason: 'طلب سلة #5 مش بيتخطى بسبب طلب توصيل #5');
    api.courierGate!.complete(const <OrderCourier>[OrderCourier(id: 7, name: 'مندوب أ')]);
    await tester.pumpAndSettle();
    await disposeHub(tester);
  });

  testWidgets('١١. تليفون الصيدلية في طلب المنتجات', (tester) async {
    final api = Api3(feedJson([
      <String, dynamic>{
        'kind': 'product', 'id': 4, 'status': 'new', 'pre': true, 'customer': 'عميل',
        'at': 1765000000, 'party': 'صيدلية النور', 'party_phone': '01011112222',
        'amount': 120, 'files': <Map<String, dynamic>>[],
      }
    ]));
    await pumpHub(tester, api);
    expect(find.textContaining('01011112222', findRichText: true), findsOneWidget);
    await disposeHub(tester);
  });
}

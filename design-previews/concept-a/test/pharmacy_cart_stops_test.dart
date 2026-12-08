// تاب «توصيلات» في لوحة الصيدلية لازم يشوف محطات منتجات السلة زي المطعم:
// من GET /api/cart/pharmacy/stops وبأزرارها، ومحطات الروشتة تفضل زي ما هي.
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/cart_panels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

class _Stops extends api.LaqinoApi {
  _Stops() : super(base: 'https://laqino.test');
  final List<String> calls = [];
  final List<String> reasons = []; // act:reason
  /// حالة محطة المنتجات على «السيرفر» المزيف: الرفض بيغيّرها لـrejected.
  String productStatus = 'new';
  @override
  Future<List> cartProviderStops() async {
    calls.add('rx.list');
    return <dynamic>[
      {
        'stop_id': 11,
        'order_id': 90,
        'status': 'accepted', // عشان يبقى فيه زرار «قبول» واحد بس في الشاشة (المنتج)
        'prescription_id': 5,
        'items': [
          {'name': 'دواء', 'qty': 1}
        ],
        'items_total': 40,
        'multi': true,
        'order_status': 'assigned',
      }
    ];
  }

  @override
  Future<List> cartPharmacyStops() async {
    calls.add('product.list');
    return <dynamic>[
      {
        'stop_id': 7,
        'order_id': 91,
        'status': productStatus,
        'items': [
          {'name': 'كريم', 'qty': 2}
        ],
        'items_total': 60,
        'multi': true,
        'order_status': 'assigned',
      }
    ];
  }

  @override
  Future<Map> cartPharmacyStopAct(int stopId, String act, {String? reason}) async {
    calls.add('product.$act.$stopId');
    reasons.add('$act:${reason ?? ''}');
    if (act == 'reject') productStatus = 'rejected';
    return {'ok': true};
  }

  // دورة الطلب: أي إلغاء للطلب من الشاشة يتسجل — الرفض مش المفروض يلغي الطلب.
  @override
  Future<void> cancelOrder(int orderId) async => calls.add('cancel.$orderId');

  @override
  Future<Map> cartProviderStopAct(int stopId, String act, {String? reason}) async {
    calls.add('rx.$act.$stopId');
    return {'ok': true};
  }
}

void main() {
  late _Stops client;
  setUp(() {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    client = _Stops();
    live.client = client;
    live.active = true; // القسم بيرجع فاضي لو مش مسجّل (live.active)
  });
  tearDown(() {
    live.active = false;
    AppSettings.instance.resetForTest();
  });

  testWidgets('محطة منتجات الصيدلية ظاهرة، وقبولها بينادي مسار الصيدلية', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: PharmacyCartStopsSection()))));
    await t.pumpAndSettle();

    // المصدرين اتقروا
    expect(client.calls, containsAll(<String>['rx.list', 'product.list']));
    // محطة الروشتة ظاهرة زي ما هي
    expect(find.textContaining('روشتة 5'), findsOneWidget);
    // محطة المنتجات ظاهرة بكارت المحل (طلب • محطة)
    expect(find.textContaining('طلب 91 • محطة 7'), findsOneWidget);

    await t.tap(find.text('قبول المحطة'));
    await t.pumpAndSettle();

    expect(client.calls, contains('product.accept.7')); // المسار الصح
    expect(client.calls.where((c) => c.startsWith('rx.accept')), isEmpty);
  });

  testWidgets('رفض محطة المنتجات: بينادي مسار reject والطلب بيكمل', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: PharmacyCartStopsSection()))));
    await t.pumpAndSettle();
    expect(find.textContaining('طلب 91 • محطة 7'), findsOneWidget);

    // «رجوع» في حوار التأكيد = مفيش رفض
    await t.tap(find.text('رفض المحطة'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ph_stop_reject_dialog')), findsOneWidget);
    await t.tap(find.text('رجوع'));
    await t.pumpAndSettle();
    expect(client.calls.where((c) => c.startsWith('product.reject')), isEmpty);
    expect(find.textContaining('طلب 91 • محطة 7'), findsOneWidget); // المحطة لسه مكانها

    // تأكيد + سبب
    await t.tap(find.text('رفض المحطة'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('ph_stop_reject_reason')), 'خلص المنتج');
    await t.tap(find.byKey(const Key('ph_stop_reject_ok')));
    await t.pumpAndSettle();

    // المسار الصح بتاع منتجات الصيدلية، ومش مسار الروشتة
    expect(client.calls, contains('product.reject.7'));
    expect(client.reasons, contains('reject:خلص المنتج')); // السبب وصل للسيرفر
    expect(client.calls.where((c) => c.startsWith('rx.reject')), isEmpty);
    // الطلب ما اتلغاش من الشاشة، ومحطة الروشتة لسه في مكانها
    expect(client.calls.where((c) => c.startsWith('cancel.')), isEmpty);
    expect(find.textContaining('روشتة 5'), findsOneWidget);
    // المحطة المرفوضة بتختفي من التاب (زي المحل)
    expect(find.textContaining('طلب 91 • محطة 7'), findsNothing);
  });
}

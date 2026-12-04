// A dashboard tile may only appear for an account the server actually vouches
// for: an approved courier sees «لوحة الدليفري», a plain user sees no «لوحاتك».
// Regression guard for canCourier being read from /push/state (which needs the
// device endpoint and always answered courier:false).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/profile.dart';

class FakeApi extends api.LaqinoApi {
  /// null = no courier application at all (the server answers 404).
  final String? courierStatusValue;
  final bool pharmacyApproved;
  FakeApi({this.courierStatusValue, this.pharmacyApproved = false}) : super(base: 'http://127.0.0.1:1');

  @override
  Future<Map> me() async => {'name': 'تست', 'phone': '+201000000000', 'role': 'customer'};

  @override
  Future<bool> communityEnabledOnServer() async => false;

  @override
  Future<Map> courierStatus() async {
    if (courierStatusValue == null) throw api.ApiError(404, 'لا يوجد طلب انضمام');
    return {'status': courierStatusValue};
  }

  @override
  Future<Map> myApplications() async =>
      {'courier': null, 'pharmacy': pharmacyApproved ? {'status': 'approved'} : null};

  @override
  Future<List> ownerShops() async => const [];
}

Future<void> openProfile(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(home: Scaffold(body: ProfileTab(onLogout: () {}))));
  await t.pump(const Duration(milliseconds: 200));
}

void main() {
  testWidgets('approved courier sees the courier dashboard, a plain user does not', (t) async {
    live.active = true;

    live.client = FakeApi(courierStatusValue: 'approved');
    await t.runAsync(() => live.refreshAccount());
    expect(live.canCourier, isTrue, reason: 'approved courier must be recognised');
    expect(live.courierPending, isFalse);
    await openProfile(t);
    expect(find.text('لوحة الدليفري', skipOffstage: false), findsOneWidget);
    expect(find.text('لوحة الصيدلية', skipOffstage: false), findsNothing);
    expect(find.text('لوحة المحل', skipOffstage: false), findsNothing);

    // a plain customer: no dashboards section at all
    live.client = FakeApi();
    await t.runAsync(() => live.refreshAccount());
    expect(live.canCourier, isFalse);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    await openProfile(t);
    expect(find.text('لوحة الدليفري', skipOffstage: false), findsNothing);
    expect(find.text('لوحاتك', skipOffstage: false), findsNothing);

    // a pending application is still locked, but the app knows it is pending
    live.client = FakeApi(courierStatusValue: 'pending');
    await t.runAsync(() => live.refreshAccount());
    expect(live.canCourier, isFalse);
    expect(live.courierPending, isTrue);

    // an approved pharmacy shows its dashboard without needing a specific role
    live.client = FakeApi(pharmacyApproved: true);
    await t.runAsync(() => live.refreshAccount());
    expect(live.canPharmacy, isTrue);
    expect(live.canCourier, isFalse);
  });
}

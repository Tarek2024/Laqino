// A dashboard tile may only appear for an account the server actually vouches
// for: an approved courier sees «لوحة الدليفري», a plain user sees no «لوحاتك»,
// and a pending application says «طلبك تحت المراجعة» instead of nothing.
// Regression guard for canCourier being read from /push/state (which needs the
// device endpoint and always answered courier:false).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/profile.dart';

class FakeApi extends api.LaqinoApi {
  /// null = no application at all (the server answers 404 for the courier one).
  final String? courierStatusValue;
  final String? pharmacyStatusValue;
  FakeApi({this.courierStatusValue, this.pharmacyStatusValue}) : super(base: 'http://127.0.0.1:1');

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
      {'courier': null, 'pharmacy': pharmacyStatusValue == null ? null : {'status': pharmacyStatusValue}};

  @override
  Future<List> ownerShops() async => const [];
}

Future<void> openProfile(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(home: Scaffold(body: ProfileTab(onLogout: () {}))));
  await t.pump(const Duration(milliseconds: 200));
}

Future<void> refresh(WidgetTester t, api.LaqinoApi client) async {
  live.client = client;
  await t.runAsync(() => live.refreshAccount());
}

void main() {
  testWidgets('approved courier sees the courier dashboard, a plain user does not', (t) async {
    live.active = true;

    await refresh(t, FakeApi(courierStatusValue: 'approved'));
    expect(live.canCourier, isTrue, reason: 'approved courier must be recognised');
    expect(live.courierPending, isFalse);
    await openProfile(t);
    expect(find.text('لوحة الدليفري', skipOffstage: false), findsOneWidget);
    expect(find.text('لوحة الصيدلية', skipOffstage: false), findsNothing);
    expect(find.text('لوحة المحل', skipOffstage: false), findsNothing);
    expect(find.byKey(const Key('app_pending')), findsNothing);

    // a plain customer: no dashboards section at all
    await refresh(t, FakeApi());
    expect(live.canCourier, isFalse);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    await openProfile(t);
    expect(find.text('لوحة الدليفري', skipOffstage: false), findsNothing);
    expect(find.text('لوحاتك', skipOffstage: false), findsNothing);
    expect(find.byKey(const Key('app_pending')), findsNothing);

    // a pending courier application: still locked, and the screen says so
    await refresh(t, FakeApi(courierStatusValue: 'pending'));
    expect(live.canCourier, isFalse);
    expect(live.courierPending, isTrue);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    await openProfile(t);
    expect(find.byKey(const Key('app_pending')), findsOneWidget);
    expect(find.text('طلبك تحت المراجعة', skipOffstage: false), findsOneWidget);
    expect(find.text('لوحة الدليفري', skipOffstage: false), findsNothing);

    // an approved pharmacy shows its dashboard without needing a specific role
    await refresh(t, FakeApi(pharmacyStatusValue: 'approved'));
    expect(live.canPharmacy, isTrue);
    expect(live.canCourier, isFalse);
    expect(live.pharmacyPending, isFalse);

    // a pending pharmacy application also says so
    await refresh(t, FakeApi(pharmacyStatusValue: 'pending'));
    expect(live.canPharmacy, isFalse);
    expect(live.pharmacyPending, isTrue);
    await t.pumpWidget(const SizedBox());
    await t.pump();
    await openProfile(t);
    expect(find.byKey(const Key('app_pending')), findsOneWidget);
    expect(find.text('لوحة الصيدلية', skipOffstage: false), findsNothing);
  });
}

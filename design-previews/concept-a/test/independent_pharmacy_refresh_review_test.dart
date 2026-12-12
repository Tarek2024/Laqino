import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'pharmacy_dashboard_failures_test.dart' as helpers;

class Fixture extends helpers.FakeDashApi {
  int calls = 0;
  bool fail = false;
  @override
  Future<List> providerPrescriptions() async {
    calls++;
    if (fail) throw api.ApiError(503, 'Service unavailable');
    return const [];
  }
}

void main() {
  testWidgets('prescriptions 503 on refresh must not look like empty success', (t) async {
    await (FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))).load();
    final f = Fixture();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 3600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    try {
      await t.pumpWidget(helpers.host(const PharmacyDashboardScreen(initialTab: 2)));
      await t.pumpAndSettle();
      expect(f.calls, 1);
      expect(find.text('مفيش روشتات لسه'), findsOneWidget);
      f.fail = true;
      await t.tap(find.text('تحديث البيانات'));
      await t.pumpAndSettle();
      expect(f.calls, 2);
      expect(find.text('مفيش روشتات لسه'), findsNothing, reason: '503 is not a successful empty list');
      expect(find.text('إعادة المحاولة'), findsOneWidget);
    } finally {
      await t.pumpWidget(const SizedBox.shrink());
      live.active = false;
    }
  });
}

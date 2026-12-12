import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/rx_router.dart';
import 'package:concept_a/screens/rx_customer.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

void main() {
  for (final failure in ['network', '503', 'me-network']) {
    for (final isPharmacy in [true, false]) {
      testWidgets('$failure: retry recovery as ${isPharmacy ? "pharmacy" : "customer"}', (t) async {
        SharedPreferences.setMockInitialValues({});
        live.active = true;
        live.canPharmacy = false;
        live.pharmacyAppsLoadFailed = false;
        live.gpsRegionTried = true;
        live.activeRegion = null;
        var failing = true;
        var customerRxRequests = 0;
        var providerRxRequests = 0;
        var appRequests = 0;
        live.client = api.LaqinoApi(token: 'fixture-only', client: MockClient((r) async {
          Object reply = <String, Object>{};
          var status = 200;
          switch (r.url.path) {
            case '/api/me':
              if (failing && failure == 'me-network') throw http.ClientException('offline');
              reply = {'id': 5, 'name': 'Fixture', 'role': isPharmacy ? 'medical_provider' : 'customer'};
            case '/api/my/applications':
              appRequests++;
              if (failing && failure == 'network') throw http.ClientException('offline');
              if (failing && failure == '503') {status = 503; reply = {'error': 'busy'};}
              if (!failing && isPharmacy) reply = {'pharmacy': {'status': 'approved'}};
            case '/api/medical/prescriptions':
              customerRxRequests++;
              reply = [];
            case '/api/provider/prescriptions':
              providerRxRequests++;
              reply = [];
            case '/api/provider/inquiries':
            case '/api/provider/deliveries':
            case '/api/provider/stock':
              reply = [];
            case '/api/owner/shops':
              reply = {'items': []};
          }
          return http.Response(jsonEncode(reply), status);
        }));
        try {
          await live.refreshAccount();
          await t.pumpWidget(MaterialApp(home: Builder(builder: (ctx) => Scaffold(body: TextButton(
            onPressed: () => openRxReplies(ctx, 42), child: const Text('Open RX'),
          )))));
          await t.tap(find.text('Open RX'));
          await t.pumpAndSettle();
          expect(customerRxRequests, 0, reason: 'Unresolved role must not request customer prescriptions');
          expect(find.byType(RxPharmacyStatusUnknown), findsOneWidget);
          expect(find.text('مش قادرين نحمّل بياناتك'), findsOneWidget);
          expect(find.byType(FilledButton), findsOneWidget);
          final requestsBeforeRetry = appRequests;
          if (failure != 'me-network') {
            await t.tap(find.byType(FilledButton));
            await t.pumpAndSettle();
            expect(appRequests, requestsBeforeRetry + 1);
            expect(find.byType(RxPharmacyStatusUnknown), findsOneWidget);
            expect(customerRxRequests, 0);
          }
          failing = false;
          await t.tap(find.byType(FilledButton));
          await t.pumpAndSettle();
          expect(live.pharmacyAppsLoadFailed, isFalse);
          expect(find.byType(RxPharmacyStatusUnknown), findsNothing,
              reason: 'A successful retry must leave the error page for both roles');
          if (isPharmacy) {
            final dash = t.widget<PharmacyDashboardScreen>(find.byType(PharmacyDashboardScreen));
            expect(dash.focusRxId, 42);
            expect(dash.initialTab, 2);
            expect(providerRxRequests, 1);
            expect(customerRxRequests, 0);
          } else {
            expect(t.widget<RxDetailScreen>(find.byType(RxDetailScreen)).id, 42);
            expect(customerRxRequests, 1);
          }
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          live.active = false;
        }
      });
    }
  }
}

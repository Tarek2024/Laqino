import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/join.dart';
import 'package:concept_a/ui.dart' show AppDirectionality;
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';

/// منتقي المنطقة لما السيرفر يرجّع صفر مناطق مفعّلة: قبل كده كان شيت أبيض فاضي
/// بلا أي كلام (بيبان كأنه «ميت»)؛ دلوقتي رسالة + إعادة محاولة.
class EmptyRegionsApi extends api.LaqinoApi {
  int calls = 0;

  @override
  Future<dynamic> raw(String method, String path,
      [dynamic body, Map<String, String>? headers]) async {
    if (path.startsWith('/regions')) {
      calls++;
      return <Map<String, dynamic>>[];
    }
    return {};
  }
}

void main() {
  testWidgets('صفر مناطق: رسالة واضحة بدل شيت فاضي + إعادة المحاولة بتعيد الطلب',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(430, 1400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);

    final fake = EmptyRegionsApi();
    live.client = fake;
    live.active = true;

    await t.pumpWidget(MaterialApp(
      home: AppDirectionality(
        child: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute(
                  builder: (_) => const ProviderApplyPage())),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();

    await t.tap(find.byType(RegionPickerField));
    await t.pumpAndSettle();

    expect(find.text('مفيش مناطق مفعّلة دلوقتي'), findsOneWidget,
        reason: 'الشيت لازم يقول السبب مش يفضل أبيض');
    final before = fake.calls;
    await t.tap(find.text('إعادة المحاولة'));
    await t.pumpAndSettle();
    expect(fake.calls, greaterThan(before), reason: 'الزرار بيعيد طلب المناطق');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/region_badge.dart';

void main() {
  testWidgets('العنصر من محافظة تانية: شارة «من <المنطقة>»', (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: outOfRegionBadge(
                {'out_of_region': true, 'region_name': 'الرياض'})!)));
    expect(find.byKey(const Key('out_of_region_badge')), findsOneWidget);
    expect(find.textContaining('الرياض'), findsOneWidget);
  });

  testWidgets('العنصر من منطقة العميل: مفيش شارة', (t) async {
    expect(outOfRegionBadge({'out_of_region': false, 'region_name': 'الرياض'}),
        isNull);
    expect(outOfRegionBadge({'region_name': 'الرياض'}), isNull);
    expect(outOfRegionBadge({'out_of_region': true}), isNull);
  });

  testWidgets('السيرفر القديم من غير الحقل: مفيش شارة', (t) async {
    expect(outOfRegionBadge({}), isNull);
    expect(outOfRegionBadge({'id': 1, 'name': 'صيدلية'}), isNull);
  });
}

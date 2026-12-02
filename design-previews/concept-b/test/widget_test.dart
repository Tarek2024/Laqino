import 'package:flutter_test/flutter_test.dart';

import 'package:laqino_concept_b/main.dart';

void main() {
  testWidgets('Concept B boots to the auth screen', (tester) async {
    await tester.pumpWidget(const LaqinoConceptB());
    await tester.pumpAndSettle();
    expect(find.text('لاقينو'), findsWidgets);
    expect(find.text('تسجيل دخول'), findsOneWidget);
  });
}

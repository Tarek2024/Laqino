// معرض صور الإعلان: صفحة الإعلان بتعرض كل الصور بالسحب، والضغطة على أي صورة
// بتفتح العارض ملء الشاشة، والعارض فيه سحب بين الصور وعدّاد (1/3).
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/photo_viewer.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/ui.dart';

MarketAd _ad(List<String> photos, {String title = 'إعلان معرض'}) => MarketAd(
      title,
      'أخرى',
      100,
      '',
      Icons.sell_outlined,
      Colors.black,
      Colors.blue,
      listingId: 7,
      photos: photos,
    );

Widget _wrap(Widget child) => AppDirectionality(
    child: MaterialApp(home: Scaffold(body: child)));

void main() {
  testWidgets('صفحة الإعلان: معرض بالسحب + مؤشر + الضغط يفتح العارض ملء الشاشة',
      (t) async {
    await t.pumpWidget(_wrap(ProductPage(
        ad: _ad(['https://x/1.jpg', 'https://x/2.jpg', 'https://x/3.jpg']))));
    await t.pump();

    // معرض + مؤشر (نقط + عدّاد) تحت الصورة، مش صورة واحدة.
    expect(find.byKey(const Key('detail_gallery')), findsOneWidget);
    expect(find.byKey(const Key('detail_dots')), findsOneWidget);
    expect(find.byKey(const Key('detail_counter')), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);

    // 1) الضغط على الصورة يفتح العارض على نفس الصورة، والسحب جواه يقلّب.
    await t.tap(find.byKey(const Key('detail_photo_0')));
    await t.pumpAndSettle();
    expect(find.byType(PhotoViewerPage), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    await t.drag(find.byKey(const Key('viewer_pages')), const Offset(-400, 0));
    await t.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
    await t.tap(find.byKey(const Key('viewer_close')));
    await t.pumpAndSettle();
    expect(find.byType(PhotoViewerPage), findsNothing);
    expect(find.byType(ProductPage), findsOneWidget);

    // 2) السحب على الهيرو نفسه (مش في العارض) بيقلّب والعدّاد بيتغيّر.
    await t.drag(find.byKey(const Key('detail_photo_0')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(find.text('2/3'), findsOneWidget);
    await t.drag(find.byKey(const Key('detail_photo_1')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(find.text('3/3'), findsOneWidget);
  });

  testWidgets('إعلان بصورة واحدة: مفيش معرض ولا نقاط، والضغط بيفتح العارض',
      (t) async {
    await t.pumpWidget(_wrap(ProductPage(ad: _ad(['https://x/1.jpg']))));
    await t.pump();

    expect(find.byKey(const Key('detail_gallery')), findsNothing);
    expect(find.byKey(const Key('detail_dots')), findsNothing);
    expect(find.byKey(const Key('detail_photo_0')), findsOneWidget);

    await t.tap(find.byKey(const Key('detail_photo_0')));
    await t.pumpAndSettle();
    expect(find.byType(PhotoViewerPage), findsOneWidget);
    // صورة واحدة = مفيش عدّاد.
    expect(find.byKey(const Key('viewer_counter')), findsNothing);
  });

  test('MarketAd.photos بترجع كل الصور بالترتيب وأولها هي الرئيسية', () {
    final ad = _ad(['https://x/1.jpg', 'https://x/2.jpg', 'https://x/3.jpg']);
    expect(ad.photos, ['https://x/1.jpg', 'https://x/2.jpg', 'https://x/3.jpg']);
    expect(ad.photo, 'https://x/1.jpg');
  });
}

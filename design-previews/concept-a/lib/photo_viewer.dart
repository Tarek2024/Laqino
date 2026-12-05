import 'package:flutter/material.dart';

import 'theme.dart';

/// عارض صور ملء الشاشة — نفس سلوك السوق في الويب:
/// الصورة تفتح على الشاشة كلها، السحب يمين/شمال يقلّب بين كل صور الإعلان،
/// وعدّاد فوق في النص بيقول انت في صورة كام (1/5)، وزر قفل بيرجّعك.
///
/// بيستخدم في صفحة الإعلان (market.dart) وصفحة منتج الصيدلية، وبياخد URLs
/// جاهزة من `MarketAd.photos` أو من صور المنتج.
class PhotoViewerPage extends StatefulWidget {
  final List<String> photos;
  final int initialIndex;
  final String seed;
  final IconData icon;
  const PhotoViewerPage(
      {super.key,
      required this.photos,
      this.initialIndex = 0,
      this.seed = '',
      this.icon = Icons.image_outlined});

  @override
  State<PhotoViewerPage> createState() => _PhotoViewerPageState();
}

class _PhotoViewerPageState extends State<PhotoViewerPage> {
  late final PageController _ctl;
  late int _i;

  @override
  void initState() {
    super.initState();
    final last = widget.photos.isEmpty ? 0 : widget.photos.length - 1;
    _i = widget.initialIndex.clamp(0, last);
    _ctl = PageController(initialPage: _i);
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: photos.isEmpty
                ? Center(
                    child: Icon(widget.icon,
                        color: Colors.white24, size: 96))
                : PageView.builder(
                    key: const Key('viewer_pages'),
                    controller: _ctl,
                    itemCount: photos.length,
                    onPageChanged: (i) => setState(() => _i = i),
                    itemBuilder: (_, i) => Center(
                      // netOrAsset: صور السوق الحقيقية http، وصور النسخة
                      // التجريبية أصول محلية — الاتنين بيتعرضوا.
                      child: SizedBox.expand(
                        key: Key('viewer_img_$i'),
                        child: netOrAsset(photos[i], fit: BoxFit.contain),
                      ),
                    ),
                  ),
          ),
          // عدّاد الصور: 1/5
          if (photos.length > 1)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Center(
                  child: Container(
                    key: const Key('viewer_counter'),
                    margin: const EdgeInsets.only(top: 8),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text('${_i + 1}/${photos.length}',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ),
          PositionedDirectional(
            top: 0,
            start: 8,
            child: SafeArea(
              child: IconButton(
                key: const Key('viewer_close'),
                icon: const Icon(Icons.close, size: 26),
                color: Colors.white,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.45),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

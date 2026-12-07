import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets/auth_image.dart';
import '../widgets/zoomable_image.dart';

/// الروشتة بملء الشاشة: كل الصور بترتيبها، pinch + دبل تابات للتكبير،
/// وتنقّل بين الصفحات بالسحب أو بالأسهم.
class RxImageScreen extends StatefulWidget {
  const RxImageScreen({
    super.key,
    required this.api,
    required this.images,
    this.title = 'الروشتة',
    this.initialIndex = 0,
  });

  final AdminApi api;
  final List<int> images;
  final String title;
  final int initialIndex;

  @override
  State<RxImageScreen> createState() => _RxImageScreenState();
}

class _RxImageScreenState extends State<RxImageScreen> {
  late final PageController _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.images.length) return;
    _pages.animateToPage(next, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.images.length;
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F16),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0F16),
        title: Text(total > 1 ? '${widget.title} — ${_index + 1}/$total' : widget.title),
        actions: [
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Center(
              child: Text(
                'لمس مزدوج للتكبير',
                style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.6)),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            itemCount: total,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => FutureBuilder<Uint8List>(
              future: AdminImageCache.load(widget.api, widget.images[i]),
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator(color: Colors.white));
                }
                if (snap.hasError || snap.data == null) {
                  return const Center(
                    child: Text('تعذّر تحميل الصورة', style: TextStyle(color: Colors.white70)),
                  );
                }
                return ZoomableImage(bytes: snap.data!);
              },
            ),
          ),
          if (total > 1) ...[
            Positioned(
              left: 0,
              right: 0,
              bottom: 18,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: _index > 0 ? () => _go(-1) : null,
                    icon: const Icon(Icons.chevron_right, color: Colors.white),
                    tooltip: 'السابق',
                  ),
                  for (var i = 0; i < total; i++)
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _index ? Colors.white : Colors.white38,
                      ),
                    ),
                  IconButton(
                    onPressed: _index < total - 1 ? () => _go(1) : null,
                    icon: const Icon(Icons.chevron_left, color: Colors.white),
                    tooltip: 'التالي',
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

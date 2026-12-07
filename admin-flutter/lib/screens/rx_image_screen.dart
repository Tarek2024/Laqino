import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets/auth_image.dart';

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
  late final PageController _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF10131A),
      appBar: AppBar(
        title: Text('${widget.title} — ${_index + 1}/${widget.images.length}'),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.images.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => InteractiveViewer(
          minScale: 1,
          maxScale: 5,
          child: Center(
            child: FutureBuilder<Uint8List>(
              future: AdminImageCache.load(widget.api, widget.images[i]),
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const CircularProgressIndicator(color: Colors.white);
                }
                if (snap.hasError || snap.data == null) {
                  return const Text('تعذّر تحميل الصورة', style: TextStyle(color: Colors.white70));
                }
                return Image.memory(snap.data!, fit: BoxFit.contain);
              },
            ),
          ),
        ),
      ),
    );
  }
}

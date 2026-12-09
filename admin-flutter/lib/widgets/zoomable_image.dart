import 'dart:typed_data';

import 'package:flutter/material.dart';

/// صورة بتكبر باللمس: pinch، ودبل تابات بتزوّم على النقطة اللي اتلمست،
/// ودبل تابات تاني بترجّعها لحجمها. بتستخدم في عرض الروشتة بملء الشاشة.
class ZoomableImage extends StatefulWidget {
  const ZoomableImage({
    super.key,
    required this.bytes,
    this.controller,
    this.doubleTapScale = 2.5,
    this.maxScale = 6,
  });

  final Uint8List bytes;

  /// اختياري: للاختبار أو للتحكم من برّه.
  final TransformationController? controller;
  final double doubleTapScale;
  final double maxScale;

  @override
  State<ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<ZoomableImage> {
  late final TransformationController _controller =
      widget.controller ?? TransformationController();
  Offset _lastTap = Offset.zero;

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  bool get _zoomed => _controller.value.getMaxScaleOnAxis() > 1.01;

  void _handleDoubleTap() {
    if (_zoomed) {
      _controller.value = Matrix4.identity();
      return;
    }
    final scale = widget.doubleTapScale;
    final pos = _lastTap;
    _controller.value = Matrix4.identity()
      ..translateByDouble(-pos.dx * (scale - 1), -pos.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: (details) => _lastTap = details.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _controller,
        minScale: 1,
        maxScale: widget.maxScale,
        panEnabled: true,
        scaleEnabled: true,
        // الصورة بتاخد مساحة العرض كلها وبتتوسّط جواها (contain): قبل كده كانت بتترسم
        // بحجمها الطبيعي في النص، فالصورة الصغيرة كانت بتبان صغيرة وسط كانفس أسود فاضي.
        child: Center(
          child: Image.memory(
            widget.bytes,
            fit: BoxFit.contain,
            width: double.infinity,
            height: double.infinity,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
          ),
        ),
      ),
    );
  }
}

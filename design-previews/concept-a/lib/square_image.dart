import 'dart:typed_data';
import 'package:flutter/material.dart';

/// One display policy for uploaded images: full image, centered, padded,
/// with rounded corners. The caller owns the frame size, never the crop.
class SquareImage extends StatelessWidget {
  final ImageProvider image;
  final double? width, height;
  final ImageErrorWidgetBuilder? errorBuilder;
  final String? semanticLabel;
  final EdgeInsetsGeometry padding;
  final double radius;
  const SquareImage({super.key, required this.image, this.width, this.height,
    this.errorBuilder, this.semanticLabel, this.padding = const EdgeInsets.all(6),
    this.radius = 12});
  SquareImage.asset(String path, {super.key, this.width, this.height,
    this.errorBuilder, this.semanticLabel, this.padding = const EdgeInsets.all(6),
    this.radius = 12}) : image = AssetImage(path);
  SquareImage.network(String url, {super.key, this.width, this.height,
    Map<String, String>? headers, this.errorBuilder, this.semanticLabel,
    this.padding = const EdgeInsets.all(6), this.radius = 12})
    : image = NetworkImage(url, headers: headers);
  SquareImage.memory(Uint8List bytes, {super.key, this.width, this.height,
    this.errorBuilder, this.semanticLabel, this.padding = const EdgeInsets.all(6),
    this.radius = 12}) : image = MemoryImage(bytes);
  @override
  Widget build(BuildContext context) => SizedBox(width: width, height: height,
    child: ClipRRect(borderRadius: BorderRadius.circular(radius),
      child: Padding(padding: padding,
        child: Image(image: image, fit: BoxFit.contain, alignment: Alignment.center,
          semanticLabel: semanticLabel, errorBuilder: errorBuilder))));
}

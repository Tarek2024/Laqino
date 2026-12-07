import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api.dart';

/// تحميل صور الروشتات بالتوكن — `/api/files/<id>` محمي، فمينفعش Image.network
/// من غير هيدر التوكن. الكاش في الذاكرة عشان السكرول ميعملش طلبات مكررة.
class AdminImageCache {
  AdminImageCache._();

  static final Map<int, Future<Uint8List>> _cache = {};

  static Future<Uint8List> load(AdminApi api, int fileId) =>
      _cache.putIfAbsent(fileId, () => api.image(fileId));

  static void clear() => _cache.clear();
}

class AuthImage extends StatelessWidget {
  const AuthImage({
    super.key,
    required this.api,
    required this.fileId,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.radius = 10,
  });

  final AdminApi api;
  final int fileId;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: FutureBuilder<Uint8List>(
        future: AdminImageCache.load(api, fileId),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Container(
              width: width,
              height: height,
              color: const Color(0xFFE6EBF3),
              alignment: Alignment.center,
              child: const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          if (snap.hasError || snap.data == null) {
            return Container(
              width: width,
              height: height,
              color: const Color(0xFFE6EBF3),
              alignment: Alignment.center,
              child: const Icon(Icons.broken_image_outlined, color: Color(0xFF7A8699)),
            );
          }
          return Image.memory(
            snap.data!,
            width: width,
            height: height,
            fit: fit,
            gaplessPlayback: true,
          );
        },
      ),
    );
  }
}

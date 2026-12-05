import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

/// في التستات بنقفل الكاش على الدسك: الـcache manager محتاج path_provider
/// وsqflite ومالهمش تنفيذ في بيئة التست. التستات بتختبر إن الصورة متوصّلة
/// بالـURL الصح، وده اللي بيهمنا.
bool netImageDiskCache = true;

/// صورة من النت بكاش على الدسك بدل `Image.network` الخام.
///
/// الصور العامة بتتحفظ على الجهاز فمش بتتحمل تاني مع كل فتحة، و`cacheWidth`
/// بيفكّها بالمقاس اللي القايمة بتعرضه بدل الصورة الأصلية كاملة (أقل ذاكرة
/// وأسرع تمرير في القوايم الطويلة).
///
/// الصور اللي محتاجة توكن (روشتة/هوية/شات) بتفضل `Image.network` ومش بتتحفظ
/// على الدسك عن قصد.
ImageProvider netImage(String url, {int? cacheWidth}) {
  if (!netImageDiskCache) {
    // NetworkImage مباشرة (من غير ResizeImage) عشان التستات اللي بتقرا
    // .url من الـprovider تفضل زي ما هي.
    return NetworkImage(url);
  }
  return CachedNetworkImageProvider(url, maxWidth: cacheWidth);
}

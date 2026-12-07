export 'push_web.dart' if (dart.library.io) 'push_native.dart';

/// بيتنده لما المستخدم يضغط على إشعار: النوع (`kind`) ورقم الطلب/الروشتة (`oid`).
typedef PushOpenHandler = void Function(String kind, String? oid);

abstract class PushService {
  /// بيرجّع توكن FCM، أو null لو الـpush مش متاح على المنصة دي/الجهاز ده.
  Future<String?> start(PushOpenHandler onOpen);

  Future<void> stop();
}

import 'package:flutter/material.dart';
import 'live_screens.dart';
import 'delivery_live.dart';

/// نوع الطلب هو اللي يحدد شاشة التتبع، مش المدخل اللي جاء منه.
/// - [OrderKind.cart]: طلب سلة (محطة أو أكثر، سعر وأكواد لكل محطة) →
///   LiveTrackingPage (GET /api/cart/orders/<id>).
/// - [OrderKind.delivery]: طلب توصيل عادي/قديم (delivery_orders) →
///   DeliveryLiveTrackingPage (GET /api/delivery/orders/<id>).
enum OrderKind { cart, delivery }

/// فتح شاشة تتبع الطلب الصحيحة. كل المداخل (الإشعار، السلة، طلباتي، شاشة
/// الصيدلية، شاشة التوصيل) بتمر من هنا عشان نفس الطلب يوصل لنفس الشاشة دايمًا.
void openOrderTracking(BuildContext context, int orderId, OrderKind kind) {
  if (orderId <= 0) return;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => trackingScreenFor(orderId, kind)));
}

/// الشاشة الصح لنوع الطلب — نقطة واحدة يمر منها كل مدخل.
Widget trackingScreenFor(int orderId, OrderKind kind) => kind == OrderKind.cart
    ? LiveTrackingPage(orderId: orderId)
    : DeliveryLiveTrackingPage(orderId: orderId);

/// نوع الطلب من بيانات الإشعار/البوش: ref_type في جدول notifications
/// ('cart_order' أو 'order')، أو oid_kind في بيانات FCM ('cart'/'delivery').
OrderKind orderKindOf({String? refType, String? oidKind}) {
  if (oidKind == 'cart' || refType == 'cart_order') return OrderKind.cart;
  return OrderKind.delivery;
}

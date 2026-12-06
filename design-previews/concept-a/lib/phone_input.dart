import 'package:flutter/services.dart';

/// فلتر خانة رقم الموبايل: بيمنع الحروف (عربي/إنجليزي) من الدخول. المسموح
/// أرقام لاتينية و + بس، عشان أي إدخال كان ممكن يتقبل قبل كده (زي +20...)
/// يفضل يدخل زي ما هو.
final List<TextInputFormatter> phoneInputFormatters = [
  FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
];

/// قاعدة الرقم المقبول للتسجيل واستعادة كلمة السر — نفس القاعدة القديمة
/// حرفيًا (وبتطابق PHONE في السيرفر). ممنوع تغييرها هنا.
final RegExp _acceptedPhone = RegExp(r'^01[0125]\d{8}$');

bool phoneAccepted(String ph) => _acceptedPhone.hasMatch(ph);

/// رسالة الخطأ للرقم المرفوض (null لو الرقم مقبول). الرقم اللي 10 أرقام
/// بياخد رسالة صريحة بدل الرسالة العامة.
String? phoneFormatError(String ph) {
  if (phoneAccepted(ph)) return null;
  return phoneTenDigitsError(ph) ?? 'رقم الهاتف غير صحيح';
}

/// الرسالة الصريحة للرقم اللي 10 أرقام بس (وإلا null). الدخول بيستخدمها لوحدها
/// من غير ما يرفض أي صيغة تانية السيرفر كان بيقبلها.
String? phoneTenDigitsError(String ph) =>
    RegExp(r'^\d{10}$').hasMatch(ph)
        ? 'رقم الموبايل 10 أرقام بس. لازم يكون 11 رقم ويبدأ بـ 01، مثال: 01012345678'
        : null;

/// واجهة التطبيق الموحّدة: كل حاجة من material مع `Text` مترجم.
///
/// أي شاشة بتعمل `import '../ui.dart';` بدل material بتاخد `Text` بترجمة
/// تلقائية: النص العربي الثابت بيتحوّل للإنجليزي في وضع الإنجليزي، والداتا
/// الجاية من السيرفر (أسماء محلات/منتجات/ناس) بتفضل زي ما هي.
library;

import 'package:flutter/material.dart' as m;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'i18n.dart';

export 'package:flutter/material.dart' hide Text;

// الترجمة متاحة لأي شاشة بتستورد ui.dart
export 'i18n.dart'
    show tr, trArgs, AppLangScope, moneySuffix, fmtNum, sep, joinList, apiErrorText, entityName, entityTitle, notifKindText, installApiErrorLocalizer, pickName;

/// أرقام عربية-هندية (٠-٩) وفارسية (۰-۹) → أرقام ASCII.
/// قرار المالك (7 ديسمبر 2026): كود التسليم لازم يقبل ٦٩٩٥٢٢ و699522 زي بعض.
String normalizeDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0660 && r <= 0x0669) {
      b.writeCharCode(0x30 + (r - 0x0660));
    } else if (r >= 0x06F0 && r <= 0x06F9) {
      b.writeCharCode(0x30 + (r - 0x06F0));
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// رقم من خانة إدخال المستخدم (سعر/كمية/أجرة).
///
/// أرقام عربي/فارسي (٠١٢ / ۰۱۲) والفاصلة العشرية العربية (٫) وفاصل الآلاف (٬)
/// بتتحوّل قبل القراءة: `double.tryParse` لوحده بيرجّع null على «٠١٢»، فسعر
/// الصنف كان بيتخزن 0 من غير أي رسالة.
/// «1,500» = 1500 و«40,5» = 40.5. أكتر من فاصل واحد = نص ملخبط → null بدل ما
/// نقرا رقم غلط. NaN و Infinity → null.
double? parseNumInput(String raw) {
  var s = normalizeDigits(raw)
      .replaceAll('\u066C', '') // فاصل آلاف عربي
      .replaceAll('\u066B', '.') // فاصلة عشرية عربي
      .replaceAll(RegExp(r'\s+'), '')
      .trim();
  if (s.isEmpty) return null;
  final commas = ','.allMatches(s).length;
  final dots = '.'.allMatches(s).length;
  if (commas + dots > 1) return null;
  if (commas == 1) {
    final parts = s.split(',');
    s = parts[1].length == 3 ? parts.join('') : '${parts[0]}.${parts[1]}';
  }
  final v = double.tryParse(s);
  if (v == null || !v.isFinite) return null;
  return v;
}

/// فورماتر للأرقام: بيحوّل العربي لـASCII الأول وبعدين بيرمي أي حاجة مش رقم.
/// `FilteringTextInputFormatter.digitsOnly` لوحده بيرمي الأرقام العربية كلها،
/// فالمستخدم بيكتب وما بيدخلش حاجة.
class DigitsOnlyFormatter extends TextInputFormatter {
  const DigitsOnlyFormatter();
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final out = normalizeDigits(newValue.text).replaceAll(RegExp(r'[^0-9]'), '');
    if (out == newValue.text) return newValue;
    return TextEditingValue(
      text: out,
      selection: TextSelection.collapsed(
          offset: out.length.clamp(0, out.length)),
    );
  }
}


/// مفتاح بحث موحّد للعربي والإنجليزي.
///
/// بيشيل التشكيل والتطويل، ويوحّد الحروف اللي بتتكتب بشكلين
/// (أ/إ/آ → ا، ى → ي، ة → ه، ؤ → و، ئ → ي)، ويرجّع حروف صغيرة للإنجليزي.
/// من غير كده «عربيه» مش بتلاقي «عربية» و«تويوتا» مش بتلاقي «TOYOTA».
String searchKey(String s) {
  var out = normalizeDigits(s).toLowerCase();
  out = out.replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '');
  out = out
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ٱ', 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ئ', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ة', 'ه');
  return out.trim();
}

/// هل النص بيطابق كلمة البحث؟ بحث فاضي = مطابقة (كل النتائج).
bool searchMatches(String text, String query) {
  final q = searchKey(query);
  if (q.isEmpty) return true;
  return searchKey(text).contains(q);
}

/// سهم «كمّل / افتح».
///
/// شيفرونات Material معلّمة بـ `matchTextDirection`، يعني الـ framework نفسه
/// بيقلبها في العربي. فالسهم بيتحدد بالمعنى بس: التقدّم = `chevron_right`
/// (بيطلع شمال في RTL ويمين في LTR)، والرجوع = `arrow_back_ios`.
/// اللي كان غلط في الكود القديم إن صفوف التقدّم كانت حاطّة `chevron_left`،
/// فكانت بتشاور لورا في الاتجاهين.
class ForwardChevron extends StatelessWidget {
  final double? size;
  final Color? color;

  /// النسخة الرفيعة (chevron_*_outlined) — نفس السلوك.
  final bool outlined;
  const ForwardChevron(
      {super.key, this.size, this.color, this.outlined = false});

  @override
  Widget build(BuildContext context) {
    return m.Icon(
        outlined ? m.Icons.chevron_right_outlined : m.Icons.chevron_right,
        size: size,
        color: color);
  }
}

/// سهم «رجوع»: عكس [ForwardChevron] — يمين في العربي وشمال في الإنجليزي.
class BackChevron extends StatelessWidget {
  final double? size;
  final Color? color;

  /// النسخة الرفيعة (chevron_*_outlined) — نفس السلوك.
  final bool outlined;
  const BackChevron(
      {super.key, this.size, this.color, this.outlined = false});

  @override
  Widget build(BuildContext context) {
    return m.Icon(
        outlined ? m.Icons.chevron_left_outlined : m.Icons.arrow_back_ios,
        size: size,
        color: color);
  }
}

/// اتجاه القراءة بيتبع اللغة المختارة (عربي rtl / إنجليزي ltr) بدل ما
/// يتثبّت على rtl. أي شاشة كانت بتلف نفسها في Directionality(rtl) تستخدم دي.
class AppDirectionality extends StatelessWidget {
  final Widget child;
  const AppDirectionality({super.key, required this.child});

  @override
  Widget build(BuildContext context) =>
      Directionality(textDirection: AppSettings.instance.direction, child: child);
}

class Text extends m.StatelessWidget {
  final String data;
  final m.TextStyle? style;
  final m.StrutStyle? strutStyle;
  final m.TextAlign? textAlign;
  final m.TextDirection? textDirection;
  final m.Locale? locale;
  final bool? softWrap;
  final m.TextOverflow? overflow;
  final m.TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final m.TextWidthBasis? textWidthBasis;
  final m.TextHeightBehavior? textHeightBehavior;
  final m.Color? selectionColor;

  const Text(
    this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  });

  @override
  m.Widget build(BuildContext context) {
    // القراءة من النطاق بتسجّل الـText كـdependent: تغيير اللغة بيعيد بناءه
    // في مكانه، حتى لو الأب const أو الشاشة مفتوحة كـroute.
    AppLangScope.of(context);
    return m.Text(
      tr(data),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      selectionColor: selectionColor,
    );
  }
}

/// نص فيه أجزاء ملوّنة/بولد — بيترجم كل جزء لوحده.
class RichTextT extends m.StatelessWidget {
  final m.InlineSpan span;
  final m.TextAlign? textAlign;
  final int? maxLines;
  final m.TextOverflow? overflow;
  const RichTextT(this.span,
      {super.key, this.textAlign, this.maxLines, this.overflow});
  @override
  m.Widget build(BuildContext context) {
    // dependency على النطاق: الترجمة بتحصل هنا (_translate) مش في Text بتاعتنا.
    AppLangScope.of(context);
    return m.Text.rich(
      _translate(span),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  static m.InlineSpan _translate(m.InlineSpan s) {
    if (s is m.TextSpan) {
      return m.TextSpan(
        style: s.style,
        text: s.text == null ? null : tr(s.text!),
        children: s.children?.map(_translate).toList(),
      );
    }
    return s;
  }
}

/// نسخة بترجع `Text` الأصلي بتاع فلاتر (للمكتبات اللي بتطلب النوع ده زي
/// flutter_map) — بترجم برضه.
m.Text plainText(String data, {m.TextStyle? style}) =>
    m.Text(tr(data), style: style);

final _avatarAr = RegExp(r'[\u0600-\u06FF]');

/// حرف الأفاتار من اسم شخص. الاسم بيانات (بيفضل عربي زي ما هو)، بس حرف عربي
/// واحد في واجهة إنجليزية شكل غلط — فبنرجع null وقتها والودجت بيرسم أيقونة.
String? avatarInitialOrNull(String name) {
  final n = name.trim();
  if (n.isEmpty) return null;
  final ch = n.substring(0, 1);
  if (!AppSettings.instance.isArabic && _avatarAr.hasMatch(ch)) return null;
  return ch;
}

/// أفاتار بحرف الاسم، وأيقونة بدل الحرف لما الاسم عربي والواجهة إنجليزية.
class AvatarInitial extends StatelessWidget {
  const AvatarInitial(
    this.name, {
    super.key,
    required this.style,
    this.fallback = m.Icons.person_outline,
    this.fallbackSize = 34,
    this.fallbackColor,
  });

  final String name;
  final TextStyle style;
  final m.IconData fallback;
  final double fallbackSize;
  final Color? fallbackColor;

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final ch = avatarInitialOrNull(name);
    if (ch == null) {
      return Icon(fallback, size: fallbackSize, color: fallbackColor);
    }
    return Text(ch, style: style);
  }
}

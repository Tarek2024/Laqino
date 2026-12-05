/// واجهة التطبيق الموحّدة: كل حاجة من material مع `Text` مترجم.
///
/// أي شاشة بتعمل `import '../ui.dart';` بدل material بتاخد `Text` بترجمة
/// تلقائية: النص العربي الثابت بيتحوّل للإنجليزي في وضع الإنجليزي، والداتا
/// الجاية من السيرفر (أسماء محلات/منتجات/ناس) بتفضل زي ما هي.
library;

import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart';

import 'i18n.dart';

export 'package:flutter/material.dart' hide Text;

// الترجمة متاحة لأي شاشة بتستورد ui.dart
export 'i18n.dart'
    show tr, trArgs, moneySuffix, fmtNum, sep, joinList, apiErrorText, entityName, entityTitle, notifKindText, installApiErrorLocalizer;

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
  m.Widget build(BuildContext context) => m.Text(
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

/// نص فيه أجزاء ملوّنة/بولد — بيترجم كل جزء لوحده.
class RichTextT extends m.StatelessWidget {
  final m.InlineSpan span;
  final m.TextAlign? textAlign;
  final int? maxLines;
  final m.TextOverflow? overflow;
  const RichTextT(this.span,
      {super.key, this.textAlign, this.maxLines, this.overflow});
  @override
  m.Widget build(BuildContext context) => m.Text.rich(
        _translate(span),
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );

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

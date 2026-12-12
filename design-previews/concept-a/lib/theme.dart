import 'square_image.dart';
import './ui.dart';
import 'i18n.dart';
import 'live.dart';
import 'net_image.dart';

/// Laqino Concept A — "سوق جريء" (Bold Market) design tokens.
///
/// الألوان نوعين:
///  - [BrandColors]: ألوان الهوية اللي مبتتغيرش مع الوضع (نيفي/برتقالي/أخضر...).
///  - [AppColors]: ألوان الواجهة اللي بتتغير بين الوضع الفاتح والغامق.
///    كلها getters بترجع من [AppColors.palette] الحالية، فمفيش لون ثابت
///    بيخلّي نص أو كارت مش مقروء في الدارك.
class BrandColors {
  static const navy = Color(0xFF0C1A30);
  static const navy2 = Color(0xFF12285A);
  static const navy3 = Color(0xFF1D3A6E);
  static const orange = Color(0xFFFF6B00);
  static const orangeDark = Color(0xFFE85D00);
  static const green = Color(0xFF00B15E);
  static const red = Color(0xFFE5484D);
  static const amber = Color(0xFFFFB020);
}

/// ألوان الواجهة لوضع واحد (فاتح أو غامق).
class Palette {
  final Color bg; // خلفية الشاشات
  final Color card; // خلفية الكروت والصفوف
  final Color ink; // النص الأساسي
  final Color heading; // العناوين (نيفي في الفاتح، أبيض مائل في الغامق)
  final Color muted; // النص الثانوي
  final Color line; // الحدود والفواصل
  final Color cream; // خلفية دافئة للشرائح/الشارات
  final Color greenSoft; // خلفية خضراء فاتحة (بديل الصور/الشارات)
  const Palette({
    required this.bg,
    required this.card,
    required this.ink,
    required this.heading,
    required this.muted,
    required this.line,
    required this.cream,
    required this.greenSoft,
  });
}

const lightPalette = Palette(
  bg: Color(0xFFF7F9FC),
  card: Color(0xFFFFFFFF),
  ink: Color(0xFF1B2433),
  heading: Color(0xFF0C1A30),
  muted: Color(0xFF7A8699),
  line: Color(0xFFE6EBF2),
  cream: Color(0xFFFFF2E6),
  greenSoft: Color(0xFFE6F7EE),
);

/// الدارك بنفس هوية النيفي/البرتقالي: خلفية نيفي غامقة، كروت أفتح شوية،
/// ونصوص فاتحة — التباين كله فوق 4.5:1 على الكروت والخلفية.
const darkPalette = Palette(
  bg: Color(0xFF0A1526),
  card: Color(0xFF14233A),
  ink: Color(0xFFE9F0F8),
  heading: Color(0xFFF3F7FC),
  muted: Color(0xFF9AA9BF),
  line: Color(0xFF243650),
  cream: Color(0xFF2C1D0E),
  greenSoft: Color(0xFF123024),
);

class AppColors {
  AppColors._();
  static Palette palette = lightPalette;
  static bool get isDark => palette.bg == darkPalette.bg;
  static void use(Palette p) => palette = p;

  static Color get bg => palette.bg;
  static Color get card => palette.card;
  static Color get ink => palette.ink;
  static Color get heading => palette.heading;
  static Color get muted => palette.muted;
  static Color get line => palette.line;
  static Color get cream => palette.cream;
  static Color get greenSoft => palette.greenSoft;
  /// شيب/أيقونة أزرق فاتح: في الدارك خلفية زرقاء غامقة والأيقونة/النص بلون العنوان الفاتح (كان 0xFFEEF3FF ثابت = أبيض تقريبًا).
  static Color get blueSoft => isDark ? const Color(0xFF22345E) : const Color(0xFFEEF3FF);
  static Color get onBlueSoft => isDark ? heading : BrandColors.navy2;
  /// شيب «مميز»: ذهبي بنص كحلي غامق (الأبيض على الذهبي كان تباينه ~2:1).
  static const gold = Color(0xFFC9A227);
  static const onGold = BrandColors.navy;

  // ألوان الهوية — ثابتة في الوضعين.
  static const navy = BrandColors.navy;
  static const navy2 = BrandColors.navy2;
  static const navy3 = BrandColors.navy3;
  static const orange = BrandColors.orange;
  static const orangeDark = BrandColors.orangeDark;
  static const green = BrandColors.green;
  static const red = BrandColors.red;
  static const amber = BrandColors.amber;
}

/// لون أيقونة يبان على الكارت الحالي: ألوان الهوية الغامقة (navy/navy2/navy3)
/// بتختفي على الكارت الغامق في الوضع الداكن، فبنستبدلها بلون العنوان الفاتح.
Color accentOnCard(Color c) {
  if (!AppColors.isDark) return c;
  if (c == AppColors.navy || c == AppColors.navy2 || c == AppColors.navy3) {
    return AppColors.heading;
  }
  return c;
}

/// Cairo text style helper. All numerals in the app are Latin digits.
TextStyle t(double size,
        {FontWeight weight = FontWeight.w400,
        Color? color,
        double? height,
        TextDecoration? decoration,
        Color? decorationColor}) =>
    TextStyle(
        fontFamily: 'Cairo',
        fontSize: size,
        fontWeight: weight,
        color: color ?? AppColors.ink,
        height: height,
        decoration: decoration,
        decorationColor: decorationColor);

TextStyle get titleXl => t(22, weight: FontWeight.w800, color: AppColors.heading);
TextStyle get titleLg => t(18, weight: FontWeight.w800, color: AppColors.heading);
TextStyle get titleMd => t(16, weight: FontWeight.w800, color: AppColors.heading);
TextStyle get titleSm => t(14, weight: FontWeight.w800, color: AppColors.heading);
TextStyle get body => t(14, weight: FontWeight.w400);
TextStyle get bodyBold => t(14, weight: FontWeight.w700);
TextStyle get caption => t(12, weight: FontWeight.w400, color: AppColors.muted);
TextStyle get captionBold => t(12, weight: FontWeight.w700, color: AppColors.muted);

/// Price text, Latin numerals + "ج" (أو "$" في الإنجليزي حسب اللغة).
Widget priceText(num value,
        {double size = 15,
        FontWeight weight = FontWeight.w800,
        Color? color,
        String? suffix}) =>
    _PriceText(value,
        size: size, weight: weight, color: color, suffix: suffix);

/// السعر: `moneySuffix()` بيتحسب وقت البناء، فلازم الـbuild يبقى dependent على
/// نطاق اللغة عشان «ج» تقلب EGP لحظة التبديل.
class _PriceText extends StatelessWidget {
  const _PriceText(this.value,
      {this.size = 15, this.weight = FontWeight.w800, this.color, this.suffix});
  final num value;
  final double size;
  final FontWeight weight;
  final Color? color;
  final String? suffix;
  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return Text('${_fmt(value)}${suffix ?? moneySuffix()}',
        style: t(size, weight: weight, color: color));
  }
}

String _fmt(num v) => fmtNum(v);

/// Warm gradient palettes (blurhash-style placeholders, deterministic per key).
class _WarmPalette {
  final Color a;
  final Color b;
  const _WarmPalette(this.a, this.b);
}

const _warmPalettes = [
  _WarmPalette(Color(0xFFFF6B00), Color(0xFFC2410C)), // orange
  _WarmPalette(Color(0xFFF59E0B), Color(0xFFB45309)), // honey
  _WarmPalette(Color(0xFFEF4444), Color(0xFF991B1B)), // tomato red
  _WarmPalette(Color(0xFFEC4899), Color(0xFF9D174D)), // rose
  _WarmPalette(Color(0xFFB45309), Color(0xFF78350F)), // coffee
  _WarmPalette(Color(0xFFFF8A3D), Color(0xFFEA580C)), // peach
];

_WarmPalette warmFor(String key) {
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _warmPalettes[h % _warmPalettes.length];
}

/// Blurhash-style product visual: layered warm gradients + a large soft
/// ghost icon + a centered icon. Same seed => same gradient, always.
class WarmVisual extends StatelessWidget {
  final String seed;
  final IconData icon;
  final double iconSize;
  final bool centerIcon;
  final BorderRadiusGeometry radius;
  final double? height;
  final double? width;
  final Widget? child;
  const WarmVisual(
      {super.key,
      required this.seed,
      required this.icon,
      this.iconSize = 44,
      this.centerIcon = true,
      this.radius = const BorderRadius.all(Radius.circular(16)),
      this.height,
      this.width,
      this.child});

  @override
  Widget build(BuildContext context) {
    final p = warmFor(seed);
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          colors: [p.a, p.b],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // soft radial light blob, top corner
            Positioned(
              right: -30,
              top: -30,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    Colors.white.withValues(alpha: 0.35),
                    Colors.white.withValues(alpha: 0.0),
                  ]),
                ),
              ),
            ),
            // soft dark blob, bottom corner
            Positioned(
              left: -20,
              bottom: -44,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    Colors.black.withValues(alpha: 0.20),
                    Colors.black.withValues(alpha: 0.0),
                  ]),
                ),
              ),
            ),
            // big soft ghost icon
            Positioned(
              left: -14,
              bottom: -18,
              child: Icon(icon,
                  size: iconSize * 2.4,
                  color: Colors.white.withValues(alpha: 0.16)),
            ),
            if (centerIcon)
              Center(child: Icon(icon, color: Colors.white, size: iconSize)),
            if (child != null) child!,
          ],
        ),
      ),
    );
  }
}

/// Pulsing skeleton placeholder (no packages — simple opacity shimmer).
class SkeletonBox extends StatefulWidget {
  final double height;
  final double width;
  final double radius;
  const SkeletonBox(
      {super.key,
      required this.height,
      this.width = double.infinity,
      this.radius = 12});

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          color: AppColors.line.withValues(alpha: 0.55 + 0.35 * _c.value),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// Styled app SnackBar (navy, floating above the bottom nav).
void showAppSnack(BuildContext context, String message, {IconData? icon}) {
  // الوضع المتصل = بروفة حقيقية: ممنوع كلمة «تجريبي» في أي رسالة.
  if (live.active) {
    message = message
        .replaceAll(RegExp(r'\s*[—-]\s*تجريبي'), '')
        .replaceAll('تجريبي', '')
        .trim();
  }
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(message,
                style: t(13, weight: FontWeight.w700, color: Colors.white)),
          ),
        ],
      ),
      backgroundColor: AppColors.navy,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      duration: const Duration(seconds: 2),
    ),
  );
}

/// Big orange CTA — real Material 3 FilledButton, radius 12.
class OrangeButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;
  final double height;
  const OrangeButton(
      {super.key,
      required this.label,
      this.onTap,
      this.icon,
      this.color,
      this.height = 52});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: color ?? AppColors.orange,
          foregroundColor: AppColors.card,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20),
              const SizedBox(width: 8),
            ],
            Text(label,
                style: t(16, weight: FontWeight.w800, color: Colors.white)),
          ],
        ),
      ),
    );
  }
}

/// Secondary CTA — Material 3 tonal button.
class TonalButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  const TonalButton({super.key, required this.label, this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: FilledButton.tonal(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 6),
            ],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t(14, weight: FontWeight.w800))),
          ],
        ),
      ),
    );
  }
}

/// Real bundled photo; falls back to the warm gradient visual when the
/// asset is null (offline-safe: no network images anywhere).
/// Optional [child] renders as an overlay on top (badges, fav hearts).
class FoodPhoto extends StatelessWidget {
  final String? asset;
  final String seed;
  final IconData icon;
  final double? height;
  final double? width;
  final double iconSize;
  final BorderRadiusGeometry radius;
  final Widget? child;
  const FoodPhoto(
      {super.key,
      required this.asset,
      required this.seed,
      required this.icon,
      this.height,
      this.width,
      this.iconSize = 44,
      this.radius = const BorderRadius.all(Radius.circular(16)),
      this.child});

  @override
  Widget build(BuildContext context) {
    if (asset == null) {
      return WarmVisual(
          seed: seed,
          icon: icon,
          iconSize: iconSize,
          height: height,
          width: width,
          radius: radius,
          child: child);
    }
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: height,
        width: width,
        child: Stack(
          fit: StackFit.expand,
          children: [
            netOrAsset(asset!),
            if (child != null) child!,
          ],
        ),
      ),
    );
  }
}

/// Section header with title + optional action (InkWell ripple).
class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final Color actionColor;
  const SectionHeader(
      {super.key,
      required this.title,
      this.action,
      this.onAction,
      this.actionColor = AppColors.orange});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // العنوان بياخد المساحة الباقية بعد الأكشن، سطر واحد. قبل كده كان
        // Flexible + Spacer (الاتنين flex 1) فالعنوان الإنجليزي كان بياخد نص
        // العرض ويتقطع «Latest market listin…» على شاشة 430.
        Expanded(
            child: Text(title,
                style: titleMd, maxLines: 1, overflow: TextOverflow.ellipsis)),
        if (action != null) const SizedBox(width: 8),
        if (action != null)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Text عادي بسطر واحد، من غير Flexible: الأكشن جوه
                    // Row(mainAxisSize.min) ابن غير flex للـRow الخارجي فبياخد
                    // عرض غير محدود، وFlexible جواه كان هيبقى عرضه صفر
                    // فيختفي نص الأكشن ويفضل الـchevron لوحده.
                    Text(action!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(13,
                            weight: FontWeight.w700, color: actionColor)),
                    ForwardChevron(
                        outlined: true, size: 18, color: actionColor),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Gradient tile with a big icon — used as a photo stand-in (no network images).
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color from;
  final Color to;
  final double size;
  final double iconSize;
  final double radius;
  const IconTile(
      {super.key,
      required this.icon,
      required this.from,
      required this.to,
      this.size = 64,
      this.iconSize = 30,
      this.radius = 16});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [from, to],
        ),
      ),
      child: Icon(icon, color: Colors.white, size: iconSize),
    );
  }
}


/// Fee-explanation card (a5, reused in a6): delivery icon + title +
/// explanatory text + optional footer inside the same card.
/// The live cart passes its own text and the fee value row as footer;
/// the delivery screen passes the a6 wording.
class FeeExplainCard extends StatelessWidget {
  final String title;
  final String text;
  final Widget? footer;
  const FeeExplainCard(
      {super.key,
      this.title = 'أجرة التوصيل المقترحة من الكابتن',
      required this.text,
      this.footer});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.delivery_dining_outlined,
                  color: AppColors.orange),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: titleSm)),
            ],
          ),
          const SizedBox(height: 6),
          Text(text, style: t(12, color: AppColors.muted)),
          if (footer != null) ...[
            const SizedBox(height: 12),
            footer!,
          ],
        ],
      ),
    );
  }
}

/// Cream cash/COD notice (a5, reused in a6): info icon + the rule,
/// stated plainly. The live cart passes the verbatim shop-order line;
/// the delivery screen passes the fare-cash line.
class CodNoticeCard extends StatelessWidget {
  final String text;
  const CodNoticeCard(
      {super.key,
      this.text =
          'المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط'});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: AppColors.orange.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outlined, color: AppColors.orange, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: t(13, weight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

/// Small stat pill: icon + value.
class StatPill extends StatelessWidget {
  final IconData icon;
  final String value;
  final Color color;
  const StatPill(
      {super.key,
      required this.icon,
      required this.value,
      this.color = AppColors.amber});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        // في الوضع الداكن الكارت نفسه غامق: نستخدم خلفية أغمق عشان الحد يبان.
        color: AppColors.isDark ? AppColors.bg : AppColors.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accentOnCard(color)),
          const SizedBox(width: 4),
          Text(value, style: t(12, weight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Standard white card, radius 16 — real Material 3 Card with elevation.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  /// إطار بلون مختلف: بنستخدمه لبروز طلب جديد جاي من إشعار.
  final Color? borderColor;
  const AppCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(12),
      this.onTap,
      this.borderColor});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shadowColor: AppColors.navy.withValues(alpha: 0.18),
      surfaceTintColor: AppColors.card,
      color: AppColors.card,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: borderColor ?? AppColors.line,
            width: borderColor == null ? 1 : 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : InkWell(
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// REAL BRAND — real logo asset from the repo (~/laqino/static/assets/logo.jpg)
// ---------------------------------------------------------------------------

/// Round pin mark cropped from the real logo (navy pin + orange L + dot).
/// The crop (assets/logo-mark.jpg) is the pin only; shown in a circle so
/// the navy field reads as a badge on any background.
class LaqinoLogoMark extends StatelessWidget {
  final double size;
  const LaqinoLogoMark({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    // الشعار بيعتمد على الوضع (فاتح/غامق): بنعيد بناه مع تغيير الإعدادات،
    // وإلا الصفحة المفتوحة تفضل شايفة لون الوضع القديم بعد قلب الثيم.
    return AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) {
        final img = ClipOval(
          child: Image.asset('assets/logo-mark.jpg',
              width: size, height: size, fit: BoxFit.cover),
        );
        // العلامة نفسها كحلي على كحلي في الوضع الداكن (~1.05:1): بنحطها على دايرة
        // فاتحة بنفس المقاس، فالمقاس والتخطيط مايتغيّروش والتباين يبقى مقروء.
        if (!AppColors.isDark) return img;
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: AppColors.line),
          ),
          child: img,
        );
      },
    );
  }
}

/// Wordmark "لاقينو" in Cairo ExtraBold: navy letters, ق in orange.
class LaqinoWordmark extends StatelessWidget {
  final double size;
  final Color? navyColor;
  const LaqinoWordmark({super.key, this.size = 32, this.navyColor});

  @override
  Widget build(BuildContext context) {
    // زي LaqinoLogoMark: لون الحروف بيتبع الوضع، فلازم يتعيد بناه مع تغييره.
    return AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) {
        final ink = navyColor ??
            (AppColors.isDark ? AppColors.heading : AppColors.navy);
        return RichText(
          text: TextSpan(
            style: t(size, weight: FontWeight.w900, color: ink),
            children: [
              const TextSpan(text: 'لا'),
              TextSpan(
                  text: 'ق',
                  style: t(size, weight: FontWeight.w900, color: AppColors.orange)),
              const TextSpan(text: 'ينو'),
            ],
          ),
        );
      },
    );
  }
}

/// Full brand lockup for the login screen: pin mark + wordmark + tagline.
class LaqinoLockup extends StatelessWidget {
  final double markSize;
  final double wordSize;
  const LaqinoLockup({super.key, this.markSize = 110, this.wordSize = 34});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        LaqinoLogoMark(size: markSize),
        const SizedBox(height: 12),
        LaqinoWordmark(size: wordSize),
        const SizedBox(height: 2),
        Text('ابعت... والباقي علينا',
            style: t(15,
                weight: FontWeight.w700, color: AppColors.orange)),
      ],
    );
  }
}

/// Google "G" drawn with CustomPaint (four brand colors, no network asset).
class GoogleGIcon extends StatelessWidget {
  final double size;
  const GoogleGIcon({super.key, this.size = 22});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(size, size), painter: _GoogleGPainter());
  }
}

class _GoogleGPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 1;
    final w = size.width * 0.42; // stroke width
    Paint arc(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.butt;
    const deg = 3.141592653589793 / 180;
    // Red top, yellow right, green bottom, blue left (clockwise, y-down).
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.78), -135 * deg,
        90 * deg, false, arc(const Color(0xFFEA4335)));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.78), -45 * deg,
        90 * deg, false, arc(const Color(0xFFFBBC05)));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.78), 45 * deg,
        90 * deg, false, arc(const Color(0xFF34A853)));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r * 0.78), 135 * deg,
        90 * deg, false, arc(const Color(0xFF4285F4)));
    // Blue horizontal bar, center to right edge.
    canvas.drawRect(
        Rect.fromLTWH(c.dx, c.dy - w / 2, r * 0.78, w),
        Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Asset path or (live mode) full http(s) URL from the test server.
Widget netOrAsset(String path, {BoxFit fit = BoxFit.contain}) {
  if (path.startsWith('http')) {
    return SquareImage(
        image: netImage(path),
        errorBuilder: (_, __, ___) =>
            Container(color: AppColors.line, child: Icon(Icons.image_not_supported_outlined, color: AppColors.card)));
  }
  return SquareImage.asset(path);
}

/// مقياس خط النظام الحالي (بيتظبط في main قبل بناء الشجرة) — الكروت
/// بتستخدمه عشان الارتفاع يكبر مع تكبير الخط بدل ما يحصل overflow.
double gTextScale = 1.0;

/// ثيمات التطبيق: نفس هوية النيفي/البرتقالي في الوضعين.
class AppTheme {
  AppTheme._();

  static ThemeData build(Palette p) {
    final dark = p == darkPalette;
    final scheme = ColorScheme.fromSeed(
      seedColor: BrandColors.orange,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: BrandColors.orange,
      secondary: BrandColors.navy,
      surface: p.card,
    );
    return ThemeData(
      fontFamily: 'Cairo',
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.bg,
      cardColor: p.card,
      dividerColor: p.line,
      colorScheme: scheme,
      iconTheme: IconThemeData(color: p.ink),
      dialogTheme: DialogThemeData(backgroundColor: p.card),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.card),
      dividerTheme: DividerThemeData(color: p.line),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: BrandColors.navy,
        indicatorColor: BrandColors.orange,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : Colors.white60)),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : Colors.white60,
            size: 22)),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: BrandColors.navy,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      useMaterial3: true,
    );
  }

  // الثيمات بتتبني مرة واحدة وبتتخزن: بناء ThemeData (ColorScheme.fromSeed)
  // كان بيتكرر مع كل rebuild للشجرة، يعني ~3ms × 2 مع كل تبديل لغة أو وضع.
  static final ThemeData light = build(lightPalette);
  static final ThemeData dark = build(darkPalette);
}

/// حالة فاضية موحّدة: مفيش بيانات حقيقية من السيرفر، فبنقولها بوضوح —
/// مفيش محتوى تجريبي بيتعرض مكانها.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? note;
  final Widget? action;
  const EmptyState(
      {super.key, required this.icon, required this.title, this.note, this.action});
  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: AppColors.muted),
          const SizedBox(height: 10),
          Text(title, style: titleSm, textAlign: TextAlign.center),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(note!, style: caption, textAlign: TextAlign.center),
          ],
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}

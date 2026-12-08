/// كارت إعلانات الرئيسية — الشكل المعتمد بعد ملاحظات المالك (8 ديسمبر 2026):
///
/// - الصورة بنسبة 16:9 وبت**تملأ** المربع (cover) بدل ما تتحط جواه كاملة،
///   فمفيش فراغات على الجنبين وصورة 1200×800 مش بتصغر لـ120 بكسل.
/// - شارة «عرض» على الصورة، عنوان واضح، وصف سطرين، و**زرار واحد**.
/// - الكارت كله (الصورة والعنوان والوصف والزرار) بيتداس عليه ضغطة واحدة.
///
/// الكارت هنا هو نفسه اللي لوحة الإدارة بتعاينه قبل الحفظ
/// (`static/js/admin.js` → previewHomeCampaign)، فأي تغيير في المقاسات
/// لازم يتعمل في الاتنين مع بعض.
library;

import 'dart:async';

import 'ui.dart';
import 'theme.dart';
import 'region_badge.dart';

/// نسبة صورة الكارت. لوحة الإدارة بتتحقق من نفس النسبة (16:9).
const double campaignImageAspect = 16 / 9;

/// الحد الأدنى لحجم صورة الإعلان اللي بيتحفظ: 1200×675 = 16:9.
const int campaignMinImageWidth = 1200;
const int campaignMinImageHeight = 675;

/// وجهة الضغط في التطبيق. السيرفر بيبعت روابط الويب (`href`) في
/// `/api/home-campaigns`، والتطبيق بيحوّلها لشاشة جواه.
enum CampaignTarget {
  external,
  market,
  restaurants,
  health,
  delivery,
  account,
  web,
  unknown,
}

/// شاشات `destination_type=screen` زي ما هي في server.py (HOME_CAMPAIGN_SCREENS).
/// «services» ملهاش شاشة في التطبيق، فبتتفتح على الويب بدل ما الضغط يضيع.
const Map<String, CampaignTarget> _screenTargets = {
  'medical.home': CampaignTarget.health,
  'medical.prescription': CampaignTarget.health,
  'medical.ask': CampaignTarget.health,
  'medical.doctors': CampaignTarget.health,
  'medical.labs': CampaignTarget.health,
  'medical.products': CampaignTarget.health,
  'market.home': CampaignTarget.market,
  'market.add': CampaignTarget.market,
  'services': CampaignTarget.web,
  'delivery': CampaignTarget.delivery,
  'account': CampaignTarget.account,
};

/// تحويل `href` لوجهة داخل التطبيق. دالة نقية (مفيش context ولا state)
/// عشان تتغطى بالتست على الروابط الحقيقية اللي السيرفر بيبعتها.
///
/// كانت المشكلة: الدالة القديمة كانت بتدور على `section=` بس، والسيرفر
/// بيبعت `/?screen=medical.prescription` و`/?screen=delivery`، فالإعلانين
/// دول كانوا بيرجعوا من غير أي حاجة تحصل (ضغط من غير نتيجة).
CampaignTarget campaignTargetOf(String href) {
  final h = href.trim();
  if (h.isEmpty) return CampaignTarget.unknown;
  if (h.startsWith('http://') || h.startsWith('https://')) {
    return CampaignTarget.external;
  }
  if (h.startsWith('/shops')) return CampaignTarget.restaurants;
  if (h.startsWith('/market')) return CampaignTarget.market;
  if (h.startsWith('/pharmacy')) return CampaignTarget.health;
  if (h.startsWith('/contact')) return CampaignTarget.web;
  final q = Uri.tryParse(h)?.queryParameters ?? const <String, String>{};
  final screen = q['screen'];
  if (screen != null && screen.isNotEmpty) {
    return _screenTargets[screen] ?? CampaignTarget.web;
  }
  switch (q['section']) {
    case 'medical':
      return CampaignTarget.health;
    case 'delivery':
      return CampaignTarget.delivery;
    case 'services':
      return CampaignTarget.web;
  }
  if (q['account'] == '1') return CampaignTarget.account;
  if (q['market-add'] == '1') return CampaignTarget.market;
  // الرئيسية نفسها: مفيش حاجة تتفتح، ومش عايزين نقفل على الويب بلا داعي.
  if (h == '/' || h == '') return CampaignTarget.unknown;
  return CampaignTarget.web;
}

/// نص الزرار: فعل واحد واضح لكل وجهة بدل «اعرف أكتر» المبهمة.
///
/// النص بيمر على tr() عشان الوضع الإنجليزي يترجمه (القاموس في i18n_en.dart)؛
/// من غيرها كان الزرار بيفضل عربي والعميل الإنجليزي بيشوف نص عربي.
String campaignCtaLabel(CampaignTarget t) {
  switch (t) {
    case CampaignTarget.restaurants:
      return tr('شوف المطاعم');
    case CampaignTarget.market:
      return tr('افتح السوق');
    case CampaignTarget.delivery:
      return tr('اطلب دليفري');
    case CampaignTarget.health:
      return tr('افتح الخدمات الطبية');
    case CampaignTarget.account:
      return tr('افتح حسابي');
    case CampaignTarget.external:
      return tr('افتح الرابط');
    case CampaignTarget.web:
      return tr('اعرف أكتر');
    case CampaignTarget.unknown:
      return tr('اعرض العرض');
  }
}

/// كارت إعلان واحد.
class CampaignCard extends StatelessWidget {
  final Map campaign;
  final VoidCallback onTap;

  /// الصورة: التطبيق بيبعت netImage، والتست بيبعت MemoryImage بنفس الصورة.
  final ImageProvider? image;
  final double width;

  const CampaignCard({
    super.key,
    required this.campaign,
    required this.onTap,
    this.image,
    this.width = 300,
  });

  @override
  Widget build(BuildContext context) {
    final id = (campaign['id'] as num?)?.toInt() ?? 0;
    final title = '${campaign['title'] ?? ''}'.trim();
    final desc = '${campaign['description'] ?? ''}'.trim();
    final target = campaignTargetOf('${campaign['href'] ?? ''}');
    // نص الزرار: لو الإدارة كتبت نص بنفسها بنعرضه زي ما هو (ومش بنترجمه —
    // ده نص المالك)، وإلا النص المحسوب من الوجهة (campaignCtaLabel).
    final ctaOverride = '${campaign['cta_label'] ?? ''}'.trim();
    final regionBadge = outOfRegionBadge(campaign, compact: true);
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: AppColors.heading.withValues(alpha: 0.07),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('campaign_card_$id'),
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _imageBox(id, regionBadge),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 22,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(title,
                              style: titleMd,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 34,
                        child: Align(
                          alignment: AlignmentDirectional.topStart,
                          child: Text(desc,
                              style: caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 42,
                        width: double.infinity,
                        child: FilledButton(
                          key: Key('campaign_cta_$id'),
                          onPressed: onTap,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.orange,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                    ctaOverride.isNotEmpty
                                        ? ctaOverride
                                        : campaignCtaLabel(target),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t(14,
                                        weight: FontWeight.w800,
                                        color: Colors.white)),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.chevron_right_rounded,
                                  size: 18, color: Colors.white),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _imageBox(int id, Widget? regionBadge) {
    return AspectRatio(
      key: Key('campaign_image_$id'),
      aspectRatio: campaignImageAspect,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image != null)
            Image(
              image: image!,
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (_, __, ___) => _placeholder(),
            )
          else
            _placeholder(),
          // تعتيم خفيف من فوق عشان شارة «عرض» تبان على أي صورة.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Container(
                height: 54,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.30),
                      Colors.black.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            top: 10,
            start: 10,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.orange,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('عرض',
                    style: t(11, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ),
          if (regionBadge != null)
            PositionedDirectional(
              bottom: 8,
              start: 8,
              child: IgnorePointer(child: regionBadge),
            ),
        ],
      ),
    );
  }

  Widget _placeholder() => Container(
        color: AppColors.cream,
        alignment: Alignment.center,
        child: Icon(Icons.image_outlined, size: 34, color: AppColors.muted),
      );
}

/// طريقة عرض الإعلانات. الكارت نفسه (CampaignCard) مش عارف حاجة عن الحاوية،
/// فتبديل طريقة العرض = تغيير القيمة دي في مكان واحد (home.dart).
enum CampaignLayout {
  /// كروت جنب بعض بالسحب، والكارت اللي بعده بيبان جزء منه.
  carousel,

  /// كارت واحد بس على الشاشة، بيتقلب بالسحب (وفيه نقط تحت).
  single,
}

/// الحاوية اللي بتعرض الإعلانات في الرئيسية. بتختار بين [CampaignLayout]
/// من غير ما تلمس الكارت، عشان قرار المالك على طريقة العرض يتنفذ من سطر واحد.
class CampaignsSection extends StatefulWidget {
  final List<Map> campaigns;
  final void Function(Map campaign) onTap;
  final ImageProvider? Function(Map campaign)? imageFor;
  final CampaignLayout layout;

  /// تقليب تلقائي كل [rotateEvery] — بيتطبق على [CampaignLayout.single] بس.
  final bool autoRotate;
  final Duration rotateEvery;
  final double maxCardWidth;

  /// الشاشة اللي فيها الإعلانات ظاهرة دلوقتي؟ الرئيسية بتبعت `false` لما
  /// المستخدم يروح تبويب تاني، فالمؤقت يقف وميقلبش في الخلفية.
  final bool visible;

  const CampaignsSection({
    super.key,
    required this.campaigns,
    required this.onTap,
    this.imageFor,
    this.layout = CampaignLayout.carousel,
    this.autoRotate = false,
    this.rotateEvery = const Duration(seconds: 6),
    this.maxCardWidth = 330,
    this.visible = true,
  });

  @override
  State<CampaignsSection> createState() => _CampaignsSectionState();
}

class _CampaignsSectionState extends State<CampaignsSection>
    with WidgetsBindingObserver {
  /// هامش صفحة وضع الكارت الواحد (16 على كل جنب = 32 من عرض الشاشة).
  static const double _singlePageMargin = 16;

  final PageController _pages = PageController();
  Timer? _timer;
  int _page = 0;

  /// أول لمسة أو سحبة من المستخدم بتوقف التقليب التلقائي **نهائي** — مش
  /// بيرجع بعد شوية. التقليب للي مش بيمسك الموبايل، أول ما يمسك بيبقى هو المتحكم.
  bool _userTookOver = false;

  /// التطبيق في المقدمة؟ (تطبيق تاني مفتوح = المؤقت واقف)
  bool _appResumed = true;

  bool _precached = false;

  bool get _shouldRotate =>
      widget.layout == CampaignLayout.single &&
      widget.autoRotate &&
      !_userTookOver &&
      widget.visible &&
      _appResumed &&
      widget.campaigns.length > 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precacheAll();
  }

  @override
  void didUpdateWidget(covariant CampaignsSection old) {
    super.didUpdateWidget(old);
    if (old.layout != widget.layout ||
        old.autoRotate != widget.autoRotate ||
        old.visible != widget.visible ||
        old.campaigns.length != widget.campaigns.length) {
      _syncTimer();
    }
    if (old.campaigns.length != widget.campaigns.length) _precacheAll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _appResumed) return;
    _appResumed = resumed;
    _syncTimer();
  }

  /// تحميل صور كل الإعلانات أول ما الصفحة تفتح، مش وقت التقليب — عشان
  /// أول تقليبة متطلعش بكارت فاضي وهو لسه بيحمّل.
  void _precacheAll() {
    if (_precached || widget.imageFor == null) return;
    if (widget.campaigns.isEmpty) return;
    _precached = true;
    for (final c in widget.campaigns) {
      final p = widget.imageFor!(c);
      if (p == null) continue;
      precacheImage(p, context).catchError((Object _) {});
    }
  }

  /// أول تفاعل: وقف نهائي.
  void _takeOver() {
    if (_userTookOver) return;
    _userTookOver = true;
    _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!_shouldRotate) return;
    _timer = Timer.periodic(widget.rotateEvery, (_) {
      if (!mounted || !_pages.hasClients) return;
      if (!_shouldRotate) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return; // شاشة تانية فوق الرئيسية
      final next = (_page + 1) % widget.campaigns.length;
      _pages.animateToPage(next,
          duration: const Duration(milliseconds: 450), curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.layout == CampaignLayout.carousel) {
      return CampaignCarousel(
        campaigns: widget.campaigns,
        onTap: widget.onTap,
        imageFor: widget.imageFor,
        maxCardWidth: widget.maxCardWidth,
      );
    }
    return LayoutBuilder(builder: (context, c) {
      // كارت واحد: عرض الصفحة ناقص هامش 16 على كل جنب، من غير سقف 330 بتاع
      // وضع السحب (السقف ده موجود عشان الكارت اللي بعده يبان جزئيًا في
      // الكاروسيل، ومالوش لازمة هنا)، والكارت متوسّط في نص الصفحة.
      final cw = c.maxWidth > _singlePageMargin * 2
          ? c.maxWidth - _singlePageMargin * 2
          : c.maxWidth;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: CampaignCarousel.heightFor(cw),
            child: Listener(
              // أي لمسة (ضغطة أو بداية سحب) بتوقف التقليب التلقائي للأبد.
              onPointerDown: (_) => _takeOver(),
              child: PageView.builder(
              key: const Key('campaign_pager'),
              controller: _pages,
              itemCount: widget.campaigns.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) {
                final a = widget.campaigns[i];
                return Center(
                  child: CampaignCard(
                    campaign: a,
                    width: cw,
                    image: widget.imageFor?.call(a),
                    onTap: () => widget.onTap(a),
                  ),
                );
              },
              ),
            ),
          ),
          if (widget.campaigns.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < widget.campaigns.length; i++)
                    Container(
                      width: _page == i ? 18 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: _page == i ? AppColors.orange : AppColors.line,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }
}

/// شريط الإعلانات: كروت 16:9 بعرض واحد، جنب بعض، والكارت اللي بعده بيبان
/// جزء منه عشان يبقى واضح إن فيه تمرير أفقي.
class CampaignCarousel extends StatelessWidget {
  final List<Map> campaigns;
  final void Function(Map campaign) onTap;
  final ImageProvider? Function(Map campaign)? imageFor;
  final double maxCardWidth;
  final EdgeInsetsGeometry padding;

  const CampaignCarousel({
    super.key,
    required this.campaigns,
    required this.onTap,
    this.imageFor,
    this.maxCardWidth = 330,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  /// عرض الكارت: 86% من الشاشة (الباقي بيفضح الكارت اللي بعده)، وبحد أقصى
  /// [maxCardWidth] على التابلت.
  static double cardWidthFor(double available, {double maxCardWidth = 330}) {
    final w = available * 0.86;
    return w > maxCardWidth ? maxCardWidth : w;
  }

  /// ارتفاع الشريط = صورة 16:9 + جسم الكارت (عنوان 22 + وصف 34 + زرار 42
  /// + هوامش 32) + 6 بكسل سماحية.
  static double heightFor(double cardWidth) =>
      cardWidth / campaignImageAspect + 136;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final cw = cardWidthFor(constraints.maxWidth, maxCardWidth: maxCardWidth);
      return SizedBox(
        height: heightFor(cw),
        child: ListView.separated(
          key: const Key('campaign_carousel'),
          scrollDirection: Axis.horizontal,
          padding: padding,
          itemCount: campaigns.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) {
            final c = campaigns[i];
            return CampaignCard(
              campaign: c,
              width: cw,
              image: imageFor?.call(c),
              onTap: () => onTap(c),
            );
          },
        ),
      );
    });
  }
}

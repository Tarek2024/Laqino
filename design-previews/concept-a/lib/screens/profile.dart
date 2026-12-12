import '../ui.dart';
import '../i18n.dart';
import 'about_page.dart';
import 'my_delivery_orders.dart';
import 'my_listings_live.dart';
import 'favorites.dart';
import '../data.dart';
import '../guest_gate.dart';
import '../live.dart';
import '../push.dart';
import '../theme.dart';
import 'chat_list.dart';
import 'crash_report.dart';
import 'circle/circle_home.dart';
import 'courier_dashboard.dart';
import 'pharmacy_dashboard.dart';
import 'join.dart';
import 'notifications.dart';
import 'region.dart';
import 'shop_dashboard.dart';

/// Screen 7 — Profile + notifications.
class ProfileTab extends StatefulWidget {
  final VoidCallback onLogout;
  ProfileTab({super.key, required this.onLogout});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  /// اختيار اللغة: شيت بسيط بنفس هوية التصميم، والاختيار بيطبق فورًا.
  Future<void> _pickLanguage() async {
    final st = AppSettings.instance;
    final picked = await showModalBottomSheet<AppLang>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => AppDirectionality(
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('اللغة', style: titleSm),
                ),
              ),
              for (final e in const [
                (AppLang.ar, 'العربية'),
                (AppLang.en, 'English')
              ])
                ListTile(
                  key: Key(e.$1 == AppLang.ar
                      ? 'settings_lang_ar'
                      : 'settings_lang_en'),
                  title: Text(e.$2),
                  trailing: st.lang == e.$1
                      ? const Icon(Icons.check, color: AppColors.orange)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(e.$1),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await st.setLang(picked);
  }

  Future<void> _passwordDialog(BuildContext context) async {
    final o = TextEditingController(), n = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) {
        AppLangScope.of(c);
        return AlertDialog(
        title: Text('تغيير كلمة السر'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: Key('old_pw'), controller: o, obscureText: true, decoration: InputDecoration(labelText: tr('الحالية'))),
          TextField(key: Key('new_pw'), controller: n, obscureText: true, decoration: InputDecoration(labelText: tr('الجديدة (8 أحرف على الأقل)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('تغيير')),
        ],
      );
      },
    );
    if (ok != true || !mounted) return;
    try {
      await live.client.changePassword(o.text, n.text);
      if (mounted) showAppSnack(this.context, 'تم تغيير كلمة السر', icon: Icons.check_circle_outline);
    } catch (e) {
      if (mounted) showAppSnack(this.context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'), icon: Icons.error_outline);
    }
  }

  Future<void> _deleteDialog(BuildContext context) async {
    final p = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) {
        AppLangScope.of(c);
        return AlertDialog(
        title: Text('حذف الحساب نهائيًا؟'),
        content: TextField(key: Key('del_pw'), controller: p, obscureText: true, decoration: InputDecoration(labelText: tr('اكتب كلمة السر للتأكيد'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('احذف')),
        ],
      );
      },
    );
    if (ok != true || !mounted) return;
    try {
      await live.client.deleteAccount(p.text);
      await live.signOut();
      widget.onLogout();
    } catch (e) {
      if (mounted) showAppSnack(this.context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'), icon: Icons.error_outline);
    }
  }

  static const _roleLabels = {
    'customer': 'عميل',
    'courier': 'مندوب',
    'owner': 'صاحب محل',
    'provider': 'صيدلية',
    'admin': 'إدارة',
    'staff': 'إدارة',
  };

  /// شارة الدور بتتبني من صلاحيات الحساب الفعلية (صيدلية/محل/مندوب) مش من
  /// عمود users.role لوحده: حساب الصيدلية دوره customer في /me، فكانت الشارة
  /// بتطلع «عميل» أو «مستخدم» لحساب صيدلية معتمد (D-02). الأدمن/الموظف ليهم
  /// الأولوية لأنهم بيدخلوا من لوحة الويب.
  String _roleLabel() {
    final r = live.userRole;
    if (r == 'admin' || r == 'staff') return _roleLabels[r]!;
    if (live.canPharmacy) return 'صيدلية';
    if (live.canShop) return 'صاحب محل';
    if (live.isCourierAccount) return 'مندوب';
    return _roleLabels[r] ?? 'عميل';
  }

  @override
  void initState() {
    super.initState();
    if (live.active) {
      // حدّث صلاحيات الحساب (مندوب/صيدلية/محل) كل مرة تفتح «حسابي» —
      // موافقة الأدمن تظهر فورًا من غير تسجيل خروج ودخول.
      live.refreshAccount();
      live.loadProfile().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 56, 16, 24),
          decoration: BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(24),
              bottomRight: Radius.circular(24),
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.orange,
                      borderRadius: BorderRadius.circular(36),
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                    // الزائر: أيقونة شخص بدل حرف اسم وهمي (قرار المالك 8 ديسمبر).
                    child: Center(
                        child: live.active &&
                                (live.userName ?? '').isNotEmpty
                            ? AvatarInitial(live.userName!,
                                style: t(30,
                                    weight: FontWeight.w900,
                                    color: Colors.white),
                                fallbackSize: 34,
                                fallbackColor: Colors.white)
                            : const Icon(Icons.person_outline,
                                size: 34, color: Colors.white)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                  live.active
                                      ? (live.userName ?? 'مستخدم')
                                      : tr('زائر'),
                                  key: const Key('profile_name'),
                                  overflow: TextOverflow.ellipsis,
                                  style: t(20,
                                      weight: FontWeight.w800,
                                      color: Colors.white)),
                            ),
                            // شارة التوثيق للحساب الحقيقي بس — مفيش شارة على زائر.
                            if (live.active) ...[
                              const SizedBox(width: 6),
                              const Icon(Icons.verified_outlined,
                                  size: 18, color: AppColors.green),
                            ],
                          ],
                        ),
                        // RichTextT بيترجم كل جزء وقت الرسم: التركيب
                        // «رقم • دور» مش مفتاح قاموس، فلو اتبنى وقت build
                        // بيفضل بلغة قديمة بعد التبديل.
                        RichTextT(
                            TextSpan(
                              style: t(12,
                                  weight: FontWeight.w600,
                                  color: Colors.white70),
                              text: live.active
                                  ? '${live.userPhone ?? ''} • '
                                  : 'تصفح بدون حساب — سجّل دخولك عشان تطلب وتشتري',
                              children: live.active
                                  ? [TextSpan(text: _roleLabel())]
                                  : null,
                            ),
                            key: const Key('profile_subtitle')),
                      ],
                    ),
                  ),
                  // الزائر: زرار دخول مكان «تعديل». مفيش تعديل على حساب مش موجود.
                  if (live.active)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.card.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('تعديل',
                          style: t(12,
                              weight: FontWeight.w800, color: Colors.white)),
                    )
                  else
                    GestureDetector(
                      key: const Key('profile_login_chip'),
                      onTap: () => openLoginScreen(context: context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: kLoginBlue,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(tr('دخول'),
                            style: t(12,
                                weight: FontWeight.w800, color: Colors.white)),
                      ),
                    ),
                ],
              ),
              // إحصائيات الحساب للحساب الحقيقي بس — «24 طلب» الوهمي اتشال
              // للزائر (قرار المالك 8 ديسمبر 2026).
              if (live.active) ...[
                const SizedBox(height: 18),
                Row(
                  children: [
                    _stat('${live.orderCount ?? 0}', 'طلب'),
                  ],
                ),
              ],
            ],
          ),
        ),
        // دعوة الدخول الزرقاء للزائر: نفس لون رسالة «لازم تسجيل دخول».
        if (!live.active) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('profile_guest_login'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => openLoginScreen(context: context),
                child: Ink(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: kLoginBlue,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(children: [
                    const Icon(Icons.login_outlined,
                        color: Colors.white, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('سجّل دخولك أو اعمل حساب'),
                                style: t(14,
                                    weight: FontWeight.w900,
                                    color: Colors.white)),
                            const SizedBox(height: 2),
                            Text(tr('عشان تطلب وترفع روشتة وتنشر إعلان'),
                                style: t(12,
                                    weight: FontWeight.w600,
                                    color: Colors.white70)),
                          ]),
                    ),
                    const ForwardChevron(
                        color: Colors.white, size: 20),
                  ]),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        // «طلباتي» — زي main: طلبات الدليفري بتفضل ظاهرة في «حسابي» دايمًا
        // (الجاري منها يوصّل لشاشة المتابعة الحية في أي وقت).
        if (live.active) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const MyDeliveryOrdersPage())),
              child: Row(children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(color: AppColors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.local_shipping_outlined, color: AppColors.orange, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('طلباتي', style: titleSm),
                  const SizedBox(height: 2),
                  Text('تابع طلبات الدليفري الجارية والسابقة', style: t(12, color: AppColors.muted)),
                ])),
                ForwardChevron(color: AppColors.muted),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              key: const Key('profile_my_listings'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MyListingsPage())),
              child: Row(children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(color: AppColors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.storefront_outlined, color: AppColors.orange, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('إعلاناتي', style: titleSm),
                  const SizedBox(height: 2),
                  Text('عدّل أو احذف إعلاناتك في السوق', style: t(12, color: AppColors.muted)),
                ])),
                ForwardChevron(color: AppColors.muted),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              key: const Key('profile_favorites'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FavoritesScreen())),
              child: Row(children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(color: AppColors.orange.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.favorite_border, color: AppColors.orange, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('مفضلتي', style: titleSm),
                  const SizedBox(height: 2),
                  Text('الإعلانات اللي حفظتها من السوق', style: t(12, color: AppColors.muted)),
                ])),
                ForwardChevron(color: AppColors.muted),
              ]),
            ),
          ),
          const SizedBox(height: 16),
        ],
        // طلب انضمام لسه تحت المراجعة: بدل ما «حسابي» تبان فاضية بلا أي لوحة،
        // بنقول صريح إن الطلب وصل وأن اللوحة بتتفتح بعد الاعتماد.
        if (live.active &&
            (live.courierPending || live.pharmacyPending || live.shopPending)) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.hourglass_top_outlined, color: AppColors.orange),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('طلبك تحت المراجعة', key: const Key('app_pending'), style: bodyBold),
                    if (live.courierPending) ...[
                      const SizedBox(height: 2),
                      Text('طلب الانضمام كمندوب وصل للإدارة — لوحة الدليفري بتتفتح بعد الاعتماد.', style: caption),
                    ],
                    if (live.pharmacyPending) ...[
                      const SizedBox(height: 2),
                      Text('طلب الصيدلية وصل للإدارة — لوحة الصيدلية بتتفتح بعد الاعتماد.', style: caption),
                    ],
                    if (live.shopPending) ...[
                      const SizedBox(height: 2),
                      Text('طلب المحل وصل للإدارة — لوحة المحل بتتفتح بعد الاعتماد.', style: caption),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 8),
        // Notifications: demo cards only in demo mode; live mode shows the
        // header only and «عرض الكل» opens the real list.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(
            title: 'الإشعارات',
            action: 'عرض الكل',
            onAction: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const NotificationsScreen())),
          ),
        ),
        if (live.active)
          ValueListenableBuilder<bool?>(
            valueListenable: Push.enabled,
            builder: (_, v, __) => v == false
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text('الإشعارات مش مفعّلة على الجهاز ده (مش هتوصلك تنبيهات والتطبيق مقفول).',
                        key: const Key('push_off'), style: t(12, color: AppColors.muted)),
                  )
                : const SizedBox.shrink(),
          ),
        const SizedBox(height: 12),
        // كروت الإشعارات الديمو للوضع الديمو بس — الزائر ميشوفش إشعارات وهمية.
        if (!live.browsing) ...[
        ...notifications.map((n) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              child: AppCard(
                onTap: () {
                  if (live.active) {
                    showAppSnack(context, 'تتبع طلباتك المباشرة من صفحة السلة',
                        icon: Icons.local_shipping_outlined);
                    return;
                  }
                  if (n.$1 == 'دليفري في الطريق') {
                    Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const MyDeliveryOrdersPage()));
                  }
                },
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: (n.$5).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(n.$4, color: n.$5, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                  child: Text(n.$1, style: titleSm)),
                              Text(n.$3, style: caption),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(n.$2, style: t(12, color: AppColors.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )),
        ], // end demo notifications
        const SizedBox(height: 20),
        // لوحاتك — في الوضع المتصل تظهر اللوحة فقط لو الحساب مؤهل لها فعلًا
        // (مندوب / صيدلية معتمدة / مالك محل معتمد)، زي النسخة الحقيقية:
        // عميل عادي مش بيشوف أي لوحة ولا ملاحظات تجريبية.
        // لوحاتك للحساب المؤهل بس — الزائر ميشوفش أي لوحة (قرار المالك 8 ديسمبر).
        if (live.active &&
            (live.canCourier || live.canPharmacy || live.canShop)) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('لوحاتك', style: titleMd),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  if (live.canCourier) ...[
                    _setting(
                      Icons.delivery_dining_outlined,
                      'لوحة الدليفري',
                      'حالة المندوب والطلبات المتاحة والمحفظة',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const CourierDashboardScreen()),
                      ),
                    ),
                  ],
                  if (live.canPharmacy) ...[
                    _divider(),
                    _setting(
                      Icons.local_pharmacy_outlined,
                      'لوحة الصيدلية',
                      'المخزون والاستفسارات والروشتات والتوصيلات',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const PharmacyDashboardScreen()),
                      ),
                    ),
                  ],
                  if (live.canShop) ...[
                    _divider(),
                    _setting(
                      Icons.storefront_outlined,
                      'لوحة المحل',
                      'فتح وقفل المحل والمنيو والطلبات',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const ShopDashboardScreen()),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        // Settings
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('الإعدادات', style: titleMd),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                // a7 — region row, first in Settings: current region +
                // «تغيير» opens the region screen in changeMode.
                ListenableBuilder(
                  listenable: live,
                  builder: (_, __) => _setting(
                    Icons.location_on_outlined,
                    'منطقتك',
                    live.regionDisplay,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RegionScreen(
                          changeMode: true,
                          onSaved: () => Navigator.of(context).maybePop(),
                          onUnauthorized: () {
                            Navigator.of(context).maybePop();
                            live.signOut();
                            widget.onLogout();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                // Join requests (courier / pharmacy / shop) — live flow
                // mirroring the main app's حسابي applications. In demo
                // mode the page itself explains that a real login is
                // required.
                _divider(),
                _setting(
                  Icons.badge_outlined,
                  'طلبات الانضمام',
                  'اشتغل مندوب أو سجّل صيدليتك أو محلك',
                  onTap: () {
                    // فعل تنفيذي: الزائر بياخد رسالة الدخول الزرقاء.
                    if (!requireLogin(context, action: tr('طلبات الانضمام'))) return;
                    Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const JoinApplicationsPage()),
                    );
                  },
                ),
                // asm1 — الدايرة: visible only while the circle flag is
                // on (live.communityEnabled, the single swap point).
                // Opens the circle home (demo data, badged تجريبي).
                if (live.communityEnabled) ...[
                  _divider(),
                  _setting(
                    Icons.groups_outlined,
                    'الدايرة',
                    'جيران منطقتك — طلبات وأخبار المنطقة',
                    onTap: () {
                      // الدايرة عضوية بأكواد دعوة: مش للزائر.
                      if (!requireLogin(context, action: tr('الدايرة'))) return;
                      Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const CircleHomePage()),
                      );
                    },
                  ),
                ],
                _divider(),
                // a15 — محادثاتي: in-app chat with sellers. Outside the
                // role gate so customers see it too. The badge is the
                // total unread count; it clears when threads are read.
                ListenableBuilder(
                  listenable: chatStore,
                  builder: (_, __) {
                    final unread = chatStore.totalUnread;
                    return _setting(
                      Icons.chat_outlined,
                      'محادثاتي',
                      'رسايلك مع البائعين',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (unread > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.orange,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text('$unread',
                                  style: t(11,
                                      weight: FontWeight.w800,
                                      color: Colors.white)),
                            ),
                          if (unread > 0) const SizedBox(width: 6),
                          ForwardChevron(outlined: true,
                              color: AppColors.muted),
                        ],
                      ),
                      onTap: () {
                        // المحادثات حساب حقيقي: الزائر بياخد رسالة الدخول.
                        if (!requireLogin(context, action: tr('محادثاتي'))) return;
                        Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (ctx) => const ChatListScreen()),
                        );
                      },
                    );
                  },
                ),
                _divider(),
                _setting(Icons.payments_outlined, 'طرق الدفع', 'كاش عند الاستلام'),
                _divider(),
                // اللغة: نفس الصف في مكانه، بيفتح اختيار عربي/English، والقيمة
                // الحالية بتظهر على يمينه. التغيير بيطبق فورًا على التطبيق كله
                // (اتجاه + نصوص) وبيتحفظ في AppSettings.
                AnimatedBuilder(
                  animation: AppSettings.instance,
                  builder: (ctx, __) {
                    AppLangScope.of(ctx);
                    return _setting(
                    Icons.language_outlined,
                    'اللغة',
                    AppSettings.instance.isArabic ? 'العربية' : 'English',
                    onTap: _pickLanguage,
                  );
                  },
                ),
                _divider(),
                // الوضع الليلي: نفس السويتش في مكانه، مربوط بـAppSettings
                // (كان مربوط بحقل محلي ميت مش بيأثر على التطبيق).
                AnimatedBuilder(
                  animation: AppSettings.instance,
                  builder: (_, __) => _setting(
                    Icons.dark_mode_outlined,
                    'الوضع الليلي',
                    '',
                    trailing: Switch(
                      key: const Key('settings_dark'),
                      value: AppSettings.instance.dark,
                      activeThumbColor: AppColors.orange,
                      onChanged: (v) => AppSettings.instance.setDark(v),
                    ),
                  ),
                ),
                _divider(),
                // «عن التطبيق»: الصفحة الكاملة (الوصف + الدعم + الروابط
                // القانونية + رقم الإصدار الحقيقي). العنوان الفرعي المختصر
                // بدل الرقم الثابت القديم؛ الرقم الحقيقي في الصفحة نفسها.
                _setting(
                  Icons.info_outlined,
                  'عن التطبيق',
                  'معلومات التطبيق والتواصل معنا',
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const AboutPage())),
                ),
                _divider(),
                // تقرير مشكلة: آخر الأخطاء اللي اتسجلت على الجهاز.
                _setting(
                  Icons.bug_report_outlined,
                  'تقرير مشكلة',
                  'الأخطاء اللي حصلت على الجهاز',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const CrashReportScreen())),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // WhatsApp support
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => showAppSnack(context, 'جاري فتح واتساب مع الدعم...',
                  icon: Icons.chat_outlined),
              icon: const Icon(Icons.chat_outlined, size: 20),
              label: Text('تواصل مع الدعم عبر واتساب',
                  style:
                      t(15, weight: FontWeight.w800, color: Colors.white)),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.green,
                foregroundColor: AppColors.card,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
        if (live.active) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(child: TonalButton(label: 'تغيير كلمة السر', icon: Icons.lock_outline, onTap: () => _passwordDialog(context))),
              const SizedBox(width: 8),
              Expanded(child: TonalButton(label: 'حذف الحساب', icon: Icons.delete_outline, onTap: () => _deleteDialog(context))),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        // الزائر مفيش جلسة يخرج منها: بدل «تسجيل الخروج» بيشوف زرار الدخول.
        if (!live.active)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('profile_guest_login_btn'),
                onPressed: () => openLoginScreen(context: context),
                icon: const Icon(Icons.login_outlined, size: 20),
                label: Text(tr('تسجيل الدخول / إنشاء حساب'),
                    style:
                        t(15, weight: FontWeight.w800, color: Colors.white)),
                style: FilledButton.styleFrom(
                  backgroundColor: kLoginBlue,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: 52,
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  if (live.active) await live.signOut();
                  widget.onLogout();
                },
                icon: const Icon(Icons.logout_outlined, size: 20),
                label: Text('تسجيل الخروج',
                    style:
                        t(15, weight: FontWeight.w800, color: AppColors.red)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.red),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ),
        const SizedBox(height: 110),
      ],
    );
  }

  Widget _stat(String value, String label) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.card.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(value,
                style: t(18, weight: FontWeight.w900, color: Colors.white)),
            Text(label,
                style: t(12, weight: FontWeight.w600, color: Colors.white70)),
          ],
        ),
      ),
    );
  }

  Widget _setting(IconData icon, String title, String sub,
      {Widget? trailing, VoidCallback? onTap}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap ?? () => showAppSnack(context, title, icon: icon),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: AppColors.orange, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: bodyBold),
                    if (sub.isNotEmpty) Text(sub, style: caption),
                  ],
                ),
              ),
              trailing ??
                  ForwardChevron(outlined: true,
                      color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider() => Divider(height: 1, indent: 48, color: AppColors.line);
}



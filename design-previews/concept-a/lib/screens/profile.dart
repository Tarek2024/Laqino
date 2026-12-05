import '../ui.dart';
import '../i18n.dart';
import 'my_delivery_orders.dart';
import 'my_listings_live.dart';
import 'favorites.dart';
import '../data.dart';
import 'package:laqino_api/laqino_api.dart' as api;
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
  Future<void> _passwordDialog(BuildContext context) async {
    final o = TextEditingController(), n = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('تغيير كلمة السر'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: Key('old_pw'), controller: o, obscureText: true, decoration: InputDecoration(labelText: tr('الحالية'))),
          TextField(key: Key('new_pw'), controller: n, obscureText: true, decoration: InputDecoration(labelText: tr('الجديدة (8 أحرف على الأقل)'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('تغيير')),
        ],
      ),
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
      builder: (c) => AlertDialog(
        title: Text('حذف الحساب نهائيًا؟'),
        content: TextField(key: Key('del_pw'), controller: p, obscureText: true, decoration: InputDecoration(labelText: tr('اكتب كلمة السر للتأكيد'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('احذف')),
        ],
      ),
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

  bool _darkMode = false;

  static const _roleLabels = {
    'customer': 'عميل',
    'courier': 'مندوب',
    'owner': 'صاحب محل',
    'provider': 'صيدلية',
    'admin': 'إدارة',
    'staff': 'إدارة',
  };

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
                    child: Center(
                        child: Text(
                            live.active && (live.userName ?? '').isNotEmpty
                                ? live.userName!.characters.first
                                : 'م',
                            style: t(30,
                                weight: FontWeight.w900, color: Colors.white))),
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
                                      : 'محمد أحمد',
                                  overflow: TextOverflow.ellipsis,
                                  style: t(20,
                                      weight: FontWeight.w800,
                                      color: Colors.white)),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.verified_outlined,
                                size: 18, color: AppColors.green),
                          ],
                        ),
                        Text(
                            live.active
                                ? '${live.userPhone ?? ''} • ${tr(_roleLabels[live.userRole] ?? 'مستخدم')}'
                                : '01012345678 • ${tr('عميل موثّق')}',
                            style: t(12,
                                weight: FontWeight.w600,
                                color: Colors.white70)),
                      ],
                    ),
                  ),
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
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  _stat(live.active ? '${live.orderCount ?? 0}' : '24', 'طلب'),
                ],
              ),
            ],
          ),
        ),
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
                Icon(Icons.chevron_left, color: AppColors.muted),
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
                Icon(Icons.chevron_left, color: AppColors.muted),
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
                Icon(Icons.chevron_left, color: AppColors.muted),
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
        // اللغة والمظهر: التغيير فوري وبيتحفظ، والتطبيق كله بيعيد بناء نفسه
        // (اتجاه + لغة + ألوان) من AppSettings.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: const _LangThemeCard(),
        ),
        const SizedBox(height: 16),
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
        if (!live.active) ...[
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
        if (!live.active ||
            live.canCourier ||
            live.canPharmacy ||
            live.canShop) ...[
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
                  if (!live.active || live.canCourier) ...[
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
                  if (!live.active || live.canPharmacy) ...[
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
                  if (!live.active || live.canShop) ...[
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
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => const JoinApplicationsPage()),
                  ),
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
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const CircleHomePage()),
                    ),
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
                          Icon(Icons.chevron_right_outlined,
                              color: AppColors.muted),
                        ],
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const ChatListScreen()),
                      ),
                    );
                  },
                ),
                _divider(),
                _setting(Icons.payments_outlined, 'طرق الدفع', 'كاش عند الاستلام'),
                _divider(),
                _setting(Icons.language_outlined, 'اللغة', 'العربية'),
                _divider(),
                _setting(Icons.dark_mode_outlined, 'الوضع الليلي', '',
                    trailing: Switch(
                      value: _darkMode,
                      activeThumbColor: AppColors.orange,
                      onChanged: (v) => setState(() => _darkMode = v),
                    )),
                _divider(),
                _setting(Icons.info_outlined, 'عن التطبيق', 'لاقينو • الإصدار 1.0.0'),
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
                  Icon(Icons.chevron_right_outlined,
                      color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider() => Divider(height: 1, indent: 48, color: AppColors.line);
}


/// كارت «اللغة والمظهر»: عربي/إنجليزي + فاتح/غامق، والتغيير بيطبق على طول.
class _LangThemeCard extends StatelessWidget {
  const _LangThemeCard();

  @override
  Widget build(BuildContext context) {
    final st = AppSettings.instance;
    return AnimatedBuilder(
      animation: st,
      builder: (context, _) => AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('اللغة والمظهر'), style: titleSm),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _seg(
                    key: const Key('settings_lang_ar'),
                    label: 'العربية',
                    active: st.isArabic,
                    onTap: () => st.setLang(AppLang.ar),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _seg(
                    key: const Key('settings_lang_en'),
                    label: 'English',
                    active: !st.isArabic,
                    onTap: () => st.setLang(AppLang.en),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(st.dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                    size: 20, color: AppColors.orange),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(tr(st.dark ? 'الوضع الغامق' : 'الوضع الفاتح'),
                      style: t(13, weight: FontWeight.w700)),
                ),
                Switch(
                  key: const Key('settings_dark'),
                  value: st.dark,
                  activeThumbColor: AppColors.orange,
                  onChanged: (v) => st.setDark(v),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _seg(
      {required Key key,
      required String label,
      required bool active,
      required VoidCallback onTap}) {
    return Material(
      color: active ? AppColors.orange : AppColors.bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Center(
            child: Text(label,
                style: t(13,
                    weight: FontWeight.w800,
                    color: active ? Colors.white : AppColors.ink)),
          ),
        ),
      ),
    );
  }
}

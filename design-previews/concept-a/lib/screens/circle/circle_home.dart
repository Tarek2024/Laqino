import '../../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../../live.dart';
import '../../page.dart';
import 'circle_live.dart';
import '../../theme.dart';
import 'invite.dart';
import 'my_requests.dart';
import 'new_request.dart';
import 'notif_prefs.dart';
import 'penalties.dart';
import 'request_detail.dart';
import 'trust_points.dart';
import 'verification.dart';

/// Circle a9 — circle home (demo only, not wired in yet).
/// Demo data inline; no API calls. Trust points live in the header.

class _DemoRequest {
  final String title;
  final String neighbour;
  final String category;
  final int price;
  final String time;
  final String status;
  final int? id;
  const _DemoRequest({
    this.id,
    required this.title,
    required this.neighbour,
    required this.category,
    required this.price,
    required this.time,
    required this.status,
  });
}

const _demoRequests = [
  _DemoRequest(
    title: 'محتاج شنيور ليوم واحد',
    neighbour: 'جدع 215',
    category: 'أدوات',
    price: 20,
    time: 'من ساعة',
    status: 'جديد',
  ),
  _DemoRequest(
    title: 'عايز حد يجيب لي دوا من الصيدلية',
    neighbour: 'جدعة 482',
    category: 'مشوار',
    price: 15,
    time: 'من ساعتين',
    status: 'جاري',
  ),
  _DemoRequest(
    title: 'كرسي خشب عايز تصليح',
    neighbour: 'ابن بلد 107',
    category: 'تصليح',
    price: 50,
    time: 'من 3 ساعات',
    status: 'جديد',
  ),
  _DemoRequest(
    title: 'عايز كيلو طماطم وبصل من السوق',
    neighbour: 'جدعة 350',
    category: 'تسوق',
    price: 30,
    time: 'من 5 ساعات',
    status: 'تم',
  ),
];

class _DemoNews {
  final String title;
  final String text;
  final String time;
  const _DemoNews(
      {required this.title, required this.text, required this.time});
}

const _demoNews = [
  _DemoNews(
    title: 'تطعيمات مجانية في الوحدة الصحية',
    text:
        'الوحدة الصحية بتعمل تطعيمات مجانية للأطفال يوم الخميس من 9 ص لـ 1 م.',
    time: 'من ساعة',
  ),
  _DemoNews(
    title: 'قطع مياه متوقع بكرة',
    text: 'هيتقطع المياه بكرة من 10 ص لـ 2 م بسبب صيانة في الشبكة.',
    time: 'من 3 ساعات',
  ),
  _DemoNews(
    title: 'سوق الجمعة هيتنقل',
    text:
        'سوق الجمعة هيتنقل للساحة اللي جنب المسجد ابتداءً من الأسبوع الجاي.',
    time: 'من 6 ساعات',
  ),
];

class CircleHomePage extends StatefulWidget {
  const CircleHomePage({super.key});

  @override
  State<CircleHomePage> createState() => _CircleHomePageState();
}

class _CircleHomePageState extends State<CircleHomePage> {
  int _tab = 0; // 0 = requests, 1 = news
  bool _loading = false;
  bool _needJoin = false;
  String? _error;
  Map? _me;
  List<_DemoRequest> _live = [];
  /// اسم المنطقة من /community/areas (بيرجّع collecting/active بس)،
  /// والحالة نفسها جاية جوه /community/me (area_status).
  Map<int, String> _areaNames = {};

  // صفحات طلبات الجيران: السيرفر بيعمل paging بـlimit + before_id بس
  // (community.py)، فبنطلب الأقدم من آخر id وصلنا — مفيش باراميتر page.
  static const int _pageSize = 20;
  int? _before;
  bool _hasMore = true;
  bool _moreBusy = false;

  @override
  void initState() {
    super.initState();
    if (live.active) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _needJoin = false;
    });
    try {
      _me = await live.client.circleMe();
      try {
        final areas = await live.client.circleAreas();
        _areaNames = {
          for (final a in areas.whereType<Map>())
            if (a['id'] != null) (a['id'] as num).toInt(): '${a['name'] ?? ''}'
        };
      } catch (_) {
        // أسماء المناطق مش أساسية للشاشة؛ الحالة جاية من /community/me.
      }
      final items = await live.client.circleRequests(limit: _pageSize);
      final rows = items.whereType<Map>().toList();
      _before = rows.isEmpty ? null : (rows.last['id'] as int?);
      // السيرفر بيرجّع صفحة أقصر من limit لما بيفلتر بعد الـLIMIT (مخفي/
      // محذوف)، فصفحة قصيرة مش دليل إن مفيش أقدم. الدليل الوحيد إن الصفحة
      // تيجي فاضية.
      _hasMore = rows.isNotEmpty;
      _live = _rowsToRequests(rows);
    } catch (e) {
      if (e is api.ApiError && e.status == 403 && _me == null) {
        _needJoin = true;
      } else {
        _error = circleErr(e);
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  /// الصفحة اللي بعدها: قبلها آخر id عندنا (before_id)، مش رقم صفحة.
  Future<void> _more() async {
    if (!live.active || _moreBusy || !_hasMore || _loading) return;
    final before = _before;
    if (before == null) return;
    setState(() => _moreBusy = true);
    try {
      final items = await live.client.circleRequests(limit: _pageSize, beforeId: before);
      final rows = items.whereType<Map>().toList();
      if (mounted) {
        setState(() {
          _live = [..._live, ..._rowsToRequests(rows)];
          _before = rows.isEmpty ? _before : (rows.last['id'] as int? ?? _before);
          _hasMore = rows.isNotEmpty;
        });
      }
    } catch (_) {
      // فشل الصفحة التانية ما يضيّعش اللي عندنا؛ التمرير بيعيد المحاولة.
    }
    if (mounted) setState(() => _moreBusy = false);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n.metrics.pixels >= n.metrics.maxScrollExtent - 240) _more();
    return false;
  }

  List<_DemoRequest> _rowsToRequests(List<Map> rows) => [
        for (final r in rows)
          _DemoRequest(
            id: r['id'] as int?,
            title: '${r['title'] ?? ''}',
            neighbour: '${r['nickname'] ?? ''}',
            category: '${r['category'] ?? ''}',
            price: (num.tryParse('${r['budget'] ?? 0}') ?? 0).toInt(),
            time: circleAgo(r['created_at']),
            status: circleStatusAr('${r['status']}'),
          )
      ];

  /// حالة منطقة العضو: collecting بتقفل زرار القبول (زي community.js:260).
  String get _areaStatus => '${_me?['area_status'] ?? ''}';
  bool get _areaCollecting => live.active && _areaStatus == 'collecting';
  String get _areaName {
    final id = (_me?['area_id'] as num?)?.toInt();
    final n = id == null ? null : _areaNames[id];
    return (n == null || n.isEmpty) ? 'منطقتك' : n;
  }

  String get _areaStatusAr => switch (_areaStatus) {
        'collecting' => 'بتتجمع — القبول مقفول لحد ما تفتح',
        'active' => 'مفتوحة',
        'frozen' => 'متوقفة مؤقتًا',
        'locked' => 'مقفولة',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(
            title: 'الدايرة',
            subtitle: live.active
                ? '$_areaName${_areaStatusAr.isEmpty ? '' : ' — $_areaStatusAr'}'
                : 'مركز الرياض — كفر الشيخ',
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StatPill(
                    icon: Icons.shield_outlined,
                    value: live.active ? '${_me?['trust'] ?? 0}' : '120',
                    color: AppColors.green),
                const SizedBox(width: 8),
              ],
            ),
          ),
          if (live.active && _loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (live.active && _needJoin) Padding(padding: const EdgeInsets.all(16), child: CircleJoinForm(onJoined: _load)),
          if (live.active && _error != null) Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text(_error!, style: t(13, color: AppColors.muted)), const SizedBox(height: 8), TonalButton(label: 'جرّب تاني', onTap: _load)])),
          if (!live.active || (_me != null && !_loading))
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppCard(
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_outlined,
                          color: AppColors.green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(live.active ? trArgs('مستواك: {0} — {1} نقطة ثقة', [_me?['title'] ?? '', _me?['trust'] ?? 0]) : 'مستواك: جدع — 120 نقطة ثقة',
                                style: titleSm),
                            const SizedBox(height: 2),
                            Text(
                                'النقاط بتزيد لما تساعد جيرانك وتكمل طلباتك.',
                                style: t(12, color: AppColors.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (live.active && _areaStatusAr.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  AppCard(
                    key: const Key('circle_area_status'),
                    child: Row(children: [
                      Icon(
                          _areaCollecting
                              ? Icons.hourglass_top_outlined
                              : Icons.place_outlined,
                          color: _areaCollecting
                              ? AppColors.orange
                              : AppColors.green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(trArgs('المنطقة: {0}', [_areaName]),
                                  style: titleSm),
                              const SizedBox(height: 2),
                              Text(_areaStatusAr,
                                  style: t(12, color: AppColors.muted)),
                            ]),
                      ),
                    ]),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: TonalButton(
                    label: 'كود دعوة',
                    icon: Icons.group_add_outlined,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const CircleInvitePage()),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'أقسام الدايرة'),
                const SizedBox(height: 12),
                _circleRow(
                  Icons.assignment_outlined,
                  'طلباتي',
                  'الطلبات اللي انت صاحبها وحالتها',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const MyCircleRequestsPage())),
                ),
                const SizedBox(height: 10),
                _circleRow(
                  Icons.notifications_active_outlined,
                  'إعدادات الإشعارات',
                  'اختار اللي يوصلك منه إشعار',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const CircleNotifPrefsScreen())),
                ),
                const SizedBox(height: 10),
                _circleRow(
                  Icons.gavel_outlined,
                  'الجزاءات',
                  'عقوباتك وحقك في الاعتراض',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const PenaltiesScreen())),
                ),
                const SizedBox(height: 10),
                _circleRow(
                  Icons.emoji_events_outlined,
                  'نقاط الثقة',
                  'رصيدك وسجل النقاط',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const TrustPointsScreen())),
                ),
                const SizedBox(height: 10),
                _circleRow(
                  Icons.verified_user_outlined,
                  'التوثيق',
                  'أكّد إنك جار حقيقي في منطقتك',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const VerificationScreen())),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                        child: _tabButton(
                            0, 'طلبات الجيران', Icons.handshake_outlined)),
                    // تاب الأخبار مالوش مصدر لايف: في الوضع المتصل مايظهرش
                    // وهو فاضي (نسخة الديمو بس هي اللي بتعرضه).
                    if (!live.active) ...[
                      const SizedBox(width: 8),
                      Expanded(
                          child: _tabButton(
                              1, 'أخبار المنطقة', Icons.newspaper_outlined)),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                if (_tab == 0) ...[
                  OrangeButton(
                    label: 'طلب جديد',
                    icon: Icons.add_outlined,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const NewCircleRequestPage()),
                      );
                      if (live.active) _load();
                    },
                  ),
                  const SizedBox(height: 16),
                  const SectionHeader(title: 'طلبات الجيران'),
                  const SizedBox(height: 12),
                  if (live.active && _live.isEmpty)
                    Text('مفيش طلبات دلوقتي', style: t(13, color: AppColors.muted)),
                  for (final r in (live.active ? _live : _demoRequests)) ...[
                    _requestCard(r),
                    const SizedBox(height: 10),
                  ],
                  if (live.active && _live.isNotEmpty) ...[
                    if (_moreBusy)
                      const Padding(
                          padding: EdgeInsets.all(8),
                          child: Center(child: CircularProgressIndicator())),
                    if (!_hasMore)
                      Text('مفيش طلبات أقدم',
                          style: t(12, color: AppColors.muted)),
                  ],
                ] else ...[
                  const SectionHeader(title: 'أخبار المنطقة'),
                  const SizedBox(height: 12),
                  if (live.active)
                    Text('مفيش أخبار للمنطقة دلوقتي', style: t(13, color: AppColors.muted)),
                  for (final n in (live.active ? const <_DemoNews>[] : _demoNews)) ...[
                    _newsCard(n),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _tabButton(int index, String label, IconData icon) {
    final selected = _tab == index;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _tab = index),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: selected ? AppColors.orange : AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? AppColors.orange : AppColors.line),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 18,
                  color: selected ? Colors.white : AppColors.muted),
              const SizedBox(width: 6),
              Text(label,
                  style: t(13,
                      weight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.ink)),
            ],
          ),
        ),
      ),
    );
  }

  // asm2 — entry row to one of the a10 circle screens.
  Widget _circleRow(
      IconData icon, String title, String subtitle, VoidCallback onTap) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          IconTile(
            icon: icon,
            from: AppColors.navy2,
            to: AppColors.navy,
            size: 48,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: titleSm),
                const SizedBox(height: 2),
                Text(subtitle, style: t(12, color: AppColors.muted)),
              ],
            ),
          ),
          ForwardChevron(color: AppColors.muted),
        ],
      ),
    );
  }

  Widget _requestCard(_DemoRequest r) {
    // Demo note: every card opens the same demo detail screen (the
    // detail page shows the first demo request's data).
    return AppCard(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => CircleRequestDetailPage(requestId: r.id)));
        if (live.active) _load();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.title, style: titleSm)),
              _statusChip(r.status),
            ],
          ),
          const SizedBox(height: 6),
          Text('${r.neighbour} • ${tr(r.category)} • ${tr(r.time)}',
              style: t(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          priceText(r.price),
        ],
      ),
    );
  }

  Widget _newsCard(_DemoNews n) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(n.title, style: titleSm),
          const SizedBox(height: 4),
          Text(n.text, style: t(13, color: AppColors.muted)),
          const SizedBox(height: 6),
          Text(n.time, style: caption),
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    final color = status == 'جديد'
        ? AppColors.orange
        : status == 'جاري'
            ? const Color(0xFFB45309)
            : AppColors.green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(status,
          style: t(11, weight: FontWeight.w800, color: color)),
    );
  }
}

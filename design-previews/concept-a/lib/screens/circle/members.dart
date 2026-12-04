import '../../ui.dart';
import 'package:flutter/services.dart';
import '../../live.dart';
import '../../theme.dart';
import 'circle_live.dart';

/// شاشة الأعضاء والدعوات — دائرة الجيران (تجريبي).
/// قائمة أعضاء الدائرة، عدد الدعوات المتاحة، وزر "ادعُ جار" مع كود الدعوة.
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  bool _codeShown = false;
  String? _liveCode;
  int _invitesLeft = 3;
  List<Map> _invites = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (live.active) _load();
  }

  List<Map> _members2 = [];

  Future<void> _load() async {
    try {
      final me = await live.client.circleMe();
      final inv = await live.client.circleInvites();
      List mem = const [];
      try { mem = await live.client.circleMembers(); } catch (_) {}
      if (mounted) setState(() { _members2 = mem.cast<Map>(); _invitesLeft = ((me['invites_left'] ?? 0) as num).toInt(); _invites = inv.cast<Map>(); _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = circleErr(e));
    }
  }

  Future<void> _createInvite() async {
    final r = await circleRun(context, () => live.client.circleCreateInvite());
    if (r != null && mounted) {
      setState(() { _liveCode = '${r['code']}'; _codeShown = true; });
      _load();
    }
  }

  static const _members = [
    ('أحمد محمد', 'مدينة نصر', 120),
    ('سارة علي', 'المعادي', 95),
    ('محمود حسن', 'الدقي', 80),
    ('منى إبراهيم', 'مصر الجديدة', 64),
    ('كريم سامي', 'فيصل، الجيزة', 52),
    ('هدى عبد الله', 'الزمالك', 40),
  ];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.navy,
          foregroundColor: AppColors.card,
          title: Text(
            'الأعضاء والدعوات',
            style: t(18, weight: FontWeight.w800, color: Colors.white),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Row(
              children: [
                const IconTile(
                  icon: Icons.group_outlined,
                  from: AppColors.navy2,
                  to: AppColors.navy,
                  size: 56,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('الأعضاء والدعوات', style: titleSm),
                      const SizedBox(height: 2),
                      Text(live.active ? 'دعواتك' : 'دائرة مدينة نصر — 6 أعضاء', style: caption),
                    ],
                  ),
                ),
                if (!live.active) const DemoBadge(),
              ],
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('الدعوات المتاحة', style: titleSm),
                        const SizedBox(height: 4),
                        Text(
                          'كل دعوة بتدخل جار جديد الدائرة، وبتزود نقاط ثقتك لما ينضم.',
                          style: caption,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    children: [
                      Text(
                        live.active ? '$_invitesLeft' : '3',
                        style: t(
                          28,
                          weight: FontWeight.w900,
                          color: AppColors.orange,
                        ),
                      ),
                      Text('دعوات', style: caption),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // a11: حدود الدعوات حسب اللقب: جار 2 / جدع 5 / ابن بلد 10 / سَنَد 10.
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('حدود الدعوات حسب اللقب', style: titleSm),
                  const SizedBox(height: 8),
                  _inviteLimitRow('جار', 'دعوتان'),
                  _inviteLimitRow('جدع', '5 دعوات'),
                  _inviteLimitRow('ابن بلد', '10 دعوات'),
                  _inviteLimitRow('سَنَد', '10 دعوات'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => live.active ? _createInvite() : setState(() => _codeShown = true),
                icon: const Icon(Icons.person_add_alt_outlined, size: 20),
                label: Text(
                  'ادعُ جار',
                  style: t(15, weight: FontWeight.w800, color: Colors.white),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.orange,
                  foregroundColor: AppColors.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            if (_codeShown) ...[
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('كود الدعوة', style: titleSm),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            live.active ? (_liveCode ?? '') : '4F2A9C71',
                            key: const Key('circle_invite_code'),
                            style: t(
                              18,
                              weight: FontWeight.w900,
                              color: AppColors.heading,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 38,
                          child: FilledButton(
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(
                                  text: live.active ? (_liveCode ?? '') : '4F2A9C71'));
                              if (context.mounted) {
                                showAppSnack(context, 'الكود اتنسخ');
                              }
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.navy,
                              foregroundColor: AppColors.card,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: Text(
                              'مشاركة',
                              style: t(
                                12,
                                weight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'شارك الكود مع جارك — الدعوة تجريبية، ومفيش إرسال فعلي.',
                      style: caption,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            SectionHeader(title: live.active ? 'دعواتك اللي عملتها' : 'أعضاء الدائرة'),
            const SizedBox(height: 12),
            if (live.active && _error != null) Text(_error!, style: t(13, color: AppColors.muted)),
            if (live.active && _invites.isEmpty && _error == null) Text('لسه ما عملتش دعوات', style: t(13, color: AppColors.muted)),
            if (live.active)
              for (final i in _invites)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(child: Row(children: [
                    Expanded(child: Text('${i['code']}', style: titleSm)),
                    Text(i['status'] == 'used' ? trArgs('اتستخدمت{0}', [i['used_by_nickname'] != null ? ' (${i['used_by_nickname']})' : '']) : 'متاحة', style: caption),
                  ])),
                ),
            if (live.active)
              for (final m in _members2)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(child: Row(children: [
                    const Icon(Icons.person_outlined, color: AppColors.orange),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${m['nickname']}', style: titleSm)),
                    Text('${m['title'] ?? ''}', style: caption),
                  ])),
                ),
            ...(live.active ? const <(String, String, int)>[] : _members).map(
              (m) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  child: Row(
                    children: [
                      const IconTile(
                        icon: Icons.person_outlined,
                        from: AppColors.orange,
                        to: AppColors.orangeDark,
                        size: 52,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.$1, style: titleSm),
                            const SizedBox(height: 2),
                            Text(m.$2, style: caption),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${m.$3}',
                            style: t(
                              16,
                              weight: FontWeight.w900,
                              color: AppColors.orange,
                            ),
                          ),
                          Text('نقطة ثقة', style: caption),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inviteLimitRow(String title, String limit) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(child: Text(title, style: t(14))),
          Text(limit,
              style: t(13,
                  weight: FontWeight.w800, color: AppColors.orange)),
        ],
      ),
    );
  }
}

/// شارة "تجريبي" — نفس نمط شارة الديمو المستخدمة في باقي الشاشات.

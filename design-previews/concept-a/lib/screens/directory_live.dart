import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:url_launcher/url_launcher.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// دليل الدكاترة / المعامل / الخدمات (وضع متصل): قوائم عامة من السيرفر،
/// ورقم التواصل بعد تسجيل الدخول فقط (السيرفر بيحدّ عدد الطلبات).
enum DirectoryKind { doctors, labs, services }

class DirectoryLivePage extends StatefulWidget {
  final DirectoryKind kind;
  const DirectoryLivePage({super.key, required this.kind});
  @override
  State<DirectoryLivePage> createState() => _DirectoryLivePageState();
}

class _DirectoryLivePageState extends State<DirectoryLivePage> {
  final _q = TextEditingController();
  List _items = [];
  bool _loading = true;
  String? _error;

  String get _path => const {
        DirectoryKind.doctors: 'doctors',
        DirectoryKind.labs: 'labs',
        DirectoryKind.services: 'services',
      }[widget.kind]!;
  String get _title => const {
        DirectoryKind.doctors: 'الدكاترة',
        DirectoryKind.labs: 'المعامل',
        DirectoryKind.services: 'الخدمات',
      }[widget.kind]!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = _q.text.trim();
      final r = switch (widget.kind) {
        DirectoryKind.doctors => await live.client.doctors(q: q),
        DirectoryKind.labs => await live.client.labs(q: q),
        DirectoryKind.services => await live.client.services(q: q),
      };
      if (!mounted) return;
      setState(() {
        _items = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';
      });
    }
  }

  String _sub(Map m) {
    final parts = <String>[
      if (m['specialty'] != null) '${m['specialty']}',
      if (m['type'] != null) '${m['type']}',
      if (m['clinic_name'] != null && '${m['clinic_name']}'.isNotEmpty) '${m['clinic_name']}',
      if (m['region_name'] != null) '${m['region_name']}',
    ];
    return parts.join(' • ');
  }

  Future<void> _contact(Map m) async {
    try {
      final c = await live.client.directoryContact(_path, m['id'] as int);
      final phone = '${c['phone'] ?? ''}';
      if (!mounted) return;
      if (phone.isEmpty) {
        showAppSnack(context, 'مفيش رقم متاح', icon: Icons.phone_disabled_outlined);
        return;
      }
      await launchUrl(Uri.parse('tel:$phone'));
    } catch (e) {
      if (mounted) {
        showAppSnack(context, e is api.ApiError ? e.message : 'تعذّر جلب الرقم',
            icon: Icons.error_outline);
      }
    }
  }

  String _chip = 'الكل';

  String get _subtitle => const {
        DirectoryKind.doctors: 'أطباء معتمدون في منطقتك',
        DirectoryKind.labs: 'تحاليل وزيارات منزلية في منطقتك',
        DirectoryKind.services: 'خدمات في منطقتك',
      }[widget.kind]!;

  /// Filter chips come from the server data only: doctor specialties,
  /// or (labs) the home-visit flag. Services get no chips.
  List<String> get _chips {
    if (widget.kind == DirectoryKind.doctors) {
      final s = <String>{
        for (final m in _items.whereType<Map>())
          if (m['specialty'] != null) '${m['specialty']}'
      };
      return s.length > 1 ? ['الكل', ...s] : [];
    }
    if (widget.kind == DirectoryKind.labs &&
        _items.whereType<Map>().any((m) => _home(m))) {
      return ['الكل', 'زيارة منزلية'];
    }
    return [];
  }

  bool _home(Map m) => m['home_visit'] == 1 || m['home_visit'] == true;

  List<Map> get _shown => [
        for (final m in _items.whereType<Map>())
          if (_chip == 'الكل' ||
              (_chip == 'زيارة منزلية' ? _home(m) : '${m['specialty']}' == _chip))
            m
      ];

  Widget _chipRow() {
    final cs = _chips;
    if (cs.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final c in cs)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: ChoiceChip(
                key: Key('dir_chip_$c'),
                label: Text(c,
                    style: t(13,
                        weight: FontWeight.w800,
                        color: _chip == c ? Colors.white : AppColors.navy)),
                selected: _chip == c,
                showCheckmark: false,
                selectedColor: AppColors.orange,
                backgroundColor: Colors.white,
                side: BorderSide(
                    color: _chip == c ? AppColors.orange : AppColors.line),
                shape: const StadiumBorder(),
                onSelected: (_) => setState(() => _chip = c),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(Map m) {
    final name = '${m['name_ar'] ?? ''}';
    final isLab = widget.kind == DirectoryKind.labs;
    final line1 = isLab
        ? '${m['tests'] ?? ''}'
        : [
            if (m['specialty'] != null) '${m['specialty']}',
            if ((m['clinic_name'] ?? '').toString().isNotEmpty)
              '${m['clinic_name']}',
          ].join(' — ');
    final line2 = [
      if ((m['address'] ?? '').toString().isNotEmpty) '${m['address']}',
      if (m['region_name'] != null) '${m['region_name']}',
    ].join('، ');
    final tint = isLab ? const Color(0xFFFFF1E6) : const Color(0xFFEEF2FF);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _contact(m),
          child: Ink(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
                child: Text(name.isEmpty ? '' : name.characters.first,
                    style: t(20,
                        weight: FontWeight.w800,
                        color: isLab ? AppColors.orange : AppColors.navy)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: t(15, weight: FontWeight.w800)),
                      if (line1.isNotEmpty)
                        Text(line1, style: t(12, color: AppColors.muted)),
                      if (line2.isNotEmpty)
                        Text(line2, style: t(12, color: AppColors.muted)),
                      if (isLab && _home(m))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                                color: const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(20)),
                            child: Text('زيارة منزلية',
                                style: t(11,
                                    weight: FontWeight.w800,
                                    color: AppColors.navy)),
                          ),
                        ),
                    ]),
              ),
              const Icon(Icons.chevron_left, color: AppColors.muted),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(title: _title, subtitle: _subtitle),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                      color: AppColors.navy.withValues(alpha: 0.10),
                      blurRadius: 16,
                      offset: const Offset(0, 6)),
                ],
              ),
              child: TextField(
                key: const Key('directory_search'),
                controller: _q,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                decoration: InputDecoration(
                  hintText: widget.kind == DirectoryKind.labs
                      ? 'دوّر باسم المعمل أو التحليل...'
                      : 'دوّر باسم الطبيب أو التخصص...',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  suffixIcon: IconButton(
                      icon: const Icon(Icons.search), onPressed: _load),
                ),
              ),
            ),
          ),
          _chipRow(),
          const SizedBox(height: 8),
          if (_loading)
            const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator())),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(_error!, style: t(13, color: AppColors.muted)),
                const SizedBox(height: 8),
                TonalButton(label: 'جرّب تاني', onTap: _load),
              ]),
            ),
          if (!_loading && _error == null && _shown.isEmpty)
            Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                    child: Text('مفيش نتايج',
                        style: t(13, color: AppColors.muted)))),
          for (final m in _shown) _card(m),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

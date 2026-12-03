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

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
      children: [
        PageHeader(title: _title),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            key: const Key('directory_search'),
            controller: _q,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو التخصص',
              suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _load),
            ),
          ),
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Text(_error!, style: t(13, color: AppColors.muted)),
              const SizedBox(height: 8),
              TonalButton(label: 'جرّب تاني', onTap: _load),
            ]),
          ),
        if (!_loading && _error == null && _items.isEmpty)
          Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('مفيش نتايج', style: t(13, color: AppColors.muted)))),
        for (final m in _items.whereType<Map>())
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppCard(
              onTap: () => _contact(m),
              child: Row(children: [
                const Icon(Icons.phone_outlined, color: AppColors.orange),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${m['name_ar']}', style: t(14, weight: FontWeight.w800)),
                    if (_sub(m).isNotEmpty) Text(_sub(m), style: t(12, color: AppColors.muted)),
                    if (m['address'] != null && '${m['address']}'.isNotEmpty)
                      Text('${m['address']}', style: t(12, color: AppColors.muted)),
                  ]),
                ),
              ]),
            ),
          ),
      ],
      ),
    );
  }
}

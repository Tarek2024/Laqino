import '../../ui.dart';
import '../../live.dart';
import '../../page.dart';
import '../../theme.dart';
import 'circle_live.dart';
import 'request_detail_live.dart';

/// «طلباتي» في الدايرة — GET /community/requests?mine=1
/// (السيرفر بيفلتر على الطلبات اللي أنا صاحبها، community.py:996-1004).
class MyCircleRequestsPage extends StatefulWidget {
  const MyCircleRequestsPage({super.key});
  @override
  State<MyCircleRequestsPage> createState() => _MyCircleRequestsPageState();
}

class _MyCircleRequestsPageState extends State<MyCircleRequestsPage> {
  bool _loading = true;
  String? _error;
  List<Map> _rows = const [];
  // صفحة أقدم: السيرفر بيرجّع 30 طلب، والزر بيجيب اللي قبلهم بـbefore_id.
  bool _more = false;
  bool _loadingMore = false;
  int? _oldestId;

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
      final r = await live.client.circleRequests(mine: true, limit: 30);
      if (!mounted) return;
      final rows = r.whereType<Map>().toList();
      setState(() {
        _rows = rows;
        _oldestId = rows.isEmpty ? null : (rows.last['id'] as num?)?.toInt();
        _more = rows.length >= 30;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _loading = false;
        _error = circleErr(e);
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _oldestId == null) return;
    setState(() => _loadingMore = true);
    try {
      final r = (await live.client
              .circleRequests(mine: true, limit: 30, beforeId: _oldestId))
          .whereType<Map>()
          .toList();
      if (!mounted) return;
      setState(() {
        _rows = [..._rows, ...r];
        _oldestId = r.isEmpty ? null : (r.last['id'] as num?)?.toInt();
        _more = r.length >= 30;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(
            title: 'طلباتي',
            subtitle: 'الطلبات اللي انت صاحبها في الدايرة',
            action: IconButton(
              key: const Key('my_circle_requests_refresh'),
              onPressed: _load,
              icon: const Icon(Icons.refresh, color: AppColors.orange),
            ),
          ),
          if (_loading)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(_error!, style: t(13, color: AppColors.muted)),
                const SizedBox(height: 8),
                TonalButton(label: 'جرّب تاني', onTap: _load),
              ]),
            )
          else if (_rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                  child: Text('لسه ماعملتش طلبات في الدايرة',
                      style: t(13, color: AppColors.muted),
                      key: const Key('my_circle_requests_empty'))),
            )
          else
            for (final r in _rows)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: AppCard(
                  key: Key('my_circle_request_${r['id']}'),
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => CircleRequestLivePage(requestId: (r['id'] as num).toInt())));
                    _load();
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${r['title'] ?? ''}', style: titleSm)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.orange.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(circleStatusAr('${r['status']}'),
                            style: t(11, weight: FontWeight.w800, color: AppColors.orange)),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text(
                        [
                          if ('${r['category'] ?? ''}'.isNotEmpty) tr('${r['category']}'),
                          circleAgo(r['created_at']),
                          if ((r['budget'] ?? 0) != 0) trArgs('{0} ج', [r['budget']]),
                        ].join(' • '),
                        style: t(12, color: AppColors.muted)),
                  ]),
                ),
              ),
          if (_more)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: TonalButton(
                key: const Key('my_circle_requests_older'),
                label: 'شوف الأقدم',
                icon: Icons.expand_more,
                onTap: () {
                  if (!_loadingMore) _loadMore();
                },
              ),
            ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../api.dart';
import '../labels.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.api,
    required this.onSessionExpired,
    this.onUnreadChanged,
    this.onShowNeeds,
  });

  final AdminApi api;
  final VoidCallback onSessionExpired;
  final ValueChanged<int>? onUnreadChanged;

  /// الضغط على شارة «N محتاج تدخل» بيفتح تاب الروشتات مفلتر عليهم.
  final VoidCallback? onShowNeeds;

  @override
  NotificationsScreenState createState() => NotificationsScreenState();
}

class NotificationsScreenState extends State<NotificationsScreen> {
  Feed? _feed;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() {
      _busy = _feed == null;
      _error = null;
    });
    try {
      final feed = await widget.api.notifications(limit: 100);
      if (!mounted) return;
      setState(() {
        _feed = feed;
        _busy = false;
      });
      widget.onUnreadChanged?.call(feed.unread);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'حصل خطأ غير متوقع، حاول تاني';
      });
    }
  }

  Future<void> _markRead() async {
    try {
      await widget.api.markNotificationsRead();
      await reload();
    } catch (_) {
      // التعليم كمقروء تحسين، مش شرط لقراءة القائمة.
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    return RefreshIndicator(
      onRefresh: reload,
      child: Column(
        children: [
          if (feed != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Row(
                children: [
                  Text(
                    feed.unread > 0 ? '${feed.unread} جديد' : 'مفيش جديد',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: kNavy),
                  ),
                  if (feed.needs > 0) ...[
                    const SizedBox(width: 10),
                    Tooltip(
                      message: 'افتح الروشتات المحتاجة تدخل',
                      child: InkWell(
                        onTap: widget.onShowNeeds,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFB26A00).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${feed.needs} محتاج تدخل',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFB26A00)),
                              ),
                              const SizedBox(width: 3),
                              const Icon(Icons.chevron_left, size: 15, color: Color(0xFFB26A00)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (feed.unread > 0)
                    TextButton(onPressed: _markRead, child: const Text('تعليم كمقروء')),
                ],
              ),
            ),
          Expanded(child: _body(feed)),
        ],
      ),
    );
  }

  Widget _body(Feed? feed) {
    if (_busy && feed == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && feed == null) {
      return ErrorState(message: _error!, onRetry: reload);
    }
    final items = feed?.items ?? const <FeedItem>[];
    if (items.isEmpty) {
      return const EmptyState(text: 'مفيش إشعارات');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) => _FeedCard(item: items[i]),
    );
  }
}

class _FeedCard extends StatelessWidget {
  const _FeedCard({required this.item});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final needs = item.needs;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: needs != null ? Border.all(color: const Color(0xFFB26A00).withValues(alpha: 0.45)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                item.isRx ? Icons.medication_outlined : Icons.delivery_dining_outlined,
                size: 18,
                color: kNavy,
              ),
              const SizedBox(width: 6),
              Text(item.title.isEmpty ? '#${item.id}' : item.title,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
              const Spacer(),
              Text(timeAgo(item.at), style: const TextStyle(fontSize: 12, color: Color(0xFF7A8699))),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              if (item.customer.isNotEmpty) item.customer,
              if (item.region.isNotEmpty) item.region,
              if (item.amount != null) money(item.amount),
              statusLabel(item.status),
            ].join(' · '),
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF5B6B84)),
          ),
          if (needs != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFB26A00).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                needs,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFB26A00)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

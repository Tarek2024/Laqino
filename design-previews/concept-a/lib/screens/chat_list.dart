import '../ui.dart';
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'chat_thread.dart';

/// a15 — chat list (demo only, no network).
/// One row per conversation: seller name (or «مستخدم مجهول» for an
/// anonymous seller), listing title, last message (an image message
/// shows the word «صورة»), time, unread count, «محظور» badge when
/// blocked. Conversations with no messages never appear.
/// 3 states: loading (~900ms) / empty («مفيش محادثات لسه») / error
/// with «إعادة المحاولة» (via ?demo=error, like the dashboards).
/// Entry points: Profile «محادثاتي» + ?page=chat-list.
class ChatListScreen extends StatefulWidget {
  /// '': عادي | 'error': حالة الخطأ | 'empty': قايمة فاضية.
  final String demoState;

  /// رقم المحادثة اللي نفتحها على طول (إشعار شات).
  final int? openThreadId;
  const ChatListScreen({super.key, this.demoState = '', this.openThreadId});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  bool _loading = true;
  bool _loadError = false;
  bool _firstLoad = true;
  bool _forceEmpty = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    if (live.active) {
      _loadLive();
    } else {
      _loadDemo();
    }
  }

  /// Connected mode: the real chat list from GET /api/chats.
  Future<void> _loadLive() async {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      await chatStore.refreshList();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _firstLoad = false;
      });
      // إشعار شات: نفتح المحادثة نفسها مش القايمة بس.
      final want = widget.openThreadId;
      if (want != null) {
        final hit = chatStore.visibleThreads.where((x) => x.serverId == want);
        if (hit.isNotEmpty) {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ChatThreadScreen(thread: hit.first)));
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = true;
      });
    }
  }

  /// تحميل الديمو: تحميل قصير، ثم محتوى — أو خطأ في أول تحميل لو
  /// demoState == 'error' (زرار إعادة المحاولة بيحمل المحتوى عادي)، أو
  /// قايمة فاضية لو demoState == 'empty'.
  void _loadDemo() {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (widget.demoState == 'error' && _firstLoad) {
          _loadError = true;
        } else if (widget.demoState == 'empty' && _firstLoad) {
          _forceEmpty = true;
        } else {
          _forceEmpty = false;
        }
        _firstLoad = false;
      });
    });
  }

  Widget _unreadBadge(int n) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.orange,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text('$n',
            style: t(11, weight: FontWeight.w800, color: Colors.white)),
      );

  Widget _blockedChip() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.red.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text('محظور',
            style: t(11, weight: FontWeight.w800, color: AppColors.red)),
      );

  Widget _threadRow(ChatThread thread) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AppCard(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ChatThreadScreen(thread: thread))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Icon(
                  thread.anonymousSeller
                      ? Icons.person_off_outlined
                      : Icons.person_outlined,
                  color: AppColors.orange,
                  size: 28),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child:
                              Text(thread.sellerDisplay, style: titleSm)),
                      Text(thread.lastTime, style: caption),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(thread.titleDisplay,
                      style: t(13,
                          weight: FontWeight.w700, color: AppColors.navy2)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(thread.lastPreview,
                            style: caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                      if (thread.blocked) ...[
                        const SizedBox(width: 6),
                        _blockedChip(),
                      ],
                      if (thread.unread > 0) ...[
                        const SizedBox(width: 6),
                        _unreadBadge(thread.unread),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: Column(
        children: [
          PageHeader(
            title: 'محادثاتي',
            subtitle: 'رسايلك مع البائعين',
            action: null,
          ),
          if (_loading) ...[
            const SizedBox(height: 120),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 12),
            Center(child: Text('بيحمّل المحادثات...', style: caption)),
          ] else if (_loadError) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: AppCard(
                child: Column(
                  children: [
                    const Icon(Icons.error_outline,
                        color: AppColors.red, size: 40),
                    const SizedBox(height: 12),
                    Text('حصل خطأ في تحميل المحادثات', style: titleSm),
                    const SizedBox(height: 4),
                    Text(
                        live.active
                            ? 'اتأكد من الاتصال وحاول تاني'
                            : 'اتأكد من الاتصال وحاول تاني',
                        style: caption),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 48,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _load,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.orange,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text('إعادة المحاولة',
                            style: t(14,
                                weight: FontWeight.w800,
                                color: Colors.white)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else
            Expanded(
              child: ListenableBuilder(
                listenable: chatStore,
                builder: (_, __) {
                  final threads =
                      _forceEmpty ? <ChatThread>[] : chatStore.visibleThreads;
                  if (threads.isEmpty) {
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        AppCard(
                          child: Column(
                            children: [
                              Icon(Icons.chat_bubble_outline,
                                  color: AppColors.muted, size: 40),
                              const SizedBox(height: 12),
                              Text('مفيش محادثات لسه', style: titleSm),
                              const SizedBox(height: 4),
                              Text(
                                  'لما تتواصل مع بائع من السوق هتظهر محادثتك هنا',
                                  style: caption,
                                  textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              SizedBox(
                                height: 48,
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: _load,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.orange,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                  ),
                                  child: Text('تحديث',
                                      style: t(14,
                                          weight: FontWeight.w800,
                                          color: Colors.white)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.only(top: 16, bottom: 110),
                    itemCount: threads.length,
                    itemBuilder: (_, i) => _threadRow(threads[i]),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

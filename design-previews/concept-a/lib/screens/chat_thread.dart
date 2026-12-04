import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'market.dart' show ProductPage;

/// a15 — chat thread (demo only, no network).
/// My messages on one side, the other's on the other, bubbles in the
/// app identity (navy mine, white theirs); an image sits inside its
/// bubble; message time under each message; writing bar (max 1000
/// chars), image button, menu (block/unblock + report with a reason
/// of 3–300 chars, validated, then a confirmation).
/// When the listing is unavailable the banner
/// «الإعلان مش متاح — مش هتقدر تبعت» shows and sending is disabled,
/// while reading still works.
/// 3 states: loading (~900ms) / empty (new thread — write the first
/// message) / error with «إعادة المحاولة» (via ?demo=error).
/// Polling: a Timer every 5s (placeholder for the real poll — the
/// demo never calls the network; it just re-reads the in-memory
/// store). Cancelled on dispose.
class ChatThreadScreen extends StatefulWidget {
  final ChatThread thread;

  /// '': عادي | 'error': حالة الخطأ | 'empty': محادثة جديدة فاضية.
  final String demoState;
  const ChatThreadScreen({super.key, required this.thread, this.demoState = ''});

  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen> {
  bool _loading = true;
  bool _loadError = false;
  bool _firstLoad = true;
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _pollTimer;

  ChatThread get _thread => widget.thread;

  @override
  void initState() {
    super.initState();
    _load();
    // While the thread is open: every 5s ask the server for new
    // messages in connected mode, or just re-read the in-memory
    // store in demo mode. Cancelled in dispose.
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (!mounted) return;
      if (live.active && _thread.serverId != null) {
        try {
          await chatStore.loadThread(_thread);
        } catch (_) {}
        if (mounted) setState(() {});
      } else {
        setState(() {});
      }
    });
    // Opening a thread marks it read (unread → 0, badge updates).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      chatStore.markRead(_thread);
      _scrollToBottom();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _load() {
    if (live.active && _thread.serverId != null) {
      _loadLive();
    } else {
      _loadDemo();
    }
  }

  /// Connected mode: fetch the real thread from chat.py.
  Future<void> _loadLive() async {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      await chatStore.loadThread(_thread);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _firstLoad = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = true;
      });
    }
    _scrollToBottom();
  }

  /// تحميل الديمو: تحميل قصير، ثم محتوى — أو خطأ في أول تحميل لو
  /// demoState == 'error' (زرار إعادة المحاولة بيحمل المحتوى عادي).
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
        }
        _firstLoad = false;
      });
      _scrollToBottom();
    });
  }

  void _scrollToBottom() {
    // reverse: true — offset 0 is the bottom (latest message).
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || !_thread.canSend) return;
    // chatStore.send posts to the server in connected mode and falls
    // back to the in-memory store in demo mode.
    final err = await chatStore.send(_thread, text);
    if (!mounted) return;
    if (err != null) {
      showAppSnack(context, err);
      return;
    }
    _text.clear();
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  Future<void> _sendImage() async {
    if (!_thread.canSend) return;
    if (live.active && _thread.serverId != null) {
      final picked = await ImagePicker()
          .pickImage(source: ImageSource.gallery, maxWidth: 1200);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      final err =
          await chatStore.sendImageLive(_thread, base64Encode(bytes));
      if (!mounted) return;
      if (err != null) {
        showAppSnack(context, err);
        return;
      }
      showAppSnack(context, 'تم إرسال الصورة',
          icon: Icons.image_outlined);
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) =>
          _scrollToBottom());
      return;
    }
    // Demo image: the listing's own photo (an existing asset).
    chatStore.sendMessage(_thread, '',
        image: _thread.listingPhoto ?? 'assets/img/ad-honda-city.jpg');
    showAppSnack(context, 'تم إرسال صورة — تجريبي',
        icon: Icons.image_outlined);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  Future<void> _onMenu(String value) async {
    if (value == 'block') {
      final target = !_thread.blocked;
      if (live.active && _thread.serverId != null) {
        final err = await chatStore.blockLive(_thread, target);
        if (!mounted) return;
        if (err != null) {
          showAppSnack(context, err);
          return;
        }
        showAppSnack(
            context,
            target ? 'تم حظر المحادثة' : 'تم إلغاء حظر المحادثة',
            icon: target
                ? Icons.block_outlined
                : Icons.lock_open_outlined);
      } else {
        chatStore.setBlocked(_thread, target);
        showAppSnack(
            context,
            target
                ? 'تم حظر المحادثة — تجريبي'
                : 'تم إلغاء حظر المحادثة — تجريبي',
            icon: target
                ? Icons.block_outlined
                : Icons.lock_open_outlined);
      }
      setState(() {});
    } else if (value == 'report') {
      _showReportSheet();
    }
  }

  void _showReportSheet() {
    final ctrl = TextEditingController();
    String? error;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: EdgeInsets.fromLTRB(
              20, 12, 20, 28 + MediaQuery.of(sheetCtx).viewInsets.bottom),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(28),
              topRight: Radius.circular(28),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('إبلاغ عن المحادثة', style: titleLg),
              const SizedBox(height: 4),
              Text('اكتب سبب البلاغ (3–300 حرف) — بيوصل للإدارة',
                  style: caption),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLength: 300,
                maxLines: 4,
                minLines: 3,
                decoration: InputDecoration(
                  hintText: 'سبب البلاغ...',
                  errorText: error,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.line)),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 10),
                ),
              ),
              const SizedBox(height: 12),
              OrangeButton(
                label: 'إرسال البلاغ',
                icon: Icons.flag_outlined,
                onTap: () async {
                  final reason = ctrl.text.trim();
                  if (reason.length < 3) {
                    setSheetState(() =>
                        error = 'اكتب سبب من 3 حروف على الأقل');
                    return;
                  }
                  Navigator.of(sheetCtx).pop();
                  if (live.active && _thread.serverId != null) {
                    final err =
                        await chatStore.reportLive(_thread, reason);
                    if (!mounted) return;
                    if (err != null) {
                      showAppSnack(context, err);
                      return;
                    }
                  } else {
                    chatStore.report(_thread, reason);
                  }
                  showAppSnack(context, 'تم إرسال البلاغ — شكرًا',
                      icon: Icons.flag_outlined);
                  setState(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// فتح تفاصيل الإعلان من الثريد (الوضع الحي).
  void _openListing() {
    final id = _thread.listingId;
    if (!live.active || id == null) return;
    final ad = MarketAd(_thread.titleDisplay, '', _thread.listingPriceLive ?? _thread.listingPrice, '', Icons.sell_outlined, AppColors.navy, AppColors.navy,
        listingId: id, photo: _thread.listingPhotoLive);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProductPage(ad: ad)));
  }

  Widget _listingCard() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: AppCard(
        key: const Key('thread_listing_card'),
        onTap: live.active && _thread.listingId != null ? _openListing : null,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: _thread.listingPhotoLive != null
                  ? Image.network(_thread.listingPhotoLive!,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          width: 56,
                          height: 56,
                          color: AppColors.cream,
                          child: const Icon(Icons.sell_outlined,
                              color: AppColors.orange)))
                  : _thread.listingPhoto != null
                  ? Image.asset(_thread.listingPhoto!,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                          width: 56,
                          height: 56,
                          color: AppColors.cream,
                          child: const Icon(Icons.sell_outlined,
                              color: AppColors.orange)))
                  : Container(
                      width: 56,
                      height: 56,
                      color: AppColors.cream,
                      child: const Icon(Icons.sell_outlined,
                          color: AppColors.orange)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_thread.listingTitle, style: titleSm),
                  const SizedBox(height: 2),
                  priceText(_thread.listingPriceLive ?? _thread.listingPrice,
                      size: 14, color: AppColors.orange),
                ],
              ),
            ),
            if (live.active && _thread.listingAvailable)
              Container(
                key: const Key('thread_listing_status'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: AppColors.green.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: Text('متاح', style: t(11, weight: FontWeight.w800, color: AppColors.green)),
              ),
            if (!_thread.listingAvailable)
              Container(
                key: const Key('thread_listing_status'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.red.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('غير متاح',
                    style: t(11,
                        weight: FontWeight.w800, color: AppColors.red)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _noticeCard(
      {required IconData icon,
      required String text,
      required Color color,
      String? actionLabel,
      VoidCallback? onAction}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 10),
            Expanded(
                child: Text(text,
                    style: t(13, weight: FontWeight.w700, color: color))),
            if (actionLabel != null) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: onAction,
                child: Text(actionLabel,
                    style: t(13,
                        weight: FontWeight.w800, color: AppColors.orange)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Live images come from the private chat image endpoint (auth
  /// header); demo images are bundled assets.
  Widget _bubbleImage(ChatMessage m) {
    const w = 200.0;
    const h = 140.0;
    Widget fallback() => Container(
        width: w,
        height: h,
        color: AppColors.line,
        child:
            const Icon(Icons.broken_image_outlined, color: AppColors.muted));
    if (m.remoteImage &&
        _thread.serverId != null &&
        m.serverId != null &&
        live.client.token != null) {
      return Image.network(
        live.client.chatImageUrl(_thread.serverId!, m.serverId!),
        width: w,
        height: h,
        fit: BoxFit.cover,
        headers: {'Authorization': 'Bearer ${live.client.token}'},
        errorBuilder: (_, __, ___) => fallback(),
      );
    }
    if (m.image != null) {
      return Image.asset(m.image!,
          width: w,
          height: h,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback());
    }
    return fallback();
  }

  Widget _bubble(ChatMessage m) {
    final mine = m.mine;
    return Align(
      // RTL chat: my messages on the left, the other's on the right
      // (the mirrored WhatsApp convention).
      alignment: mine ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: mine ? AppColors.navy : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: mine ? null : Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (m.isImage)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: _bubbleImage(m),
              ),
            if (m.isImage) const SizedBox(height: 6),
            if (m.text.isNotEmpty)
              Text(m.text,
                  style: t(14,
                      color: mine ? Colors.white : AppColors.ink)),
            const SizedBox(height: 2),
            Text(m.time,
                style: t(10,
                    color: mine ? Colors.white70 : AppColors.muted)),
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    final canSend = _thread.canSend;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            icon: const Icon(Icons.image_outlined, color: AppColors.orange),
            onPressed: canSend ? _sendImage : null,
            tooltip: 'إرسال صورة',
          ),
          Expanded(
            child: TextField(
              controller: _text,
              enabled: canSend,
              maxLength: 1000,
              maxLines: 4,
              minLines: 1,
              decoration: InputDecoration(
                hintText:
                    canSend ? 'اكتب رسالتك...' : 'مش هتقدر تبعت دلوقتي',
                counterText: '',
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.line)),
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 10),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.send_outlined, color: Colors.white),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.orange,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed:
                (canSend && _text.text.trim().isNotEmpty) ? _send : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: Column(
        children: [
          GestureDetector(
            key: const Key('thread_header'),
            behavior: HitTestBehavior.translucent,
            onTap: live.active && _thread.listingId != null ? _openListing : null,
            child: PageHeader(
            title: _thread.sellerDisplay,
            subtitle: 'بخصوص: ${_thread.titleDisplay}',
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!live.active) ...[
                  const DemoBadge(),
                  const SizedBox(width: 2),
                ],
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert_outlined,
                      color: Colors.white),
                  onSelected: _onMenu,
                  itemBuilder: (_) => [
                    PopupMenuItem<String>(
                      value: 'block',
                      child: Text(_thread.blocked
                          ? 'إلغاء الحظر'
                          : 'حظر المحادثة'),
                    ),
                    const PopupMenuItem<String>(
                      value: 'report',
                      child: Text('إبلاغ عن المحادثة'),
                    ),
                  ],
                ),
              ],
            ),
          )),
          if (_loading) ...[
            const SizedBox(height: 120),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 12),
            Center(child: Text('بيحمّل المحادثة...', style: caption)),
          ] else if (_loadError) ...[
            Padding(
              padding: const EdgeInsets.all(16),
              child: AppCard(
                child: Column(
                  children: [
                    const Icon(Icons.error_outline,
                        color: AppColors.red, size: 40),
                    const SizedBox(height: 12),
                    Text('حصل خطأ في تحميل المحادثة', style: titleSm),
                    const SizedBox(height: 4),
                    Text(
                        live.active
                            ? 'اتأكد من الاتصال وحاول تاني'
                            : 'اتأكد من الاتصال وحاول تاني — تجريبي',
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
          ] else ...[
            _listingCard(),
            if (!_thread.listingAvailable)
              _noticeCard(
                icon: Icons.info_outlined,
                text: 'الإعلان مش متاح — مش هتقدر تبعت',
                color: AppColors.red,
              ),
            if (_thread.blocked)
              _noticeCard(
                icon: Icons.block_outlined,
                text: 'المحادثة محظورة — مش هتقدر تبعت',
                color: AppColors.red,
                actionLabel: 'إلغاء الحظر',
                onAction: () async {
                  if (live.active && _thread.serverId != null) {
                    final err = await chatStore.blockLive(_thread, false);
                    if (!mounted) return;
                    if (err != null) {
                      showAppSnack(context, err);
                      return;
                    }
                    showAppSnack(context, 'تم إلغاء حظر المحادثة',
                        icon: Icons.lock_open_outlined);
                  } else {
                    chatStore.setBlocked(_thread, false);
                    showAppSnack(context, 'تم إلغاء حظر المحادثة — تجريبي',
                        icon: Icons.lock_open_outlined);
                  }
                  setState(() {});
                },
              ),
            if (_thread.reportedReason != null)
              _noticeCard(
                icon: Icons.flag_outlined,
                text: 'تم الإبلاغ عن المحادثة — بانتظار مراجعة الإدارة',
                color: AppColors.amber,
              ),
            Expanded(
              child: _thread.messages.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.chat_bubble_outline,
                                color: AppColors.muted, size: 40),
                            const SizedBox(height: 12),
                            Text('لسه مفيش رسائل', style: titleSm),
                            const SizedBox(height: 4),
                            Text('اكتب أول رسالة للبائع من تحت',
                                style: caption, textAlign: TextAlign.center),
                          ],
                        ),
                      ),
                    )
                  : ListenableBuilder(
                      listenable: chatStore,
                      builder: (_, __) => ListView.builder(
                        controller: _scroll,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        itemCount: _thread.messages.length,
                        itemBuilder: (_, i) => _bubble(_thread
                            .messages[_thread.messages.length - 1 - i]),
                      ),
                    ),
            ),
            _composer(),
          ],
        ],
      ),
    );
  }
}

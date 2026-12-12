import '../../ui.dart';
import 'package:flutter/services.dart';
import '../../live.dart';
import '../../page.dart';
import '../../theme.dart';
import 'circle_live.dart';

/// Live delivery code. Owner: sees the code (shown once, can regenerate) and
/// confirms receipt. Accepting neighbour: types the code to mark delivered.
class CircleDeliveryCodeLive extends StatefulWidget {
  final int requestId;
  final bool isOwner;
  const CircleDeliveryCodeLive({super.key, required this.requestId, required this.isOwner});
  @override
  State<CircleDeliveryCodeLive> createState() => _CircleDeliveryCodeLiveState();
}

class _CircleDeliveryCodeLiveState extends State<CircleDeliveryCodeLive> {
  final _codeCtl = TextEditingController();
  String? _code;
  String? _noteTpl;
  String? _noteArg;
  String _status = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final r = await live.client.circleRequest(widget.requestId);
      if (mounted) setState(() { _status = '${r['status']}'; _noteTpl = null;
        _noteArg = null; });
    } catch (e) {
      if (mounted) {
        setState(() {
          _noteTpl = 'مقدرناش نحدّث حالة الطلب: {0}';
          _noteArg = circleErr(e);
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() fn) async {
    setState(() { _busy = true; _noteTpl = null; _noteArg = null; });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() { _noteTpl = '{0}'; _noteArg = circleErr(e); });
    }
    if (mounted) setState(() => _busy = false);
    _refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final owner = widget.isOwner;
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'كود التسليم', subtitle: 'تأكيد استلام الطلب'),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(trArgs('الحالة: {0}', [circleStatusAr(_status)]), key: const Key('circle_dc_status'), style: titleSm),
            const SizedBox(height: 12),
            if (owner) ...[
              if (_status == 'accepted') ...[
                if (_code != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(16)),
                    child: Column(children: [
                      Text('قول الكود ده للجار لما يسلمك الطلب', style: t(13, color: Colors.white70)),
                      const SizedBox(height: 10),
                      Text(_code!, key: const Key('circle_code'), style: t(34, weight: FontWeight.w900, color: Colors.white)),
                      const SizedBox(height: 10),
                      TonalButton(label: 'انسخ الكود', icon: Icons.copy_outlined, onTap: () async {
                        await Clipboard.setData(ClipboardData(text: _code!));
                        if (context.mounted) showAppSnack(context, 'الكود اتنسخ');
                      }),
                    ]),
                  )
                else
                  OrangeButton(label: 'اعرض الكود', icon: Icons.qr_code_outlined, onTap: _busy ? null : () => _run(() async {
                    _code = '${(await live.client.circleCode(widget.requestId))['code']}';
                  })),
                const SizedBox(height: 12),
                TonalButton(label: 'جدّد الكود', icon: Icons.refresh_outlined, onTap: _busy ? null : () => _run(() async {
                  _code = '${(await live.client.circleRegenCode(widget.requestId))['code']}';
                })),
              ],
              if (_status == 'delivered')
                OrangeButton(label: 'أكدت الاستلام', icon: Icons.check_outlined, onTap: _busy ? null : () => _run(() async {
                  await live.client.circleConfirm(widget.requestId);
                })),
              if (_status == 'confirmed')
                Text('تم التسليم والتأكيد. نقاط الثقة اتضافت.', style: t(13, weight: FontWeight.w700, color: AppColors.green)),
            ] else ...[
              if (_status == 'accepted') ...[
                TextField(key: const Key('circle_deliver_code'), controller: _codeCtl, keyboardType: TextInputType.number, maxLength: 4,
                    decoration: InputDecoration(labelText: tr('كود التسليم (4 أرقام)'), counterText: '')),
                const SizedBox(height: 8),
                OrangeButton(label: 'تأكيد التسليم', icon: Icons.check_outlined, onTap: _busy ? null : () => _run(() async {
                  await live.client.circleDeliver(widget.requestId, _codeCtl.text.trim());
                })),
              ],
              if (_status == 'delivered')
                Text('اتسلّم. مستني صاحب الطلب يأكد الاستلام.', style: t(13, weight: FontWeight.w700, color: AppColors.green)),
              if (_status == 'confirmed')
                Text('تم التسليم والتأكيد.', style: t(13, weight: FontWeight.w700, color: AppColors.green)),
            ],
            if (_noteTpl != null) ...[const SizedBox(height: 12), Text(trArgs(_noteTpl!, [_noteArg]), key: const Key('circle_dc_note'), style: t(13, weight: FontWeight.w700, color: AppColors.red))],
          ]),
        ),
      ]),
    );
  }
}

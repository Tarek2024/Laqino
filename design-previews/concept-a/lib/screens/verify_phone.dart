import 'dart:async';
import '../ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme.dart';
import '../live.dart';

/// WhatsApp phone verification (main: POST /verify/start + /verify/status).
/// The user sends the 6-digit code to Laqino's WhatsApp number from the SAME
/// phone; we poll every 3s. Pops `true` once the server says verified.
/// purpose: 'register' | 'reset'. Code is valid 10 minutes (expires_in).
class VerifyPhoneScreen extends StatefulWidget {
  final String phone;
  final String purpose;
  const VerifyPhoneScreen({super.key, required this.phone, required this.purpose});

  @override
  State<VerifyPhoneScreen> createState() => _VerifyPhoneScreenState();
}

class _VerifyPhoneScreenState extends State<VerifyPhoneScreen> {
  Map? _r;
  String? _err;
  Timer? _timer;
  DateTime? _until;
  bool _polling = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    _timer?.cancel();
    setState(() {
      _r = null;
      _err = null;
    });
    final r = await live.verifyStart(
        widget.phone, widget.purpose, (m) => _err = m);
    if (!mounted) return;
    if (r == null) {
      setState(() {});
      return;
    }
    _until = DateTime.now()
        .add(Duration(seconds: (r['expires_in'] as num?)?.toInt() ?? 600));
    setState(() => _r = r);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_polling || _done || _r == null) return;
    if (DateTime.now().isAfter(_until!)) {
      _timer?.cancel();
      setState(() {
        _r = null;
        _err = 'انتهت صلاحية الكود، ابدأ من جديد';
      });
      return;
    }
    _polling = true;
    try {
      final v = await live.verifyStatus(widget.phone, widget.purpose);
      if (v == true && mounted && !_done) {
        _done = true;
        _timer?.cancel();
        Navigator.pop(context, true);
      }
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final r = _r;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          foregroundColor: AppColors.navy,
          title: Text('تأكيد رقم الهاتف',
              style: t(17, weight: FontWeight.w800, color: AppColors.heading))),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: r == null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                if (_err == null)
                  Center(child: CircularProgressIndicator())
                else ...[
                  Text(_err!,
                      textAlign: TextAlign.center,
                      style: t(15, weight: FontWeight.w700)),
                  SizedBox(height: 16),
                  Center(
                      child: FilledButton(
                          onPressed: _start,
                          style: FilledButton.styleFrom(
                              backgroundColor: AppColors.orange),
                          child: const Text('حاول من جديد'))),
                ],
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      trArgs('ابعت رسالة واتساب لرقم لاقينو ({0}) فيها الكود ده، ولازم تبعتها من نفس الرقم {1}:', [r['wa_number'], widget.phone]),
                      style: t(15, weight: FontWeight.w600)),
                  const SizedBox(height: 20),
                  GestureDetector(
                    onLongPress: () {
                      Clipboard.setData(ClipboardData(text: '${r['code']}'));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      decoration: BoxDecoration(
                          color: AppColors.card,
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: AppColors.heading, width: 1.5)),
                      child: Center(
                        child: Text('${r['code']}',
                            textDirection: TextDirection.ltr,
                            key: const Key('verify-code'),
                            style: t(34,
                                weight: FontWeight.w900,
                                color: AppColors.heading)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: () => launchUrl(Uri.parse('${r['wa_link']}'),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.chat_outlined),
                      label: Text('فتح واتساب وإرسال الكود',
                          style: t(15,
                              weight: FontWeight.w800, color: Colors.white)),
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999))),
                    ),
                  ),
                  SizedBox(height: 16),
                  Text('بعد ما تبعت الرسالة هنكمل تلقائيًا. الكود صالح 10 دقائق.',
                      textAlign: TextAlign.center,
                      style: t(13, color: AppColors.muted)),
                  SizedBox(height: 12),
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('إلغاء')),
                ],
              ),
      ),
    );
  }
}

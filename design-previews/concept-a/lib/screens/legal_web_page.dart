import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../page.dart';
import '../theme.dart';
import '../ui.dart';

/// صفحة رابط قانوني جوه التطبيق (WebView)، مش في المتصفح الخارجي.
///
/// لو الجهاز مش قادر يعمل WebView (منصة مش مدعومة، أو اختبار ويدجت) بنعرض
/// رسالة واضحة وزرار يفتح نفس الرابط في المتصفح الجوهري بدل صفحة بيضا.
class LegalWebPage extends StatefulWidget {
  final String title;
  final String url;
  const LegalWebPage({super.key, required this.title, required this.url});

  @override
  State<LegalWebPage> createState() => _LegalWebPageState();
}

class _LegalWebPageState extends State<LegalWebPage> {
  WebViewController? _web;
  bool _failed = false;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _open() {
    try {
      final c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.disabled)
        ..setBackgroundColor(AppColors.bg)
        ..setNavigationDelegate(NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _progress = 100);
          },
          onWebResourceError: (e) {
            // أخطاء الموارد الفرعية (صور/خطوط) مش سبب لتعطيل الصفحة كلها.
            if ((e.isForMainFrame ?? true) && mounted) {
              setState(() => _failed = true);
            }
          },
        ))
        ..loadRequest(Uri.parse(widget.url));
      setState(() {
        _web = c;
        _failed = false;
      });
    } catch (_) {
      setState(() {
        _web = null;
        _failed = true;
      });
    }
  }

  /// بديل لما الـWebView نفسه مش متاح: نفس الرابط في المتصفح الجوهري.
  Future<void> _openOutside() async {
    try {
      final ok = await launchUrl(Uri.parse(widget.url),
          mode: LaunchMode.inAppBrowserView);
      if (ok) return;
      await launchUrl(Uri.parse(widget.url),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        showAppSnack(context, 'مش قادر أفتح الرابط', icon: Icons.error_outline);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    return AppDirectionality(
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.navy,
          foregroundColor: AppColors.card,
          automaticallyImplyLeading: false,
          leadingWidth: 64,
          leading: const Padding(
            padding: EdgeInsetsDirectional.only(start: 8),
            child: DarkBackButton(),
          ),
          title: Text(widget.title,
              style: t(18, weight: FontWeight.w800, color: Colors.white)),
        ),
        body: _failed || web == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: AppCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.public_off_outlined,
                            color: AppColors.orange, size: 28),
                        const SizedBox(height: 10),
                        Text('مش قادر أفتح الصفحة',
                            key: const Key('legal_web_failed'),
                            style: bodyBold,
                            textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OrangeButton(
                          key: const Key('legal_web_open_browser'),
                          label: 'افتح في المتصفح',
                          icon: Icons.open_in_new,
                          onTap: _openOutside,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : Stack(
                children: [
                  WebViewWidget(key: const Key('legal_web_view'), controller: web),
                  if (_progress < 100)
                    const LinearProgressIndicator(
                        minHeight: 2, color: AppColors.orange),
                ],
              ),
      ),
    );
  }
}

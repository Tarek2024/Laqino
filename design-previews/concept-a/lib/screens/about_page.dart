import 'package:url_launcher/url_launcher.dart';

import '../app_version.dart';
import '../page.dart';
import '../theme.dart';
import '../ui.dart';
import 'legal_web_page.dart';

/// «عن التطبيق»: الشعار والوصف، وقسم الدعم (واتساب + إيميل)، وقسم قانوني
/// (الخصوصية والشروط والتواصل) بفتح جوه التطبيق، ورقم الإصدار الحقيقي من
/// الحزمة المثبّتة. المحتوى منقول من النسخة القديمة بالحرف.
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  static const _wa = 'https://wa.me/201017011170';
  static const _mail = 'Laqino100@gmail.com';
  static const _privacy = 'https://laqino.tech/privacy';
  static const _terms = 'https://laqino.tech/terms';
  static const _contact = 'https://laqino.tech/contact';

  AppVersionInfo? _ver;

  @override
  void initState() {
    super.initState();
    readAppVersion().then((v) {
      if (mounted) setState(() => _ver = v);
    });
  }

  /// واتساب والإيميل بيتفتحوا في تطبيقاتهم بره؛ الروابط القانونية جوه التطبيق.
  Future<void> _open(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (ok) return;
    } catch (_) {}
    if (mounted) {
      showAppSnack(context, 'مش قادر أفتح الرابط', icon: Icons.error_outline);
    }
  }

  void _openLegal(String title, String url) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => LegalWebPage(title: title, url: url)));
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final v = _ver;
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
          title: Text('عن التطبيق',
              style: t(18, weight: FontWeight.w800, color: Colors.white)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Center(
              child: Column(
                children: [
                  const LaqinoLogoMark(size: 88),
                  const SizedBox(height: 12),
                  const LaqinoWordmark(size: 30),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text('لاقينو حلقة وصل بتقرّب لك اللي محتاجه — منكم وليكم.',
                key: const Key('about_tagline'),
                textAlign: TextAlign.center,
                style: t(14, weight: FontWeight.w700, color: AppColors.ink)),
            const SizedBox(height: 24),
            Text('الدعم', style: titleMd),
            const SizedBox(height: 10),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _row(
                    key: const Key('about_whatsapp'),
                    icon: Icons.chat_outlined,
                    title: 'واتساب لاقينو',
                    sub: '201017011170',
                    onTap: () => _open(Uri.parse(_wa)),
                  ),
                  _divider(),
                  _row(
                    key: const Key('about_email'),
                    icon: Icons.mail_outline,
                    title: _mail,
                    onTap: () => _open(Uri.parse('mailto:$_mail')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text('قانوني', style: titleMd),
            const SizedBox(height: 10),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _link(
                    key: const Key('about_privacy'),
                    label: 'سياسة الخصوصية',
                    url: _privacy,
                  ),
                  _divider(),
                  _link(
                    key: const Key('about_terms'),
                    label: 'الشروط والأحكام',
                    url: _terms,
                  ),
                  _divider(),
                  _link(
                    key: const Key('about_contact'),
                    label: 'تواصل معنا',
                    url: _contact,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            if (v != null)
              Center(
                child: Text(
                    trArgs('الإصدار {0} ({1})', [v.name, v.build]),
                    key: const Key('about_version'),
                    style: caption),
              ),
          ],
        ),
      ),
    );
  }

  /// صف دعم: أيقونة + عنوان + سطر اختياري + سهم.
  Widget _row({
    required Key key,
    required IconData icon,
    required String title,
    String? sub,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: AppColors.orange, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: bodyBold),
                    if (sub != null && sub.isNotEmpty)
                      Text(sub, style: caption),
                  ],
                ),
              ),
              ForwardChevron(outlined: true, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  /// صف رابط قانوني: بلون الرابط في التصميم (برتقالي + خط تحته) عشان يبان
  /// إنه قابل للضغط، وبيفتح جوه التطبيق.
  Widget _link({required Key key, required String label, required String url}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: () => _openLegal(tr(label), url),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              const Icon(Icons.description_outlined,
                  color: AppColors.orange, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label,
                    style: t(14,
                        weight: FontWeight.w800,
                        color: AppColors.orange,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.orange)),
              ),
              ForwardChevron(outlined: true, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider() => Divider(height: 1, indent: 48, color: AppColors.line);
}

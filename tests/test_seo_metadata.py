"""فحوص SEO/robots/sitemap/noindex — نُقلت من فرع test/responsive-seo-ci كاختبار بدل workflow.

المصدر التاريخي: .github/workflows/safe-preview-checks.yml على origin/test/responsive-seo-ci.
لا شبكة ولا نشر: تقرأ static فقط، وتستخدم محلّل HTML/XML بدل مطابقة نصوص عابرة،
وتتحقق أن كل فحص يفشل فعلًا على مدخل ناقص (حتى لا يكون فحصًا شكليًا يمر دائمًا).
"""
import os as _o, sys as _s
from html.parser import HTMLParser
from xml.etree import ElementTree
from pathlib import Path
_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
ROOT = Path('static')
HOST = 'https://laqino.tech'

def check(cond, message):
    if not cond:
        raise AssertionError(message)
    print('PASS', message)

class Head(HTMLParser):
    """يجمع title وmeta وlink من رأس الصفحة فقط (لا نصوص داخل تعليقات أو سكربتات)."""
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.title = ''
        self._in_title = False
        self.meta = {}
        self.canonical = None
        self._skip = 0
    def handle_starttag(self, tag, attrs):
        a = {k.lower(): (v or '') for k, v in attrs}
        if tag in ('script', 'style'):
            self._skip += 1
        if tag == 'title':
            self._in_title = True
        elif tag == 'meta':
            name = (a.get('name') or a.get('property') or '').lower()
            if name:
                self.meta[name] = a.get('content', '')
        elif tag == 'link' and a.get('rel', '').lower() == 'canonical':
            self.canonical = a.get('href')
    def handle_endtag(self, tag):
        if tag in ('script', 'style') and self._skip:
            self._skip -= 1
        if tag == 'title':
            self._in_title = False
    def handle_data(self, data):
        if self._in_title and not self._skip:
            self.title += data

def head_of(html):
    p = Head(); p.feed(html); return p

def seo_problems(h):
    """يرجع قائمة المشاكل في وسوم صفحة واحدة. القائمة الفارغة = سليمة."""
    out = []
    if not h.title.strip():
        out.append('title فارغ')
    if not h.meta.get('description', '').strip():
        out.append('description فارغة')
    for tag in ('og:title', 'og:description', 'og:url'):
        if not h.meta.get(tag, '').strip():
            out.append(f'{tag} غائب أو فارغ')
    return out

def sitemap_locs(xml_text):
    root = ElementTree.fromstring(xml_text)
    ns = '{http://www.sitemaps.org/schemas/sitemap/0.9}'
    return [e.text.strip() for e in root.iter(ns + 'loc') if e.text]

def sitemap_problems(xml_text):
    out = []
    try:
        locs = sitemap_locs(xml_text)
    except ElementTree.ParseError as exc:
        return [f'XML غير صالح: {exc}']
    if not locs:
        out.append('sitemap بلا روابط')
    if len(locs) != len(set(locs)):
        out.append('روابط مكررة')
    if any(not l.startswith(HOST + '/') for l in locs):
        out.append('روابط خارج المضيف الرسمي')
    return out

def robots_directives(text):
    """يُرجع توجيهات robots الفعلية فقط، متجاهلًا التعليقات والأسطر الفارغة."""
    out = []
    for raw in text.splitlines():
        line = raw.split('#', 1)[0].strip()
        if line and ':' in line:
            key, value = line.split(':', 1)
            out.append((key.strip().lower(), value.strip()))
    return out

# ---- الملفات الحقيقية ----
home = head_of((ROOT / 'index.html').read_text(encoding='utf-8'))
market = head_of((ROOT / 'market.html').read_text(encoding='utf-8'))
robots = (ROOT / 'robots.txt').read_text(encoding='utf-8')
sitemap = (ROOT / 'sitemap.xml').read_text(encoding='utf-8')

check(not seo_problems(home), 'الرئيسية: title/description/Open Graph كلها موجودة وغير فارغة')
check(home.canonical == HOST + '/', 'الرئيسية: canonical للمضيف الرسمي عبر <link rel=canonical>')
check(not seo_problems(market), 'السوق: title/description/Open Graph كلها موجودة وغير فارغة')
check(market.canonical == HOST + '/market.html', 'السوق: canonical الصحيح')

directives = robots_directives(robots)
check(('disallow', '/api/') in directives, 'robots يمنع /api/ كتوجيه فعلي لا كنص في تعليق')
check(('sitemap', HOST + '/sitemap.xml') in directives, 'robots يشير إلى sitemap الرسمي كتوجيه فعلي')

locs = sitemap_locs(sitemap)
check(len(locs) >= 1, 'sitemap فيه رابط واحد على الأقل')
check(not sitemap_problems(sitemap), 'sitemap: XML صالح، بلا تكرار، وكل الروابط على المضيف الرسمي')

for name in ('admin.html', 'pharmacy.html', 'courier.html', 'register.html'):
    h = head_of((ROOT / name).read_text(encoding='utf-8'))
    robots_meta = h.meta.get('robots', '').lower()
    check('noindex' in robots_meta and 'nofollow' in robots_meta, f'{name} غير مفهرسة عبر <meta name=robots>')

for name in ('index.html', 'market.html'):
    h = head_of((ROOT / name).read_text(encoding='utf-8'))
    check('noindex' not in h.meta.get('robots', '').lower(), f'{name} قابلة للفهرسة (ليست noindex)')

noindex_paths = {'/admin.html', '/pharmacy.html', '/courier.html', '/register.html'}
check(not (noindex_paths & {l.replace(HOST, '') for l in locs}), 'الصفحات noindex غير مدرجة في sitemap')

# ---- إثبات أن الفحوص ليست شكلية: نفس الدوال تفشل على مدخل ناقص ----
check(seo_problems(head_of('<html><head><title></title></head></html>')), 'فحص SEO يفشل فعلًا على صفحة بلا وسوم')
check(seo_problems(head_of('<html><head><title>t</title><meta name="description" content=" "></head></html>')), 'فحص SEO يفشل على description فارغة')
check(seo_problems(head_of('<!-- <meta property="og:title" content="x"> --><html><head><title>t</title><meta name="description" content="d"><meta property="og:description" content="d"><meta property="og:url" content="u"></head></html>')), 'وسم داخل تعليق HTML لا يُحتسب')
check(sitemap_problems('<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"></urlset>') == ['sitemap بلا روابط'], 'sitemap فارغ يفشل ولا يمر بقائمة فارغة')
check('روابط مكررة' in sitemap_problems(f'<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>{HOST}/</loc></url><url><loc>{HOST}/</loc></url></urlset>'), 'روابط sitemap المكررة تفشل')
check('روابط خارج المضيف الرسمي' in sitemap_problems('<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"><url><loc>https://example.com/</loc></url></urlset>'), 'روابط sitemap الخارجية تفشل')
check(('disallow', '/api/') not in robots_directives('# Disallow: /api/\nUser-agent: *\nAllow: /'), 'تعليق robots لا يُحتسب كتوجيه')
print('ALL SEO CHECKS PASSED')

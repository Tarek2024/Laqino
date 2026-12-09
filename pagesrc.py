"""Test helper: page source with the extracted /js/*.js scripts put back inline.

Big inline <script> blocks were moved to static/js/<page>.js (replaced in place by a
synchronous <script src="/js/..."></script>). Tests that assert on the page's script
text read it through page_text() so they see the same bytes as before the move.
"""
import os, re
ROOT = os.path.dirname(os.path.abspath(__file__))

def page_text(name):
    """name: 'register' or 'register.html'. Returns the HTML with local /js/ scripts re-inlined."""
    if not name.endswith(".html"): name += ".html"
    with open(os.path.join(ROOT, "static", name), encoding="utf-8", newline="") as f: html = f.read()
    def inline(m):
        with open(os.path.join(ROOT, "static", "js", m.group(1)), encoding="utf-8", newline="") as f: return "<script>" + re.sub(r"</script", r"<\\/script", f.read(), flags=re.I) + "</script>"
    return re.sub(r'<script src="/js/([A-Za-z0-9._-]+)"></script>', inline, html)

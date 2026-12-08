import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""Static contract: homepage shell is search-first, resilient, and keeps the four sections."""
from pagesrc import page_text
import re
from pathlib import Path
ROOT = Path(__file__).resolve().parent.parent
html = page_text("index")
version = dict(line.split("=",1) for line in (ROOT / "VERSION").read_text().splitlines() if "=" in line)
sw = (ROOT / "static/sw.js").read_text(encoding="utf-8")
def check(name, condition):
    print(("PASS " if condition else "FAIL ") + name)
    if not condition: raise AssertionError(name)
def extract(source, start, end):
    a=source.index(start); b=source.index(end,a); return source[a:b]
home=extract(html,"async function home(){","\nlet FG=0")
cards=extract(html,"function homeSectionCards(","\nasync function home(){")
symbols={k:extract(html,f'<symbol id="{k}"',"</symbol>") for k in ("i3-med","i3-souq","i3-svc","i3-moto")}
check("four original section icons are present", all(symbols.values()))
check("home section builder retains medical, market and delivery cards", all(k in cards for k in ("med:","souq:","dlv:")))
check("search renders before managed promo, then section cards", home.index('class="home-search"') < home.index('class="home-promo"') and home.index('class="home-promo"') < home.index('class="tiles"'))
pre_extras = home.split("const hydrateExtras=")[0]
check("home shell is returned without awaiting remote data", "await Promise.allSettled" not in pre_extras and "Promise.allSettled(requests)" in pre_extras and "return shell;" in home and "requestIdleCallback" in home)
check("initial-render emergency fallback and diagnostic logger exist", "home-initial-render" in html and "window.__laqinoHomeLog" in html and "home-hydration-render" in html)
# إعلانات الإدارة بقت كاروسيل جديد (#homeAds / .home-ads-track / .ad-card /
# startAdPager) بدل ما كانت بتتحقن في سلايدات البرومو. المعنى المطلوب لسه واحد:
# إعلانات الإدارة في مكان لوحدها، وفيد السوق («أحدث الإعلانات» / home-latest)
# مكان تاني، ولو مفيش إعلانات إدارة البرومو بيرجع للترحيب بس.
_ads_block = extract(home, "const adsHost=document.getElementById('homeAds')", "const footer=")
check("managed campaigns are distinct from the user marketplace feed",
      "home-campaigns'" in home
      and "const adsHost=document.getElementById('homeAds')" in home
      and 'class="home-ads-track single"' in home
      and 'class="ad-card"' in home
      and "startAdPager()" in home
      and "else if(track){track.innerHTML=fallbackPromo;startHomePromo()}" in home
      and "home-latest" in home
      and "home-latest" not in _ads_block
      and "homeLatestAds" not in _ads_block)
check("managed ad pager has its own dots and stops on first touch", "home-ads-dots" in html and "home-ads-dot" in html and "'pointerdown','touchstart','wheel'" in html)
check("homepage request timeouts abort the underlying fetch", "const timeout=(request,ms)" in home and "signal?{signal}" in html and "signal=>api('/home-campaigns'" in home)
check("diagnostic report requires explicit user confirmation before opening WhatsApp", "window.sendHomeDiagnostics" in html and "confirm(" in html and "homeDiagnosticsAction" in html)
check("homepage carousel never uses vertical scrollIntoView", "scrollIntoView(" not in html and "track.scrollTo({left:slides[n].offsetLeft" in html)
check("homepage carousel exposes slider dots for multiple ads", "home-promo-dots" in html and "home-promo-dot" in html)
check("local shops use a distinct storefront icon", '<symbol id="i3-shop"' in html and "card('shops',I3('shop')" in html)
check("products are not a standalone homepage card and remain within medical services", "card('products'" not in html and "FT.products?msc('prod'" in html)
check("static trust panel is replaced with live latest marketplace ads", 'class="home-latest"' in html and "homeLatestAds" in html and "home-trust-steps" not in html)

check("service worker cache and VERSION agree", version.get("cache") in sw)
print("ALL HOMEPAGE CONTRACT CHECKS PASSED")

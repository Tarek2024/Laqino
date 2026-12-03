#!/usr/bin/env python3
"""يولّد static/dark/<page>.css : طبقة الوضع الداكن لكل صفحة من الأنماط الفاتحة الموجودة.

لا يعدّل أي ملف CSS أصلي. لكل قاعدة تحدد ألوانًا فاتحة (خلفيات/نصوص/حدود) يُكتب نظيرها الداكن تحت
html[data-theme=dark]، بخريطة ألوان ثابتة (تحافظ على درجة اللون: الأزرق الكحلي والبرتقالي هوية لاقينو تبقى)،
وليس عكسًا للألوان. الأنماط المكتوبة inline في الـHTML/JS تُغطّى بمحددات [style*=...].
التشغيل: python3 tools/gen_dark.py  (بعد أي تعديل على ألوان الواجهة)
"""
import colorsys, glob, os, re, sys
import tinycss2

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ST = os.path.join(ROOT, "static")
OUT = os.path.join(ST, "dark")
D = "html[data-theme=dark]"

HEX = re.compile(r"#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{4}|[0-9a-fA-F]{3})\b")
RGB = re.compile(r"rgba?\(\s*(\d+)\s*[, ]\s*(\d+)\s*[, ]\s*(\d+)\s*(?:[,/]\s*([\d.]+%?)\s*)?\)")


def parse(tok):
    t = tok.lower()
    if t.startswith("#"):
        h = t[1:]
        if len(h) in (3, 4): h = "".join(c * 2 for c in h)
        r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
        a = int(h[6:8], 16) / 255 if len(h) == 8 else 1.0
        return r, g, b, a
    return None


def hsl(r, g, b):
    h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
    return h * 360, s, l


def fmt(h, s, l, a=1.0):
    r, g, b = colorsys.hls_to_rgb((h % 360) / 360, max(0, min(1, l)), max(0, min(1, s)))
    out = "#%02x%02x%02x" % (round(r * 255), round(g * 255), round(b * 255))
    if a < 0.999: out += "%02x" % round(a * 255)
    return out


SURF = [(0.985, "#172033"), (0.95, "#1b2639"), (0.90, "#202d44"), (0.0, "#283852")]


def bg_map(r, g, b, a):
    h, s, l = hsl(r, g, b)
    if a < 0.98 and l > 0.9 and s < 0.2: return None  # شفافية بيضاء فوق عنصر داكن: تبقى
    if l < 0.80: return None  # كحلي/برتقالي/ألوان غامقة: هوية، تبقى
    if s < 0.28:
        for th, c in SURF:
            if l >= th:
                return c + ("%02x" % round(a * 255) if a < 0.98 else "")
    # فاتح ملوّن (تنبيه أحمر/أصفر/أخضر/أزرق خفيف): نفس اللون بدرجة غامقة
    return fmt(h, min(s, 0.5) * 0.8, 0.20, a)


def text_map(r, g, b, a):
    h, s, l = hsl(r, g, b)
    if l >= 0.78: return None  # نص أبيض/فاتح فوق خلفية غامقة: يبقى
    if s < 0.28:  # رمادي/حبر
        if l < 0.28: return fmt(h, s, 0.92, a)
        if l < 0.5: return fmt(h, min(s, .2), 0.72, a)
        return fmt(h, min(s, .2), 0.66, a)
    if 15 <= h <= 48 and s > 0.6 and l >= 0.42: return None  # برتقالي هوية
    if h < 15 or h > 335: return fmt(h, 0.95, 0.74, a)  # أحمر
    if 80 <= h <= 170: return fmt(h, 0.55, 0.62, a)  # أخضر
    return fmt(h, min(1, s * 0.95), 0.80 if l < 0.3 else 0.72, a)  # كحلي/أزرق/بنفسجي/أصفر غامق


def border_map(r, g, b, a):
    h, s, l = hsl(r, g, b)
    if l < 0.72: return None
    if a < 0.98 and s < 0.2: return None
    return fmt(h, min(s, .35) * 0.6, 0.24, a)


def conv(value, fn):
    """يستبدل كل لون في القيمة. يرجع (القيمة الجديدة، هل تغيّر، هل بقي لون هوية)."""
    changed = [False]

    def rep(m):
        p = parse(m.group(0))
        res = fn(*p)
        if res is None: return m.group(0)
        changed[0] = True
        return res

    def rep2(m):
        r, g, b = int(m.group(1)), int(m.group(2)), int(m.group(3))
        a = m.group(4)
        a = (float(a[:-1]) / 100 if a and a.endswith("%") else float(a)) if a else 1.0
        res = fn(r, g, b, a)
        if res is None: return m.group(0)
        changed[0] = True
        return res

    v = HEX.sub(rep, value)
    v = RGB.sub(rep2, v)
    if value.strip().lower() in ("white", "#fff"):
        pass
    v2 = re.sub(r"\bwhite\b", lambda m: (lambda r: (changed.__setitem__(0, True) or r) if r else m.group(0))(fn(255, 255, 255, 1.0)), v)
    return v2, changed[0]


BGP = {"background", "background-color", "background-image"}
TXP = {"color", "fill", "stroke", "caret-color", "text-decoration-color", "-webkit-text-fill-color"}
BDP = {"border", "border-top", "border-bottom", "border-left", "border-right", "border-color", "border-top-color",
       "border-bottom-color", "border-left-color", "border-right-color", "border-inline-start", "border-inline-end",
       "outline", "outline-color", "border-block-start", "border-block-end", "border-inline-start-color", "border-inline-end-color"}


def has_keep_bg(decls):
    for name, val in decls:
        if name in BGP:
            toks = HEX.findall(val) + [m.group(0) for m in RGB.finditer(val)]
            for t in toks:
                p = parse(t) if t.startswith("#") else None
                if p is None: continue
                h, s, l = hsl(*p[:3])
                if p[3] > 0.6 and l < 0.8 and s > 0.4: return True
            if "var(--navy" in val or "var(--orange" in val: return True
    return False


def map_decl(name, val, keep_bg):
    """يرجع قيمة داكنة أو None."""
    name = name.lower()
    if name in BGP:
        v, ch = conv(val, bg_map)
        return v if ch else None
    if name in TXP:
        if keep_bg: return None
        if name == "color" and val.strip().startswith("var(--navy2)"): return "#a9c4f5"
        if name == "color" and val.strip().startswith("var(--navy)"): return "#cfe0ff"
        v, ch = conv(val, text_map)
        return v if ch else None
    if name in BDP:
        v, ch = conv(val, border_map)
        return v if ch else None
    return None


def split_selectors(prelude):
    sels, cur, depth = [], [], 0
    for t in prelude:
        if t.type == "literal" and t.value == "," and depth == 0:
            sels.append(tinycss2.serialize(cur).strip()); cur = []; continue
        cur.append(t)
    if cur: sels.append(tinycss2.serialize(cur).strip())
    return [s for s in sels if s]


def prefix(sel):
    if sel.startswith(":root") or sel.startswith("@"): return None
    if re.match(r"^html\b", sel): return D + sel[4:]
    if sel.startswith("body") or sel.startswith("*"): return D + " " + sel
    return D + " " + sel


def process_rules(rules, out, indent=""):
    for r in rules:
        if r.type == "qualified-rule":
            decls = []
            for d in tinycss2.parse_declaration_list(r.content, skip_comments=True, skip_whitespace=True):
                if d.type == "declaration": decls.append((d.name, tinycss2.serialize(d.value).strip(), d.important))
            kb = has_keep_bg([(n, v) for n, v, _ in decls])
            lines = []
            for n, v, imp in decls:
                nv = map_decl(n, v, kb)
                if nv is not None and nv != v: lines.append("%s:%s%s" % (n, nv, "!important" if imp else ""))
            if not lines: continue
            sels = [prefix(s) for s in split_selectors(r.prelude)]
            sels = [s for s in sels if s]
            if not sels: continue
            out.append("%s%s{%s}" % (indent, ",".join(sels), ";".join(lines)))
        elif r.type == "at-rule" and r.lower_at_keyword in ("media", "supports") and r.content is not None:
            inner = []
            process_rules(tinycss2.parse_rule_list(r.content, skip_comments=True, skip_whitespace=True), inner, indent)
            if inner: out.append("@%s %s{%s}" % (r.lower_at_keyword, tinycss2.serialize(r.prelude).strip(), "".join(inner)))


def css_to_dark(text):
    out = []
    process_rules(tinycss2.parse_stylesheet(text, skip_comments=True, skip_whitespace=True), out)
    return out


INLINE = re.compile(r"""(?<![\w-])((?:background(?:-color)?|color|border(?:-top|-bottom|-left|-right|-color)?|border-inline-(?:start|end)|outline)\s*:\s*[^;"'`}<>]*?(?:#[0-9a-fA-F]{3,8}\b|rgba?\([^)]*\)|\bwhite\b)[^;"'`}<>]*)""")


def inline_rules(text):
    seen, out = set(), []
    for m in INLINE.finditer(text):
        decl = m.group(1).strip()
        if "${" in decl or "'+" in decl or "+'" in decl or "\\" in decl: continue
        if decl in seen: continue
        seen.add(decl)
        name, _, val = decl.partition(":")
        nv = map_decl(name.strip(), val.strip(), False)
        if nv is None or nv == val.strip(): continue
        if "\"" in decl: continue
        out.append('%s [style*="%s;"],%s [style$="%s"]{%s:%s!important}' % (D, decl, D, decl, name.strip(), nv))
    return out


def read(p):
    try:
        return open(p, encoding="utf-8").read()
    except OSError:
        return ""


def main():
    os.makedirs(OUT, exist_ok=True)
    for page in sorted(glob.glob(os.path.join(ST, "*.html"))):
        name = os.path.basename(page)[:-5]
        html = read(page)
        css_files = [h.split("?")[0] for h in re.findall(r'<link[^>]*rel="stylesheet"[^>]*href="(/[^"]+)"', html)]
        parts = ["/* مولَّد بـ tools/gen_dark.py — لا تعدّله يدويًا. التعديلات اليدوية في static/dark-extra.css */"]
        for cf in css_files: parts += css_to_dark(read(os.path.join(ST, cf.lstrip("/"))))
        for blk in re.findall(r"<style[^>]*>(.*?)</style>", html, re.S): parts += css_to_dark(blk)
        scan = html
        for s in re.findall(r'<script[^>]*src="(/[^"]+)"', html): scan += "\n" + read(os.path.join(ST, s.split("?")[0].lstrip("/")))
        for cf in css_files: pass
        parts += inline_rules(scan)
        open(os.path.join(OUT, name + ".css"), "w", encoding="utf-8").write("\n".join(parts) + "\n")
        print(name, len(parts), "rules")


if __name__ == "__main__":
    main()

"""التنقل في لوحة الإدارة داخل اختبارات المتصفح.

لوحة الإدارة على الموبايل (عرض ≤860) بقت درج منسحب: أزرار الأقسام مخفية لحد ما
المستخدم يفتح الدرج من زر ☰ في الهيدر، وأزرار كل مجموعة مخفية كمان لحد ما يفتح
المجموعة. الاختبارات دي بتغطي مسار النقر الحقيقي، فبنتنقل بنفس الخطوات بدل ما
نفترض إن الزرار ظاهر. على الديسكتوب (فوق 860) مفيش ☰ والأزرار كلها ظاهرة،
فالمساعد مابيعملش حاجة.
"""


def _menu_visible(pg):
    try:
        m = pg.locator("header.adm-top .menu-btn")
        return m.count() > 0 and m.first.is_visible()
    except Exception:
        return False


def _drawer_open(pg):
    try:
        return bool(pg.evaluate("()=>{const a=document.getElementById('app');return !!a&&a.classList.contains('menu-open')}"))
    except Exception:
        return False


def open_drawer(pg, settle=400):
    """يفتح درج الموبايل لو الزرار ظاهر والدرج مقفول. بيرجع True لو فتحه."""
    if not _menu_visible(pg) or _drawer_open(pg):
        return False
    pg.locator("header.adm-top .menu-btn").first.click()
    pg.wait_for_timeout(settle)
    return True


def _expand_group(pg, loc):
    """يفتح مجموعة الزرار لو مقفولة — بنفس النقر على عنوان المجموعة."""
    try:
        loc.evaluate("b=>{const g=b.closest('.nav-group');if(!g)return;if(!g.classList.contains('open')){const t=g.querySelector('.nav-title');if(t)t.click();else g.classList.add('open')}}")
        pg.wait_for_timeout(250)
    except Exception:
        pass


def nav_ready(pg, timeout=15000):
    """يستنى القائمة تبقى موجودة بعد الدخول. مابيفتحش الدرج: الزراير على الموبايل
    مخفية بحكم التصميم، وفتح الدرج هيسيب سكريم فوق المحتوى يعترض النقر عليه."""
    pg.wait_for_selector("nav button", state="attached", timeout=timeout)
    return True


def nav_present(pg, sel, timeout=15000):
    """يستنى زرار قسم معيّن يبقى موجود في القائمة (مش شرط ظاهر) وبيرجّع الـlocator."""
    loc = pg.locator(sel).first
    loc.wait_for(state="attached", timeout=timeout)
    return loc


def nav_click_index(pg, i, timeout=15000):
    """يدوس زرار القائمة رقم i بمسار نقر حقيقي (درج الموبايل + فتح المجموعة)."""
    loc = pg.locator("nav button").nth(i)
    loc.wait_for(state="attached", timeout=timeout)
    if not loc.is_visible():
        open_drawer(pg)
    if not loc.is_visible():
        _expand_group(pg, loc)
    if not loc.is_visible():
        open_drawer(pg)
        _expand_group(pg, loc)
    loc.click()
    return loc


def nav_goto(pg, sel, timeout=15000):
    """يدوس زرار قسم في القائمة بمسار نقر حقيقي: ☰ ← فتح المجموعة ← الزرار."""
    loc = pg.locator(sel).first
    loc.wait_for(state="attached", timeout=timeout)
    if not loc.is_visible():
        open_drawer(pg)
    if not loc.is_visible():
        _expand_group(pg, loc)
    if not loc.is_visible():
        open_drawer(pg)
        _expand_group(pg, loc)
    loc.click()
    return loc


def nav_visible(pg, sel, timeout=15000):
    """يضمن إن زرار معيّن ظاهر (بعد فتح الدرج والمجموعة) وبيرجّع الـlocator."""
    loc = pg.locator(sel).first
    loc.wait_for(state="attached", timeout=timeout)
    if not loc.is_visible():
        open_drawer(pg)
    if not loc.is_visible():
        _expand_group(pg, loc)
    return loc

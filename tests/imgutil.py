# صور اختبار صالحة (PNG حقيقية) بدون أي آثار جانبية؛ الرفع صار يرفض الصور التالفة بعد إزالة بيانات EXIF.
# التنفيذ القانوني الوحيد بعد دمج phase16_imgutil.py هنا (الشريحة C): phase16_imgutil.py صار
# shim رقيقًا يعيد التصدير فقط. الدالتان السابقتان اتحدتا في png_bytes واحدة تحفظ كل صيغ
# الاستدعاء المرصودة في الاختبارات:
#   - png_bytes()                -> PNG مقاس 16×16 (الافتراضي السابق في phase16_imgutil)
#   - png_bytes(32, 32)          -> بالمقاس المطلوب، ولون عشوائي إن لم يُعطَ color
#   - png_bytes([chunk, ...])    -> الصيغة القديمة في imgutil: قائمة مقاطع جاهزة تُدرج
#                                   بين IHDR وIDAT، والصورة 1×1 كما كانت
#   - png_bytes(extra=[...])     -> نفس الشيء بالاسم
#   - png()                      -> base64 لصورة 1×1 كما كانت تمامًا
# الاستثناء الوحيد الذي لا يمكن حفظه معًا: png_bytes() بلا وسائط كانت 1×1 في imgutil
# و16×16 في phase16_imgutil؛ لا يوجد اختبار يتحقق من المقاس (تم التحقق من الشجرة
# الكاملة phase-113)، وكل الاستخدامات بلا وسائط تكتفي بـ PNG صالح. اختير 16×16
# لأنه الافتراضي الأحدث، وبقي png() على 1×1 لأنه الأكثر استخدامًا.
# _chunk هو الاسم الذي تستورده الاختبارات من phase16_imgutil؛ و_ch اسم imgutil القديم.
import os, base64, struct, zlib

__all__ = ["png_bytes", "png", "_chunk", "_ch"]


def _chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


_ch = _chunk


def png_bytes(w=None, h=16, color=None, extra=()):
    """PNG حقيقي RGB. بلا لون محدد يُختار لون عشوائي فتختلف الصور عن بعضها."""
    if isinstance(w, (list, tuple)):
        # الصيغة القديمة: png_bytes([chunk, ...]) — المقاطع الجاهزة هي الوسيط الأول.
        extra, w, h = w, 1, 1
    elif w is None:
        # بلا وسائط: 16×16 (افتراضي phase16_imgutil)؛ extra= وحدها تحفظ صيغة imgutil القديمة 1×1.
        w = h = 1 if extra else 16
    rgb = tuple(color) if color else tuple(os.urandom(3))
    row = b"\x00" + bytes(rgb) * w            # filter type 0 + بكسلات الصف
    return (b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + b"".join(extra) + _chunk(b"IDAT", zlib.compress(row * h)) + _chunk(b"IEND", b""))


def png(): return base64.b64encode(png_bytes(1, 1)).decode()


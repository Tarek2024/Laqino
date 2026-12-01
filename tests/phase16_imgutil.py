# shim رقيق بعد الشريحة C: التنفيذ القانوني كله في imgutil.py؛ هذا الملف يعيد التصدير فقط.
# ليس `from imgutil import *` حرفيًا لأن النجمة لا تصدّر الأسماء التي تبدأ بـ `_`،
# والاختبارات تستورد `_chunk` من هنا مباشرة (test_step1_chat_images.py و
# test_step2_service_requests.py)، فالاستيراد الصريح أدناه هو ما يكافئ إعادة التصدير
# بدقة: نفس الأسماء، نفس السلوك. `png` و`_ch` إضافتان لا تكسران شيئًا (لم يكونا
# موجودين هنا أصلًا).
from imgutil import _ch, _chunk, png, png_bytes

__all__ = ["png_bytes", "png", "_chunk", "_ch"]


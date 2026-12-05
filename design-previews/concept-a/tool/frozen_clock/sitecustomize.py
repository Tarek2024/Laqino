"""ساعة مثبّتة لسيرفر الاختبار (بيتحمّل تلقائيًا من PYTHONPATH).
الـgoldens بتعرض أوقات من السيرفر («قبول 20:57 · استلام 20:57»). الساعة الحقيقية
بتخلّي الصورة تتغيّر كل دقيقة، فهنا time.time() بيبدأ من لحظة ثابتة (LAQINO_FROZEN_NOW،
epoch ثواني) ويزيد 1 ملّي ثانية لكل نداء: الوقت لسه بيمشي للقدّام (مقارنات
«أقدم من» شغّالة) لكن العرض بالدقيقة ثابت طول التشغيل. للاختبار بس، مش للإنتاج."""
import os
import time as _time

_base = os.environ.get("LAQINO_FROZEN_NOW")
if _base:
    _n = [0]
    _start = float(_base)

    def _frozen_time():
        _n[0] += 1
        return _start + _n[0] * 0.001

    _time.time = _frozen_time

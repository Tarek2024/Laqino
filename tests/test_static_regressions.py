import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""حواجز ثابتة لأعطال سابقة: (1) كل مساعد window.fDt/fDt مستخدم له تعريف (حذف الخدمات كسره مرة)، (2) كارت الاسم الإنجليزي للصيدلية مطويّ ولا يسبق قسم الطلبات (زر «قبول الطلب» نزل تحت أول شاشة)، (3) تبويب ناقص إنجليزي مسجّل ومحجوب عن الستاف."""
import re,glob
js={f:open(f,encoding='utf8').read() for f in glob.glob('static/js/*.js')}
allsrc='\n'.join(js.values())+'\n'.join(open(f,encoding='utf8').read() for f in glob.glob('static/*.html'))
for name in ('fDt',):
    used=re.search(r'(?<![\w.$])%s\('%name,allsrc)
    defined=re.search(r'(window\.%s\s*=|function\s+%s\b|(const|let|var)\s+%s\b|[,;{]\s*%s\s*=)'%((name,)*4),allsrc)
    assert not used or defined, name+' مستخدم بلا تعريف'
ph=js['static/js/pharmacy.js']
m=re.search(r"const enCard=`(.*?)`;",ph,re.S); assert m and m.group(1).startswith('<details') and ' open' not in m.group(1).split('>')[0], 'enCard لازم details مطويّ'
i=ph.index("m.innerHTML=(msg?"); line=ph[i:ph.index('\n',i)]
assert line.index("sec('o',")<line.index('enCard'), 'enCard لازم يجي بعد قسم الطلبات'
ad=js['static/js/admin.js']
assert re.search(r"V\.enmissing=",ad) and "enmissing:'" in ad and re.search(r"STAFF_DENY=new Set\([^)]*'enmissing'",ad)
assert re.search(r"V\.errlog=",ad) and "errlog:'" in ad and not re.search(r"STAFF_DENY=new Set\([^)]*'errlog'",ad), 'errlog tab'
assert re.search(r"V\.staffperms=",ad) and re.search(r"STAFF_DENY=new Set\([^)]*'staffperms'",ad) and 'PERMS[k].read' in ad, 'staffperms tab'
print('ALL OK')

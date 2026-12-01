"""Phase 92 (مكيّف على بنية main): تجميع طلبات الحساب حالي/سابق لا يغيّر دورة حياة التوصيل.

المصدر التاريخي: origin/review/account-orders-history-20261111 (test_phase92_account_orders.py)
كان يقرأ static/index.html المضمّن؛ هنا يقرأ static/js/index.js ويستخرج الوحدات الفعلية نفسها
(دالة التصنيف، سطر تقسيم الطلبات، كارت التوصيل، كارت طلبات الصيدلية) ثم يشغّلها في Node.
لا شبكة ولا قاعدة بيانات.
"""
import os as _o, sys as _s, subprocess
from pathlib import Path
_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)

def check(cond, message):
    if not cond:
        raise AssertionError(message)
    print('PASS', message)

source = Path('static/js/index.js').read_text(encoding='utf-8')
STARTERS = ('async function', 'const ', 'let ', 'window.', 'function ')

def extract_stmt(anchor):
    """يقتطع تصريحًا كاملًا يبدأ من anchor وينتهي عند `).join('');` الذي يليه بداية تصريح جديد."""
    i = source.index(anchor)
    pos = i + len(anchor)
    while True:
        j = source.find(").join('');", pos)
        if j < 0:
            raise AssertionError(f'لم أجد نهاية التصريح بعد {anchor!r}')
        rest = source[j + len(").join('');"):].lstrip()
        if rest.startswith(STARTERS):
            return source[i:j + len(").join('');")]
        pos = j + 1

def single_line(prefix):
    found = [l for l in source.splitlines() if l.startswith(prefix)]
    check(len(found) == 1, f'{prefix!r} معرّف مرة واحدة فقط')
    return found[0]

check("api('/delivery/orders')" in source, 'الحساب يستخدم نفس واجهة التوصيل الموحدة')
check('window._mineDeliveryRefresh' in source, 'تحديث كارت الطلب بعد الإنشاء موجود')
check('mine-active-orders' in source and 'mine-fold-archive' in source, 'قسمان منفصلان: الطلبات الجارية والطلبات السابقة')

status_def = single_line('const LIVE=')
past_def = single_line('const isPastDelivery=')
split_line = single_line('const activeOrders=')
check('pastOrders' in split_line and 'isPastDelivery' in split_line, 'سطر تقسيم الطلبات يستخدم دالة التصنيف نفسها')

cards = extract_stmt('const deliveryCards=rows=>')
pord = extract_stmt('const pordCards=')
check(source.count('const deliveryCards=') == 1 and source.count('const pordCards=') == 1, 'لا يوجد تعريف ميت ثانٍ لدوال الكارت (وإلا لكان النجاح كاذبًا)')
check('قيّم المندوب' in cards and 'card od' in cards and '<button' in cards, 'كارت التوصيل المستخرج كامل (يحوي زر التقييم وهيكل الكارت)')
check('async function' not in cards and 'const pordCards=' not in cards, 'الاستخراج لم يتجاوز نهاية التصريح')
check('الصيدلية اعتذرت' in pord and 'ملغي' in pord, 'كارت طلبات الصيدلية المستخرج كامل')

program = """
const esc=x=>String(x==null?'':x), money=x=>String(x==null?'':x), pcls=x=>x;
const PL={completed:'تم التسليم',cancelled:'ملغي',searching:'جاري البحث'};
const STEP={}, ST={completed:'تم التسليم',cancelled:'ملغي',searching:'جاري البحث'};
const sc3=()=>'', shopTrk=()=>'', shopBill=()=>'', cpm=()=>'';
const IC={rcpt:'',moto:'',bag:''};
const empty=()=>'';
const window={};
""" + status_def + "\n" + past_def + "\n" + cards + "\n" + pord + """

const rows=[
 {id:1,status:'searching'},{id:2,status:'assigned'},{id:3,status:'heading_pickup'},
 {id:4,status:'picked_up'},{id:5,status:'heading_customer'},{id:6,status:'arrived'},
 {id:7,status:'awaiting_confirmation'},{id:8,status:'disputed'},
 {id:9,status:'completed'},{id:10,status:'completed',rated:false},{id:11,status:'completed',rated:null},
 {id:12,status:'completed',rated:true},{id:13,status:'cancelled'},{id:14,status:'delivered'}
];
const o=rows;
""" + split_line + """
if(activeOrders.map(x=>x.id).join(',')!=='1,2,3,4,5,6,7,8,14') throw new Error('الطلبات الجارية اختلطت مع السابقة: '+activeOrders.map(x=>x.id));
if(pastOrders.map(x=>x.id).join(',')!=='9,10,11,12,13') throw new Error('الطلبات السابقة غير صحيحة: '+pastOrders.map(x=>x.id));
const all=[...activeOrders,...pastOrders];
if(all.length!==rows.length) throw new Error('طلب ضائع أو مكرر بين القسمين');
const unrated=deliveryCards([{id:10,status:'completed',rated:false}]);
const nullRated=deliveryCards([{id:11,status:'completed',rated:null}]);
const noRatedField=deliveryCards([{id:9,status:'completed'}]);
const rated=deliveryCards([{id:12,status:'completed',rated:true}]);
const cancelled=deliveryCards([{id:13,status:'cancelled'}]);
const isRateButton=html=>html.includes('onclick="rt(') && html.includes('قيّم المندوب</button>');
if(!isRateButton(unrated)) throw new Error('طلب مكتمل غير مقيّم يجب أن يبقى فيه زر تقييم فعلي');
if(!isRateButton(nullRated)) throw new Error('rated=null يجب أن يُعامل كغير مقيّم');
if(!isRateButton(noRatedField)) throw new Error('طلب بلا حقل rated يجب أن يبقى قابلًا للتقييم');
if(isRateButton(rated)) throw new Error('طلب مقيّم لا يعرض زر تقييم ثانيًا');
if(!cancelled.includes('ملغي')) throw new Error('الطلب الملغي فقد حالته');
const po=pordCards([
 {id:21,status:'new',pharmacy:'صيدلية أ',items:[],items_total:0},
 {id:22,status:'rejected',pharmacy:'صيدلية ب',items:[],items_total:0},
 {id:23,status:'cancelled',pharmacy:'صيدلية ج',items:[],items_total:0}
]);
if(!po.includes('بانتظار رد الصيدلية')||!po.includes('الصيدلية اعتذرت')||!po.includes('ملغي')) throw new Error('حالات طلبات الصيدلية فقدت');
if(pordCards([])!=='') throw new Error('قائمة فارغة يجب ألا تُنتج كروتًا');
console.log('PASS تصنيف حالي/سابق صحيح لـ14 حالة بلا فقد أو تكرار');
console.log('PASS rated غائب أو null يُعامل كغير مقيّم، والمقيّم لا يُعرض له زر ثانٍ');
console.log('PASS حالات طلبات الصيدلية الثلاث محفوظة');
"""
run = subprocess.run(['node', '-e', program], capture_output=True, text=True)
if run.returncode:
    raise SystemExit(run.stdout + run.stderr)
print(run.stdout, end='')
print('ALL PASSED')

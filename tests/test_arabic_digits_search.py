import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# الأرقام الهندية في البحث ومطابقة أصناف الروشتة (٠١٢٣٤٥٦٧٨٩ والفارسية ۰۱۲۳۴۵۶۷۸۹):
#   «بنادول ٥٠٠» لازم يتطابق مع «بنادول 500» — نفس اللي كان في gsearch.norm القديم
#   واتشال لما norm بقى norm_ar.
import os, tempfile
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
server.init("01000000000", "AdminPass123")
from core import helpers
import domains.gsearch as gsearch
import rx

F = []
def ok(c, m): F.append(m) if c else (_ for _ in ()).throw(AssertionError(m))

ok(helpers.norm_ar("بنادول ٥٠٠") == "بنادول 500", "norm_ar بيحوّل الأرقام الهندية (got %r)" % helpers.norm_ar("بنادول ٥٠٠"))
ok(helpers.norm_ar("بنادول ۵۰۰") == "بنادول 500", "norm_ar بيحوّل الفارسية (got %r)" % helpers.norm_ar("بنادول ۵۰۰"))
ok(gsearch.norm("بنادول ٥٠٠") == gsearch.norm("بنادول 500"), "gsearch.norm متطابق للاتيني والهندي")
ok(helpers.norm_search("بنادول ٥٠٠") == helpers.norm_search("بنادول 500"), "norm_search (اللي /api/search بيستخدمه) متطابق")
ok(helpers.split_query("بنادول ٥٠٠")[0] == helpers.split_query("بنادول 500")[0], "تقطيع استعلام /api/search متطابق")
ok(helpers.norm_ar("٥٠٠") == "500" and helpers.norm_ar("۱۲۳۴") == "1234", "أرقام لوحدها بتتحول")
ok(rx._norm_item("بنادول ٥٠٠") == rx._norm_item("بنادول 500"), "_norm_item متطابق للاتيني والهندي")
ok(rx._norm_item("أوجمنتين ۱۲۳") == rx._norm_item("اوجمنتين 123"), "_norm_item: فارسي + تطبيع عربي")
print("PASS test_arabic_digits_search.py")

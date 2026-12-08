import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قاعدة قديمة بلا جدول rx_completed: الاكتمال بيتقرأ من rx_claims بحالة completed (بدل fail-open)."""
import sqlite3
import rx

c = sqlite3.connect(":memory:"); c.row_factory = sqlite3.Row
c.execute("CREATE TABLE rx_claims(id INTEGER PRIMARY KEY, prescription_id INTEGER, provider_id INTEGER, claimed_at INTEGER, expires_at INTEGER, released_at INTEGER, status TEXT)")
ok = lambda n, cond: print(("PASS " if cond else "FAIL ") + n) or (cond or sys.exit(1))

ok("جدول rx_completed مش موجود في القاعدة", not c.execute("SELECT 1 FROM sqlite_master WHERE name='rx_completed'").fetchone())
ok("روشتة بلا حجز completed = مش مكتملة (مش fail-open)", rx.is_completed(c, 7) is False)
c.execute("INSERT INTO rx_claims(prescription_id,provider_id,claimed_at,expires_at,status) VALUES(7,20,0,0,'active')")
ok("حجز active = مش مكتملة", rx.is_completed(c, 7) is False)
c.execute("UPDATE rx_claims SET status='completed' WHERE prescription_id=7")
ok("حجز completed = مكتملة", rx.is_completed(c, 7) is True)
ok("روشتة تانية مش متأثرة", rx.is_completed(c, 8) is False)
ok("mark_completed على قاعدة بلا الجدول ما بترميش", rx.mark_completed(c, 9, 20) is False)
print("ALL PASSED")

"""إثبات بالتنفيذ: خانة بحث المنيو ما تفقدش التركيز/القيمة لما شريط الأقسام يتحدّث.
(مراجعة تالتة 7:36م: host.innerHTML كان بيعيد بناء الخانة مع كل تغيير في حالة
«فيه صنف من غير قسم»، فالتركيز بيضيع والكيبورد بيتقفل.)
"""
import json, os, sqlite3, sys, tempfile, threading, time
from http.server import ThreadingHTTPServer
from pathlib import Path
from urllib.request import urlopen, Request
from playwright.sync_api import sync_playwright, expect

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
with tempfile.TemporaryDirectory() as tmp:
    os.environ.update(LAQINO_DB=tmp+'/db', LAQINO_UPLOADS=tmp+'/up', LAQINO_WA_VERIFY='0')
    os.mkdir(tmp+'/up')
    import server
    server.init('01000000000', 'AdminPass123')
    with sqlite3.connect(tmp+'/db') as c:
        t = int(time.time())
        s = 91
        c.execute("INSERT INTO shops(id,owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) SELECT ?,id,1,?,?,?,?,3,'approved',1,?,? FROM users WHERE role='admin'", (s,'محل اختبار 91','محل اختبار 91','عنوان الاختبار','01000000000',t,t))
        cat = c.execute("INSERT INTO shop_categories(shop_id,name_ar,created_at,updated_at) VALUES(?,?,?,?)",(s,'القسم التجريبي',t,t)).lastrowid
        for n in range(41):
            category = None if n == 0 else cat
            c.execute("INSERT INTO shop_items(id,shop_id,name_ar,price,sort,created_at,updated_at,category_id) VALUES(?,?,?,10,?,?,?,?)",(100*s+n,s,('صنف بدون قسم' if category is None else f'صنف اختبار {n}'),n,t,t,category))
        c.execute("INSERT OR REPLACE INTO settings VALUES ('shops_enabled','1')")
    with ThreadingHTTPServer(('127.0.0.1',0),server.H) as srv:
        srv.daemon_threads = True
        th=threading.Thread(target=srv.serve_forever); th.start()
        try:
            base=f'http://127.0.0.1:{srv.server_port}'
            with sync_playwright() as p:
                with p.chromium.launch(executable_path=os.environ.get('CHROME','/usr/bin/google-chrome'),args=['--no-sandbox']) as browser:
                    ctx=browser.new_context(viewport={'width':430,'height':932},service_workers='block')
                    ctx.add_init_script("localStorage.setItem('rg','3')")
                    page=ctx.new_page(); page.goto(f'{base}/shops.html#s91'); page.reload()
                    expect(page.locator('.gi')).to_have_count(40,timeout=10000)
                    box=page.locator('#menu-search')
                    box.click(); box.type('صنف اختبار', delay=20)
                    # نداء بحث بيغيّر مجموعة الأصناف (ومعاه حالة «فيه صنف من غير قسم»)
                    page.wait_for_timeout(1200)
                    active=page.evaluate("()=>document.activeElement && document.activeElement.id")
                    val=box.input_value()
                    print('active element:', active, '| value:', repr(val))
                    assert active=='menu-search', 'التركيز ضاع من خانة البحث بعد تحديث الشريط'
                    assert val=='صنف اختبار', 'قيمة البحث اتغيرت'
                    print('PASS search box keeps focus and value while the category strip updates')
        finally:
            srv.shutdown(); th.join()

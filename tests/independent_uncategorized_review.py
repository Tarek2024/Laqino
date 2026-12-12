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
        for s in (91,92):
            c.execute("INSERT INTO shops(id,owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) SELECT ?,id,1,?,?,?,?,3,'approved',1,?,? FROM users WHERE role='admin'", (s,f'محل اختبار {s}',f'محل اختبار {s}','عنوان الاختبار','01000000000',t,t))
            cat = c.execute("INSERT INTO shop_categories(shop_id,name_ar,created_at,updated_at) VALUES(?,?,?,?)",(s,'القسم التجريبي',t,t)).lastrowid
            for n in range(41):
                category = None if n == (0 if s == 91 else 40) else cat
                c.execute("INSERT INTO shop_items(id,shop_id,name_ar,price,sort,created_at,updated_at,category_id) VALUES(?,?,?,10,?,?,?,?)",(100*s+n,s,('صنف بدون قسم' if category is None else f'صنف اختبار {n}'),n,t,t,category))
        c.execute("INSERT OR REPLACE INTO settings VALUES ('shops_enabled','1')")
    with ThreadingHTTPServer(('127.0.0.1',0),server.H) as srv:
        srv.daemon_threads = True
        thread=threading.Thread(target=srv.serve_forever); thread.start()
        try:
            base=f'http://127.0.0.1:{srv.server_port}'
            with sync_playwright() as p:
                with p.chromium.launch(executable_path=os.environ.get('CHROME','/usr/bin/google-chrome'),args=['--no-sandbox']) as browser:
                    ctx=browser.new_context(viewport={'width':430,'height':932},service_workers='block')
                    ctx.add_init_script("localStorage.setItem('rg','3')")
                    page=ctx.new_page(); errors=[]; failures=[]
                    page.on('pageerror',lambda error: errors.append(str(error)))
                    for s in (91,92):
                        def api_page(offset):
                            req=Request(f'{base}/api/shops/{s}/menu?limit=40&offset={offset}',headers={'X-Region-Id':'3'})
                            with urlopen(req,timeout=10) as r: return json.load(r)
                        first,second=api_page(0),api_page(40)
                        assert first['total_items']==41 and len(first['items'])==40 and len(second['items'])==1
                        assert sum(x['category_id'] is None for x in first['items'])==(1 if s==91 else 0)
                        assert (second['items'][0]['category_id'] is None)==(s==92)
                        page.goto(f'{base}/shops.html#s{s}'); page.reload()
                        chip=page.locator('button[data-category="-1"]'); row=page.locator(f'#it{100*s+(0 if s==91 else 40)}')
                        expect(page.locator('.gi')).to_have_count(40,timeout=10000)
                        if s==92:
                            with page.expect_response(lambda r:'/menu?' in r.url and 'offset=40' in r.url): page.locator('#menu-more').click()
                        expect(row).to_be_visible(timeout=5000)
                        if chip.count()==0:
                            if os.environ.get('QA_SHOTS'): page.screenshot(path=os.environ['QA_SHOTS']+'/menu-page2-missing-filter.png')
                            failures.append('Page 2 loaded: uncategorized row visible in All, but uncategorized filter missing')
                            continue
                        with page.expect_response(lambda r:'/menu?' in r.url) as request: chip.click()
                        assert 'category_id=' not in request.value.url
                        expect(page.locator('.gi')).to_have_count(1)
                        expect(row).to_be_visible()
                        if os.environ.get('QA_SHOTS'): page.screenshot(path=os.environ['QA_SHOTS']+'/menu-page1-filter-ok.png')
                        print('PASS first-page NULL appears in All and after clicking Uncategorized')
                    # ── حالة المراجعة التالتة (7:46م): الزرار لازم يفضل ظاهر جوّه قسم،
                    # وده المسار اللي المالك اشتكى منه: «بدون قسم» كان بيختفي أول دوسة قسم.
                    page.goto(f'{base}/shops.html#s91'); page.reload()
                    expect(page.locator('.gi')).to_have_count(40,timeout=10000)
                    chip=page.locator('button[data-category="-1"]'); row=page.locator('#it9100')
                    assert chip.count()==1, 'زرار «بدون قسم» مش موجود في «الكل»'
                    cat_chip=page.locator('button[data-category]:not([data-category="0"]):not([data-category="-1"])').first
                    with page.expect_response(lambda r:'/menu?' in r.url and 'category_id=' in r.url) as req:
                        cat_chip.click()
                    assert 'category_id=' in req.value.url
                    expect(page.locator('#it9120')).to_be_visible(timeout=5000)
                    if chip.count()!=1:
                        failures.append('جوّه القسم: زرار «بدون قسم» اختفى (العميل بيتقفل عليه)')
                    else:
                        with page.expect_response(lambda r:'/menu?' in r.url) as r2:
                            chip.click()
                        assert 'category_id=' not in r2.value.url
                        expect(page.locator('.gi')).to_have_count(1)
                        expect(row).to_be_visible(timeout=5000)
                        print('PASS inside a category the Uncategorized chip stays and brings the item back')
                    assert not errors,errors
                    for reason in failures: print('FAIL',reason)
                    assert not failures,failures
        finally:
            srv.shutdown(); thread.join()

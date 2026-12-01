import sys,sqlite3,os,json
sys.path.insert(0,"/tmp/mig");from lib import *
db,up="/tmp/mig/base.db","/tmp/mig/base_up";os.makedirs(up,exist_ok=True)
p,b=start("/tmp/T_base",db,up)
for i,(ph,n) in enumerate([("01011110001","عميل ١"),("01011110002","صيدلية الأمل"),("01011110003","مندوب"),("01011110004","محل الورد")]):
    print(get(b,"/api/register",data={"phone":ph,"name":n,"password":"password%d"%i})[0])
p.terminate();p.wait(10)
c=sqlite3.connect(db)
for (t,) in c.execute("select name from sqlite_master where type='table' and name not like 'sqlite_%' order by 1"):
    print(t,c.execute("select count(*) from "+t).fetchone()[0],end=" | ")

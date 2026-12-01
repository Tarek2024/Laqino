import sys,sqlite3,os,shutil,hashlib,json
sys.path.insert(0,"/tmp/mig");from lib import *
shutil.rmtree("/tmp/mig/copy_up",ignore_errors=True);shutil.copytree("/tmp/mig/base_up","/tmp/mig/copy_up")
shutil.copy("/tmp/mig/base.db","/tmp/mig/copy.db")
def tabs(db):
    c=sqlite3.connect(db);r={}
    for (t,) in c.execute("select name from sqlite_master where type='table' and name not like 'sqlite_%' order by 1"):
        r[t]=(c.execute("select count(*) from "+t).fetchone()[0],hashlib.sha256(repr(sorted(map(repr,c.execute("select * from "+t)))).encode()).hexdigest()[:12])
    return r,[x[0] for x in c.execute("select name from sqlite_master where type='index' order by 1")]
def fsum(d): return {os.path.relpath(os.path.join(a,f),d):hashlib.sha256(open(os.path.join(a,f),'rb').read()).hexdigest()[:12] for a,_,fs in os.walk(d) for f in fs}
before,bi=tabs("/tmp/mig/copy.db");fb=fsum("/tmp/mig/copy_up")
p,b=start("/tmp/laqino-audit/repo/Laqino-Latest","/tmp/mig/copy.db","/tmp/mig/copy_up")
out={}
for i,(ph,pw) in enumerate([("01011110001","password0"),("01011110002","password1"),("01011110003","password2"),("01011110004","password3")]):
    s,body=get(b,"/api/login",data={"phone":ph,"password":pw});out["login "+ph]=s
    if i==0: tok=json.loads(body)["token"]
s,body=get(b,"/api/login",data={"phone":"01000000000","password":"Str0ng-Release-Pass-9"});at=json.loads(body)["token"]
for path,t in [("/api/me",tok),("/api/notifications/count",tok),("/api/my/applications",tok),("/api/features",None),("/api/admin/overview",at),("/api/admin/users",at),("/healthz",None),("/api/regions",None)]:
    out[path]=get(b,path,t)[0]
p.terminate();p.wait(10)
after,ai=tabs("/tmp/mig/copy.db");fa=fsum("/tmp/mig/copy_up")
print("endpoints:",out)
diff=[(t,before[t],after.get(t)) for t in before if before[t]!=after.get(t)]
print("tables missing after:",[t for t in before if t not in after]);print("new tables:",[t for t in after if t not in before])
print("tables whose rows differ (count,hash) [expected: sessions/audit/settings only]:");[print(" ",d) for d in diff]
print("users rows before/after:",before["users"][0],after["users"][0])
print("indexes dropped:",[i for i in bi if i not in ai]," added:",[i for i in ai if i not in bi])
print("upload files before/after:",len(fb),len(fa),"changed:",[k for k in fb if fb[k]!=fa.get(k)])
c=sqlite3.connect("/tmp/mig/copy.db");print("phone_verifications columns:",[r[1] for r in c.execute("pragma table_info(phone_verifications)")])
c2=sqlite3.connect("/tmp/mig/base.db");print("original base.db untouched cols:",[r[1] for r in c2.execute("pragma table_info(phone_verifications)")], "integrity:",c.execute("pragma integrity_check").fetchone()[0])

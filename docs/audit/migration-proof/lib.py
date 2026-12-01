import os,sys,json,socket,subprocess,time,urllib.request,urllib.error
def free_port():
    s=socket.socket();s.bind(("127.0.0.1",0));p=s.getsockname()[1];s.close();return p
def start(tree,db,up,extra=None):
    port=free_port()
    env={**{k:v for k,v in os.environ.items() if not k.startswith("LAQINO_")},"LAQINO_WA_VERIFY":"0","LAQINO_DB":db,"LAQINO_UPLOADS":up,"LAQINO_ADMIN_PHONE":"01000000000","LAQINO_ADMIN_PASSWORD":"Str0ng-Release-Pass-9","HOST":"127.0.0.1","PORT":str(port),"PYTHONDONTWRITEBYTECODE":"1",**(extra or {})}
    p=subprocess.Popen([sys.executable,"server.py"],cwd=tree,env=env,stdout=open("/tmp/mig/srv_%d.log"%port,"w"),stderr=subprocess.STDOUT)
    base="http://127.0.0.1:%d"%port
    for _ in range(150):
        try:
            if urllib.request.urlopen(base+"/healthz",timeout=1).status==200:return p,base
        except Exception:time.sleep(.1)
    raise SystemExit("server did not start, see log")
def get(base,path,tok=None,data=None):
    r=urllib.request.Request(base+path,json.dumps(data).encode() if data is not None else None,{"Content-Type":"application/json",**({"Authorization":"Bearer "+tok} if tok else {})})
    try:x=urllib.request.urlopen(r,timeout=15);return x.status,x.read()
    except urllib.error.HTTPError as e:return e.code,e.read()

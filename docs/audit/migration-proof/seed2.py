import sqlite3,os,hashlib
db="/tmp/mig/base.db";up="/tmp/mig/base_up";c=sqlite3.connect(db);c.row_factory=sqlite3.Row
os.makedirs(up+"/rx",exist_ok=True)
for i in range(3):
    open(up+"/rx/img%d.jpg"%i,"wb").write(os.urandom(2000+i))
def fill(t,n=3):
    cols=c.execute("pragma table_info(%s)"%t).fetchall()
    ok=0
    for k in range(1,n+1):
        vals={}
        for col in cols:
            nm,ty=col["name"],(col["type"] or "").upper()
            if col["pk"] and "INT" in ty: continue
            if col["dflt_value"] is not None and not col["notnull"]: continue
            if col["notnull"] and col["dflt_value"] is not None: continue
            if not col["notnull"]: 
                if nm.endswith("_id") or nm in("user_id","owner_id"): vals[nm]=2
                continue
            if nm.endswith("_id") or nm in("uid","user","owner"): vals[nm]=2
            elif "INT" in ty or "REAL" in ty or "NUM" in ty: vals[nm]=k
            elif nm in("file","path","filename","name_on_disk"): vals[nm]="rx/img%d.jpg"%(k-1)
            else: vals[nm]="%s-%d"%(nm,k)
        try:
            c.execute("insert into %s(%s) values(%s)"%(t,",".join(vals),",".join("?"*len(vals))),list(vals.values()));ok+=1
        except Exception as e: err=str(e)
    return ok,(err if ok==0 else "")
res={}
for t in ["providers","shops","shop_items","delivery_orders","prescriptions","rx_images","notifications","chat_threads","chat_messages","listings","couriers","wallet_entries","product_orders","files","doctors","labs","service_providers","rx_offers","product_offers","ratings","medicine_inquiries","inquiry_responses","fcm_tokens","sessions"]:
    try: res[t]=fill(t)
    except Exception as e: res[t]=(0,str(e))
c.commit()
for t,v in res.items(): print(t,v)

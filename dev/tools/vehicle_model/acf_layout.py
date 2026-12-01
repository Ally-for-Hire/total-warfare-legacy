import sys,glob,os,collections,pickle,json,hashlib,numpy as np
sys.path.insert(0,'/home/claude/dupes'); import ad2, analyze as A
def V(x):
    if isinstance(x,tuple): return np.array(x[1:],float)
    if isinstance(x,dict): return np.array(x['v'],float)
    return np.array(x,float)
def scan(name,d,src):
    E=d['Entities']
    ents=[]
    for k,e in E.items():
        po=e.get('PhysicsObjects')
        if not po: continue
        p0=list(po.values())[0]
        u=dict(e.get('ACF_UserData') or {})
        for kk in('CrewTypeID','Caliber','Engine','Gearbox','Weapon','EntType','Id','ID'):
            if kk not in u and kk in e: u[kk]=e[kk]
        try: ents.append((e.get('Class'),V(p0['Pos']),V(p0['Angle']),u,e))
        except Exception: pass
    if not ents: return None
    cls=collections.Counter(c for c,*_ in ents)
    def calof(u):
        w=u.get('Weapon')
        if isinstance(w,dict) and isinstance(w.get('Data'),dict) and w['Data'].get('Caliber'): return float(w['Data']['Caliber'])
        try: return float(u.get('Caliber') or 0)
        except Exception: return 0.0
    def tid(x): return str(x.get('Type') if isinstance(x,dict) else x).split('.')[-1]
    guns=[(calof(u),p,a,u) for c,p,a,u,e in ents if c=='acf_gun']
    if not guns or not cls.get('acf_engine'): return None
    guns.sort(key=lambda g:-g[0]); cal,gp,ga,gu=guns[0]
    R=A.rot(*ga); fwd=R[:,0].copy(); fwd[2]=0
    if np.linalg.norm(fwd)<0.3: return None
    fwd/=np.linalg.norm(fwd); up=np.array([0,0,1.]); left=np.cross(up,fwd)
    B=np.stack([fwd,left,up])
    # hull frame: when a baseplate exists use its axes, sign-matched to the gun
    bp=[x for x in ents if x[0]=='acf_baseplate']
    if bp:
        Rb=A.rot(*bp[0][2]); f2=Rb[:,0].copy(); f2[2]=0
        if np.linalg.norm(f2)>0.5: f2/=np.linalg.norm(f2); B=np.stack([f2,np.cross(up,f2),up]); r_gunalign=float(f2@fwd)
    P=np.array([B@p for c,p,a,u,e in ents])
    phys=np.array([c in('prop_physics','primitive_shape','acf_armor','acf_baseplate','gmod_wire_expression2','acf_engine','acf_gearbox','acf_crew','acf_ammo','acf_fueltank','acf_turret') for c,*_ in ents])
    Q=P[phys] if phys.sum()>4 else P
    lo,hi=np.percentile(Q,2,axis=0),np.percentile(Q,98,axis=0); ext=hi-lo
    if ext.min()<=1: return None
    nrm=lambda p:((B@p)-lo)/ext
    def grp(c): return [(nrm(p),u) for cc,p,a,u,e in ents if cc==c]
    r={'name':name,'src':src,'n_ent':len(E),'L_m':ext[0]*0.0254,'W_m':ext[1]*0.0254,'H_m':ext[2]*0.0254,'calibre':cal,'gun':tid(gu.get('Weapon') or gu.get('EntType')),
       'guns':sorted([round(g[0]) for g in guns],reverse=True)[:6],'baseplate':bool(bp),
       'volumetric':bool(cls.get('acf_armor') or cls.get('primitive_shape',0)>10 and bp)}
    for c,key in(('acf_crew','crew'),('acf_engine','engine'),('acf_ammo','ammo'),('acf_gearbox','gearbox'),('acf_fueltank','fuel'),('acf_turret','turret'),('acf_autoloader','autoloader')):
        g=grp(c); r['n_'+key]=len(g)
        if g:
            a=np.array([x[0] for x in g]); r[key+'_x']=float(a[:,0].mean()); r[key+'_z']=float(a[:,2].mean()); r[key+'_xs']=[round(float(v),2) for v in sorted(a[:,0])]
            r[key+'_yspread']=float(np.ptp(a[:,1]))
    r['gun_x']=float(nrm(gp)[0]); r['gun_z']=float(nrm(gp)[2])
    crew=grp('acf_crew'); r['crew_types']=sorted(str(u.get('CrewTypeID')) for _,u in crew)
    dr=[p for p,u in crew if str(u.get('CrewTypeID'))=='Driver']
    if dr: r['driver_x']=float(dr[0][0])
    r['engines']=sorted(tid(u.get('Engine')) for _,u in grp('acf_engine'))
    r['gearboxes']=sorted(tid(u.get('Gearbox')) for _,u in grp('acf_gearbox'))
    r['gun_align']=float(B[0]@fwd)
    r['n_wheel']=sum(1 for c,p,a,u,e in ents if c in('prop_physics','primitive_shape') and ('wheel' in str(e.get('Model','')).lower() or 'fdisc' in str(e.get('Model','')).lower() or 'tire' in str(e.get('Model','')).lower() or (e.get('primitive_type') or (e.get('DT') or {}).get('_primitive_type') if False else False)))
    r['tracks']=cls.get('sent_tanktracks_auto',0)+cls.get('sent_tanktracks_legacy',0)
    r['p2m']=cls.get('sent_prop2mesh',0); r['props']=cls.get('prop_physics',0); r['prims']=cls.get('primitive_shape',0)
    sig=(len(E),tuple(sorted(cls.items())),round(ext[0]),round(ext[1]))
    r['sig']=hashlib.md5(repr(sig).encode()).hexdigest()[:10]
    return r
if __name__=='__main__':
    rows=[]
    srcs=[]
    for f in sorted(glob.glob('/mnt/user-data/uploads/ACF3/**/*.txt',recursive=True)): srcs.append(('ally_acf3',f))
    for f in sorted(glob.glob('/mnt/user-data/uploads/ACF3 Volumetric/**/*.txt',recursive=True)): srcs.append(('ally_volumetric',f))
    for src,f in srcs:
        try: d=ad2.load(f)
        except Exception as e: print('ERR',f,str(e)[:60]); continue
        rel=f.split('/uploads/')[1]
        try: r=scan(rel,d,src)
        except Exception as e: print('SCANERR',rel,repr(e)[:80]); continue
        if r: r['mtime']=os.path.getmtime(f); rows.append(r)
        else: print('not a vehicle:',rel)
    pub=pickle.load(open('/home/claude/pubd/all.pkl','rb'))
    for n,d in pub.items():
        try: r=scan('public/'+n,d,'acf_public')
        except Exception as e: print('SCANERR',n,repr(e)[:80]); continue
        if r: r['mtime']=0; rows.append(r)
        else: print('not a vehicle:',n)
    json.dump(rows,open('/home/claude/vg/data/acf_raw.json','w'))
    print(len(rows))
    for r in rows: print('%-70s L%.1f W%.1f H%.1f cal%3d crew%d eng%d ammo%d gb%d tur%d al%d bp%d  cx%.2f ex%.2f ax%.2f gx%.2f %s'%(r['name'][-70:],r['L_m'],r['W_m'],r['H_m'],r['calibre'],r['n_crew'],r['n_engine'],r['n_ammo'],r['n_gearbox'],r['n_turret'],r['n_autoloader'],r['baseplate'],r.get('crew_x',-1),r.get('engine_x',-1),r.get('ammo_x',-1),r['gun_x'],r['sig']))

import json,sys,re,os
import numpy as np
sys.path.insert(0,os.path.dirname(__file__)); import s3o
S='/home/claude/vg/src/s44/objects3d/'
UPM=8.5   # model units per metre (checked on 10 vehicles, spread about +-8%)
NH,NT=8,5
IGN=re.compile(r'flare|dust|exhaust|_fx|seat|marker|brake|tow_|load_|aaref|tent|spare|tools')
def pts(p,n=4000,rng=np.random.default_rng(1)):
    v=p['v']
    if len(v)==0: return v
    if p['prim']==0 and len(p['idx'])>=3:
        t=p['idx'][:len(p['idx'])//3*3].reshape(-1,3); t=t[(t<len(v)).all(1)]
        if len(t):
            a,b,c=v[t[:,0]],v[t[:,1]],v[t[:,2]]
            ar=np.linalg.norm(np.cross(b-a,c-a),axis=1)+1e-9
            i=rng.choice(len(t),n,p=ar/ar.sum()); r1=np.sqrt(rng.random(n)); r2=rng.random(n)
            return np.vstack([v,(1-r1)[:,None]*a[i]+(r1*(1-r2))[:,None]*b[i]+(r1*r2)[:,None]*c[i]])
    return v
def stations(P,z0,z1,n,gy):
    out=[]
    e=np.linspace(z0,z1,n+1)
    for i in range(n):
        m=(P[:,2]>=e[i]-1e-6)&(P[:,2]<=e[i+1]+1e-6)
        q=P[m]
        if len(q)<3: out.append([np.nan]*4); continue
        yb,yt=np.percentile(q[:,1],1),np.percentile(q[:,1],99)
        hw=np.percentile(np.abs(q[:,0]),99)
        top=q[q[:,1]>yt-0.15*(yt-yb)-1e-6]
        hwt=np.percentile(np.abs(top[:,0]),95)
        out.append([yb-gy,yt-gy,hw,hwt])
    a=np.array(out)
    for c in range(4):                      # fill empty stations from neighbours
        col=a[:,c]; ok=~np.isnan(col)
        if ok.any(): a[:,c]=np.interp(np.arange(n),np.arange(n)[ok],col[ok])
    return a
def extract(path):
    m=s3o.load(path); P=m['pieces']
    name=[p['name'].lower() for p in P]
    def desc(i):
        r=[];st=[i]
        while st:
            j=st.pop(); r.append(j); st+= [k for k,p in enumerate(P) if p['parent']==j]
        return r
    geo=[i for i,p in enumerate(P) if len(p['v'])>=3 and not IGN.search(name[i])]
    if not geo: return None
    # main turret: piece 'turret' (or turret_1 when 'turret' absent) ; casemate when it carries no mesh
    ti=[i for i,n in enumerate(name) if n=='turret']
    tur=[];gun=[];turretless=True
    if ti:
        d=desc(ti[0])
        gun=[i for i in d if re.fullmatch(r'sleeve\d?|barrel\d?|gun',name[i]) and i in geo]
        sub=set()
        for i in d:
            if re.match(r'aa_|mg|coax|turret_|sleeve_|barrel_|antenna|.*lights|crane|actuator|hook',name[i]): sub|=set(desc(i))
        tur=[i for i in d if i in geo and i not in gun and i not in sub and not re.search(r'wheel|track',name[i])]
        turretless=len(tur)==0
        if not turretless:
            T=np.vstack([P[i]['v'] for i in tur]); Hh=np.vstack([P[i]['v'] for i in geo if name[i] in('base','super')])
            if np.ptp(T[:,2])<0.2*np.ptp(Hh[:,2]) or np.ptp(T[:,0])<0.2*np.ptp(Hh[:,2]): turretless=True; tur=[]
    wheels=[i for i in geo if re.search(r'wheel|roller|bogie',name[i]) and i not in tur]
    tracks=[i for i in geo if name[i].startswith('track')]
    hullp=[i for i in geo if name[i] in('base','super')]
    allp=np.vstack([P[i]['v'] for i in geo]); gy=allp[:,1].min()
    H=np.vstack([pts(P[i]) for i in hullp])
    z0,z1=np.percentile(H[:,2],0.5),np.percentile(H[:,2],99.5); L=z1-z0
    f={'L_m':L/UPM}
    hs=stations(H,z0,z1,NH,gy)/L
    for i in range(NH):
        for c,k in enumerate(('yb','yt','hw','hwt')): f['h%d_%s'%(i,k)]=hs[i,c]
    for nm,(a,b) in(('nose',(z1-0.05*L,z1)),('tail',(z0,z0+0.05*L))):
        e=stations(H,a,b,1,gy)/L
        f[nm+'_yb'],f[nm+'_yt'],f[nm+'_hw']=e[0,0],e[0,1],e[0,2]
    f['hull_w']=2*np.percentile(np.abs(H[:,0]),99)/L
    f['hull_top']=np.percentile(H[:,1],99.5)-gy; f['hull_top']/=L
    f['total_h']=(allp[:,1].max()-gy)/L if False else None
    # running gear
    f['tracked']=1.0 if tracks else 0.0
    if wheels:
        W=[(P[i]['v'][:,2].mean(),np.ptp(P[i]['v'][:,1])/2,P[i]['v'][:,1].min(),np.abs(P[i]['v'][:,0]).max()) for i in wheels]
        W=np.array(W); low=W[:,2].min(); rmax=W[:,1].max()
        g=W[W[:,2]<low+0.35*rmax]
        zs=np.sort(g[:,0]); n=1+int((np.diff(zs)>0.5*np.median(g[:,1])).sum()) if len(zs)>1 else 1
        f.update(n_wheel=float(n),wheel_r=float(np.median(g[:,1]))/L,wheel_z0=(zs.min()-z0)/L,wheel_z1=(zs.max()-z0)/L,gear_w=2*W[:,3].max()/L)
    else:
        f.update(n_wheel=0.0,wheel_r=np.nan,wheel_z0=np.nan,wheel_z1=np.nan,gear_w=np.nan)
    if tracks:
        T=np.vstack([P[i]['v'] for i in tracks]); f['gear_w']=max(f['gear_w'] if f['gear_w']==f['gear_w'] else 0,2*np.abs(T[:,0]).max()/L)
        f['gear_in']=2*np.percentile(np.abs(T[:,0]),3)/L
        f['track_h']=(T[:,1].max()-gy)/L; f['track_z0']=(T[:,2].min()-z0)/L; f['track_z1']=(T[:,2].max()-z0)/L
    else:
        f['track_h']=f['track_z0']=f['track_z1']=np.nan
        f['gear_in']=2*min(np.percentile(np.abs(P[i]['v'][:,0]),3) for i in wheels)/L if wheels else np.nan
    # turret
    f['turret']=0.0 if turretless else 1.0
    if tur:
        T=np.vstack([pts(P[i]) for i in tur])
        a0,a1=np.percentile(T[:,2],1),np.percentile(T[:,2],99)
        tl=a1-a0
        ts=stations(T,a0,a1,NT,gy)/L
        f.update(t_len=tl/L,t_ctr=((a0+a1)/2-z0)/L,t_base=(np.percentile(T[:,1],1)-gy)/L,t_top=(np.percentile(T[:,1],99)-gy)/L,t_w=2*np.percentile(np.abs(T[:,0]),99)/L)
        for i in range(NT):
            f['t%d_yt'%i]=ts[i,1]; f['t%d_hw'%i]=ts[i,2]
    if gun:
        Gp=np.vstack([P[i]['v'] for i in gun])
        f['gun_tip']=(Gp[:,2].max()-z0)/L      # 1.0 = hull nose, >1 = overhang
        f['gun_y']=(np.median(Gp[:,1])-gy)/L
        f['gun_x']=np.median(Gp[:,0])/L
        b=[i for i in gun if name[i].startswith('barrel')]
        if b: f['gun_d']=np.ptp(P[b[0]]['v'][:,0])/L
        f['gun_root']=(Gp[:,2].min()-z0)/L
    f['overall_h']=(np.percentile(allp[:,1],99.8)-gy)/L
    del f['total_h']
    return f
def cat(ch,f):
    s=set(ch)
    if 'HalfTrack' in s: return 'halftrack'
    if s&{'ArmouredCar','HeavyArmouredCar','ArmouredCarAA','ScoutCar'} and not f.get('tracked'): return 'armoured_car'
    if s&{'AssaultGun','TankDestroyer','SPArty'}:
        return 'spg_casemate' if not f.get('turret') else 'spg_turreted'
    if not f.get('turret'): return 'spg_casemate'
    if 'HeavyTank' in s: return 'heavy_tank'
    if 'MediumTank' in s: return 'medium_tank'
    if 'Tankette' in s: return 'tankette'
    if 'LightTank' in s: return 'light_tank'
    return 'spg_turreted' if f.get('turret') and f.get('tracked') and not s&{'Vehicle'} and f.get('n_wheel',0)<=5 and False else 'halftrack'
if __name__=='__main__':
    U=json.load(open('/home/claude/vg/data/units.json')); M=json.load(open('/home/claude/vg/data/modelfiles.json'))
    rows=[]
    for k,fs in sorted(M.items()):
        u=U[k]; path=S+[x for x in fs if x.lower().endswith('.s3o')][0]
        try: f=extract(path)
        except Exception as e: print('FAIL',k,repr(e)); continue
        if f is None: print('EMPTY',k); continue
        cp=u.get('customparams') or {}; ar=cp.get('armour') or {}
        for part in('base','turret'):
            for face in('front','side','rear','top'):
                a=(ar.get(part) or {}).get(face) or {}
                f['a_%s_%s'%(part,face)]=a.get('thickness'); 
                if face!='top': f['s_%s_%s'%(part,face)]=a.get('slope',0) if a else None
        CAL={20,25,37,40,45,47,50,57,65,70,75,76,85,88,90,95,100,105,120,122,150,152}
        cal=[]
        for w in (u.get('weapons') or []):
            if not isinstance(w,dict): continue
            for x in re.findall(r'(\d+)mm',w.get('name','')):
                c=[int(x[-n:]) for n in (3,2) if len(x)>=n and int(x[-n:]) in CAL]
                if c: cal.append(c[0])
        f['calibre']=max(cal) if cal else None
        f['mass_t']=(u.get('maxdamage') or 0)/100.0
        f['kmh']=cp.get('maxvelocitykmh'); f['track_w_def']=u.get('trackwidth')
        f['open_top']=1.0 if 'OpenTopped' in u.get('_chain',[]) else 0.0
        ch=u.get('_chain',[])
        if not ar or f['mass_t']<2 or k.endswith('base') or 'EngineerVehicle' in ch or k in('itaas37','rusbt7_wheeled'): print('skip',k); continue
        rows.append(dict(id=k,name=u.get('name'),side=u['_side'],chain=u.get('_chain'),cat=cat(u.get('_chain',[]),f),**{a:(None if isinstance(b,float) and b!=b else b) for a,b in f.items()}))
    json.dump(rows,open('/home/claude/vg/data/real.json','w'))
    import collections
    print(len(rows),collections.Counter(r['cat'] for r in rows))
    for r in rows:
        print('%-22s %-13s L%.1f w%.2f h%.2f tur%d tl%s tc%s gun%s nw%d wr%s a%s/%s cal%s %.0ft'%(r['id'],r['cat'],r['L_m'],r['hull_w'],r['overall_h'],r['turret'],
          '%.2f'%r['t_len'] if r.get('t_len') else '-', '%.2f'%r['t_ctr'] if r.get('t_ctr') else '-','%.2f'%r['gun_tip'] if r.get('gun_tip') else '-',r['n_wheel'],'%.3f'%r['wheel_r'] if r.get('wheel_r') else '-',r['a_base_front'],r['s_base_front'],r['calibre'],r['mass_t']))

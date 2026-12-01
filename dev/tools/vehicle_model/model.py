"""Fit the plausibility model on data/real.json and write data/model.json.
Model: features standardised -> PCA (k comps) -> per-category Gaussian shrunk to the global one.
Score = PPCA negative log-likelihood, turned into a percentile against leave-one-out scores of real vehicles."""
import json,numpy as np,collections,sys
D='/home/claude/vg/data/'
NH,NT=8,5
def feature_names():
    F=['logL','hull_w','gear_w','gear_in','overall_h','n_wheel','wheel_r','wheel_z0','wheel_z1','track_h','tracked',
       'nose_yb','nose_yt','nose_hw','tail_yb','tail_yt','tail_hw']
    for i in range(NH): F+=['h%d_%s'%(i,k) for k in('yb','yt','hw','hwt')]
    F+=['turret','t_len','t_ctr','t_base','t_top','t_w']
    for i in range(NT): F+=['t%d_yt'%i,'t%d_hw'%i]
    F+=['has_gun','gun_tip','gun_y','gun_root','gun_d']
    F+=['la_base_front','la_base_side','la_base_rear','la_base_top','la_turret_front','la_turret_side','la_turret_rear',
        's_base_front','s_base_side','s_base_rear','s_turret_front','s_turret_side','logmass','open_top']
    return F
CATFIX={'rust28':None,'usm16mgmc':'halftrack','hun40mnimrod':'spg_turreted','gbrkangaroo':'halftrack','gbrwasp':'halftrack','uslvta4':'spg_turreted'}
def load():
    R=json.load(open(D+'real.json')); out=[]
    for r in R:
        if r['id'] in CATFIX:
            if CATFIX[r['id']] is None: continue
            r['cat']=CATFIX[r['id']]
        if r['cat']=='halftrack': r['cat']='carrier_halftrack'
        r['logL']=np.log(r['L_m']); r['logmass']=np.log(max(r['mass_t'],1))
        r['has_gun']=1.0 if r.get('gun_tip') is not None else 0.0
        for part in('base','turret'):
            for f in('front','side','rear','top'):
                a=r.get('a_%s_%s'%(part,f)); r['la_%s_%s'%(part,f)]=np.log(a) if a else None
        out.append(r)
    return out
def matrix(R,F):
    X=np.array([[np.nan if r.get(f) is None else float(r[f]) for f in F] for r in R])
    return X
def fit(R,F,k=10,lam=0.5):
    X=matrix(R,F); cats=sorted(set(r['cat'] for r in R)); ci=np.array([cats.index(r['cat']) for r in R])
    mu=np.nanmean(X,0); sd=np.nanstd(X,0)+1e-6
    # impute a missing value with the category mean, or the global mean when the whole category lacks it
    Xi=X.copy()
    for c in range(len(cats)):
        m=ci==c; cm=np.nanmean(np.where(np.isnan(X[m]).all(0),mu,X[m]),0) if m.sum() else mu
        cm=np.array([np.nanmean(X[m,j]) if (~np.isnan(X[m,j])).any() else mu[j] for j in range(X.shape[1])])
        for j in range(X.shape[1]):
            mm=m&np.isnan(X[:,j]); Xi[mm,j]=cm[j]
    Z=(Xi-mu)/sd
    U,S,Vt=np.linalg.svd(Z,full_matrices=False)
    W=Vt[:k]; T=Z@W.T
    var=S**2/len(Z); noise=var[k:].sum()/(Z.shape[1]-k)
    gcov=np.cov(T.T)+1e-6*np.eye(k)
    cm=[];cc=[]
    for c in range(len(cats)):
        t=T[ci==c]; n=len(t); m=t.mean(0)
        C=np.cov(t.T) if n>2 else gcov
        w=n/(n+lam*k)                      # more data -> trust the category covariance more
        C=w*C+(1-w)*gcov*0.6+1e-4*np.eye(k)
        cm.append(m); cc.append(C)
    return dict(F=F,cats=cats,mu=mu,sd=sd,W=W,noise=noise,cm=np.array(cm),cc=np.array(cc),Z=Z,T=T,ci=ci,Xi=Xi,k=k)
def nll(M,z,c):
    t=M['W']@z; r=z-M['W'].T@t
    d=t-M['cm'][c]; C=M['cc'][c]
    return 0.5*(d@np.linalg.solve(C,d)+np.linalg.slogdet(C)[1]+r@r/M['noise'])
def impute(M,x,c):
    """x in raw units with nan -> z vector, missing filled with the category's typical value"""
    z=(x-M['mu'])/M['sd']
    cz=M['W'].T@M['cm'][c]
    return np.where(np.isnan(z),cz,z)
if __name__=='__main__':
    R=load(); F=feature_names(); M=fit(R,F)
    cats=M['cats']; print(len(R),collections.Counter(r['cat'] for r in R))
    # leave-one-out scores
    loo=[]
    for i,r in enumerate(R):
        Mi=fit(R[:i]+R[i+1:],F)
        if r['cat'] not in Mi['cats']: loo.append(np.nan); continue
        x=matrix([r],F)[0]; c=Mi['cats'].index(r['cat'])
        loo.append(nll(Mi,impute(Mi,x,c),c))
    loo=np.array(loo)
    # which category does each held-out vehicle look most like?
    conf=collections.Counter(); ok=0
    for i,r in enumerate(R):
        Mi=fit(R[:i]+R[i+1:],F); x=matrix([r],F)[0]
        s=[nll(Mi,impute(Mi,x,c),c) for c in range(len(Mi['cats']))]
        p=Mi['cats'][int(np.argmin(s))]; conf[(r['cat'],p)]+=1; ok+=p==r['cat']
    print('held-out category accuracy %.2f'%(ok/len(R)))
    for (a,b),n in sorted(conf.items()):
        if a!=b: print('  ',a,'->',b,n)
    # nearest-neighbour distances in standardised space (per feature RMS)
    Z=M['Z']; Dm=np.sqrt(((Z[:,None]-Z[None])**2).mean(-1)); np.fill_diagonal(Dm,np.inf)
    nn=Dm.min(1); print('NN dist pct',np.percentile(nn,[10,25,50,75,90]).round(3))
    for i in np.argsort(nn)[:6]: print('  closest',R[i]['id'],R[int(Dm[i].argmin())]['id'],round(nn[i],3))
    # maturity axis per category
    def mat(r):
        v=[]
        for f,w in(('la_base_front',1),('gun_tip',1.5),('t_len',1),('s_base_front',0.01),('logmass',0.5)):
            if r.get(f) is not None: v.append(w*float(r[f]))
        return float(np.sum(v))
    mats=np.array([mat(r) for r in R])
    out=dict(F=F,cats=cats,mu=M['mu'].tolist(),sd=M['sd'].tolist(),W=M['W'].tolist(),noise=float(M['noise']),cm=M['cm'].tolist(),
             cc=M['cc'].tolist(),k=M['k'],
             real=[dict(id=r['id'],name=r['name'],side=r['side'],cat=r['cat'],z=[round(float(v),4) for v in M['Z'][i]],
                        loo=None if loo[i]!=loo[i] else round(float(loo[i]),3),mat=round(float(mats[i]),3),
                        calibre=r.get('calibre'),mass_t=r['mass_t'],L_m=round(r['L_m'],2)) for i,r in enumerate(R)],
             nn_pct=np.percentile(nn,[10,25,50,75,90]).tolist(),
             credit='Shape statistics derived from Spring: 1944 models (spring1944/spring1944, CC BY-NC 3.0). No meshes are redistributed.')
    json.dump(out,open(D+'model.json','w'))
    print('loo nll pct',np.nanpercentile(loo,[5,25,50,75,95]).round(1), 'noise',round(float(M['noise']),3))
    for c in cats:
        m=[i for i,r in enumerate(R) if r['cat']==c]; o=sorted(m,key=lambda i:mats[i])
        print(c,len(m),'| early:',[R[i]['id'] for i in o[:3]],'late:',[R[i]['id'] for i in o[-3:]])

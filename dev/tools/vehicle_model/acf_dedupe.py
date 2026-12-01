import json,re,collections,numpy as np
R=json.load(open('/home/claude/vg/data/acf_raw.json'))
def lineage(n):
    l=n.lower()
    for pat,key in((r"stupen|m-10","M-10"),(r"firedrake|m11a|m-11","M-11 Firedrake"),(r"ex-1","EX-1"),(r"mark2d|mark 2d|mark_2|mark ii","Mark II"),(r"future_fighter|future fighter","M-12")):
        if re.search(pat,l): return key
    p=n.split('/')
    if p[0]=='public': return 'public/'+p[1]
    if p[0]=='ACF3 Volumetric': return 'vol/'+p[1]
    if len(p)>=3 and p[1] in('Public Dupe WIPs','ZZ Finished Development','ZY Miscellaneous'):
        return p[2] if 'Kinetic' not in p[2] and 'IMR' not in p[2] else p[3 if 'Kinetic' in p[2] else 4]
    return p[1]
seen={};n_ident=0
for r in R:
    if r['sig'] in seen: n_ident+=1; continue
    seen[r['sig']]=r
L=collections.defaultdict(list)
for r in seen.values(): L[lineage(r['name'])].append(r)
out=[]
for k,v in L.items():
    b=max(v,key=lambda r:r['mtime']); b['lineage']=k; b['versions_seen']=len(v)
    if b['n_wheel']==0 and b['tracks']==0 and b['n_gearbox']<2: continue
    if b['L_m']>11 or b['L_m']<2.5: continue
    b['era']='volumetric' if b['src'] in('ally_volumetric','acf_public') else 'pre_volumetric'
    out.append(b)
json.dump(out,open('/home/claude/vg/data/acf_layouts.json','w'))
print(len(R),'decoded ->',len(seen),'after identical copies ->',len(out),'lineages')
def stat(rows,k):
    v=np.array([r[k] for r in rows if r.get(k) is not None and r.get(k)!=-1],float)
    return 'n%2d %.2f [%.2f %.2f]'%(len(v),np.median(v),*np.percentile(v,[20,80])) if len(v) else '-'
for era in('pre_volumetric','volumetric'):
    rows=[r for r in out if r['era']==era]; print('\n',era,len(rows),[r['lineage'] for r in rows])
    for k in('L_m','W_m','H_m','calibre','n_crew','n_engine','n_ammo','n_gearbox','crew_x','driver_x','engine_x','ammo_x','ammo_z','gun_x','gun_z','fuel_x','n_autoloader'):
        print('  %-12s %s'%(k,stat(rows,k)))
    print('  engine rear(<0.35) %d mid %d front(>0.65) %d'%(sum(r.get('engine_x',9)<0.35 for r in rows),sum(0.35<=r.get('engine_x',9)<=0.65 for r in rows),sum(0.65<r.get('engine_x',-9)<=1.5 for r in rows)))
    print('  crew sizes',collections.Counter(r['n_crew'] for r in rows))

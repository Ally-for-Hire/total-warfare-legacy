"""Read the ACF-3 part tables (engines, gearboxes, guns, crew, armour, fuel) and model sizes into data/toolkit.json."""
import lupa,glob,os,json,struct,re
from lupa import LuaRuntime
A='/home/claude/acf-team/acf-3'
L=LuaRuntime(unpack_returned_tuples=True,encoding='latin-1')
L.execute(r'''
CLASSES={}
local function mk(name,parent)
  local p=CLASSES[parent]
  local c={__name=name,__parent=parent}
  if p then setmetatable(c,{__index=p}) end
  return c
end
local VecMT={}
VecMT.__add=function(a,b) return a end VecMT.__sub=function(a,b) return a end VecMT.__mul=function(a,b) if type(a)=='table' then return a end return b end VecMT.__div=function(a,b) return a end VecMT.__unm=function(a) return a end
function Vector(x,y,z) return setmetatable({x=x or 0,y=y or 0,z=z or 0},VecMT) end
function Angle(p,y,r) return {p=p or 0,y=y or 0,r=r or 0} end
function Color() return {} end
function MENU_FIELD() end
function PrecacheParticleSystem() end
function Material() return {} end
function CreateConVar() return {GetFloat=function() return 0 end,GetInt=function() return 0 end,GetBool=function() return false end} end
function GetConVar() return CreateConVar() end
function CLIENT_ONLY() end
function FindMetaTable() return {} end
hook={Add=function() end,Run=function() end}
cleanup={Register=function() end}
util={AddNetworkString=function() end}
SERVER=false CLIENT=false
local noop=function() end
local cls={}
cls.DefineClass=function(name,parent,fn)
  local c=mk(name,parent); CLASSES[name]=c
  local BASE=CLASSES[parent] or {}
  if fn then pcall(fn,c,BASE) end
  local p=CLASSES[parent]
  while p do if rawget(p,'__inherited') then pcall(rawget(p,'__inherited'),c) end; p=CLASSES[p.__parent] end
  return c
end
cls.AddSboxLimit=noop
cls.GetClass=function(n) return CLASSES[n] end
ACF=setmetatable({Classes=cls},{__index=function(t,k) return function() return nil end end})
ACF.SetCustomAttachment=noop ACF.AddHitboxes=noop ACF.RegisterAdditionalOverlay=noop
ACF.AddEnginePerformanceData=noop
math.Clamp=function(v,a,b) return math.max(a,math.min(b,v)) end
math.Round=function(v,d) local m=10^(d or 0) return math.floor(v*m+0.5)/m end
math.Remap=function(v,a,b,c,d) return c+(v-a)*(d-c)/(b-a) end
string.format=string.format
language={GetPhrase=function(s) return s end}
''')
G=L.globals()
def run(f):
    src=open(f,encoding='latin-1').read()
    try:
        fn=L.eval('function(s,n) local f,e=load(s,n) if not f then return e end local ok,er=pcall(f) if not ok then return er end return nil end')
        e=fn(src,f)
        if e: print('ERR',os.path.relpath(f,A),str(e)[:120])
    except Exception as e: print('PYERR',f,e)
# globals.lua for constants
G2={}
for m in re.finditer(r'ACF\.(\w+)\s*=\s*([-\d\.]+)',open(A+'/lua/acf/core/globals.lua',encoding='latin-1').read()):
    G2[m.group(1)]=float(m.group(2))
E=A+'/lua/acf/entities/'
for sub in ['engine_types','engines','fuel_types','gearboxes','guns','crew_types','components','armor_types','turrets']:
    fs=sorted(glob.glob(E+sub+'/*.lua'))
    fs=sorted(fs,key=lambda f:0 if os.path.basename(f).startswith('base') else 1)
    for f in fs: run(f)
def tolua(t,depth=0):
    if depth>4: return None
    if lupa.lua_type(t)!='table': return t
    keys=list(t.keys())
    o={}
    for k in keys:
        v=t[k]
        if lupa.lua_type(v)=='function': continue
        if isinstance(k,str) and k.startswith('__'): continue
        o[k]=tolua(v,depth+1)
    return o
C={k:tolua(v) for k,v in G.CLASSES.items()}
def get(name,field):
    c=G.CLASSES[name]
    return tolua(c[field]) if c is not None else None
def mdl_bounds(m):
    p=os.path.join(A,m) if m else None
    if not p or not os.path.exists(p): return None
    d=open(p,'rb').read(160)
    hmin=struct.unpack_from('<3f',d,104);hmax=struct.unpack_from('<3f',d,116)
    vmin=struct.unpack_from('<3f',d,128);vmax=struct.unpack_from('<3f',d,140)
    lo,hi=(vmin,vmax) if any(vmax) else (hmin,hmax)
    return [round(hi[i]-lo[i],2) for i in range(3)],[round(lo[i],2) for i in range(3)]
def catmull(P,pos):
    n=len(P)
    if n<3: return 0
    if pos<=0: return P[0]
    if pos>=1: return P[-1]
    T=(pos*(n-1))%1; cur=int(pos*(n-1)+1)
    cl=lambda v,a,b:max(a,min(b,v))
    P0=P[cl(cur-1,1,n-2)-1];P1=P[cl(cur,1,n-1)-1];P2=P[cl(cur+1,2,n)-1];P3=P[cl(cur+2,3,n)-1]
    return 0.5*((2*P1)+(P2-P0)*T+(2*P0-5*P1+4*P2-P3)*T**2+(3*P1-P0-3*P2+P3)*T**3)
def perf(curve,tq,idle,red):
    pk=0;pr=0
    for i in range(33):
        rpm=i/32*red; perc=(rpm-idle)/(red-idle); p=tq*catmull(curve,perc)*rpm/9548.8
        if p>pk: pk=p;pr=rpm
    return pk,pr
eng=[]
for n,c in C.items():
    if not n.startswith('ACF.Engines.') or not isinstance(c,dict) or 'Torque' not in c or 'Mass' not in c: continue
    if c.get('Type') is None: continue
    et=C.get(c['Type'],{}) or {}
    curve=c.get('TorqueCurve') or et.get('TorqueCurve')
    if isinstance(curve,dict): curve=[curve[k] for k in sorted(curve)]
    if not curve: continue
    rpm=c.get('RPM') or {}
    pk,pr=perf(curve,c['Torque'],rpm.get('Idle',800),rpm.get('Limit',4000))
    b=mdl_bounds(c.get('Model'))
    fuel=list((c.get('Fuel') or {}).keys())
    eng.append(dict(id=n.split('.',2)[2],name=c.get('Name'),type=c['Type'].split('.')[-1],fuel=[f.split('.')[-1] for f in fuel],mass=c['Mass'],torque=c['Torque'],
      idle=rpm.get('Idle'),redline=rpm.get('Limit'),peak_kw=round(pk,1),peak_rpm=pr,cost=round(5+pk/G2.get('EngineKwPerPoint',25.5),1),model=c.get('Model'),size_in=b[0] if b else None,
      eff=et.get('Efficiency')))
gb=[]
for n,c in C.items():
    if n.startswith('ACF.Gearboxes.') and isinstance(c,dict) and c.get('Mass') and c.get('Model'):
        b=mdl_bounds(c.get('Model'))
        gb.append(dict(id=n.split('.',2)[2],name=c.get('Name'),mass=c['Mass'],max_torque=c.get('MaxTorque'),gears=c.get('Gears'),model=c['Model'],size_in=b[0] if b else None))
guns=[]
for n,c in C.items():
    if n.startswith('ACF.Guns.') and isinstance(c,dict) and c.get('IsWeapon') and c.get('CaliberLimits'):
        b=mdl_bounds(c.get('Model'))
        guns.append(dict(id=n.split('.')[-1],name=c.get('Name'),mass=c.get('Mass'),cal=c['CaliberLimits'],scale_factor=c.get('ScaleFactor',1),cost_scalar=c.get('CostScalar'),
           round=c.get('Round'),model=c.get('Model'),size_in=b[0] if b else None,lo_in=b[1] if b else None,breech=c.get('BreechConfigs')))
crew=[dict(id=n.split('.')[-1],mass=c.get('Mass'),space=c.get('SpaceInfo'),lean=c.get('LeanInfo')) for n,c in C.items() if n.startswith('ACF.CrewTypes.') and isinstance(c,dict) and c.get('Mass')]
arm=[]
for n,c in C.items():
    if 'Armor' in n and isinstance(c,dict) and c.get('Density'): arm.append(dict(id=n.split('.')[-1],**{k:c.get(k) for k in('Name','Density','Tensile','Compression','Cost','KEMult','CEMult','Mult','Ductility','SpallMult','RHAe','Category') if k in c}))
fuels=[dict(id=n.split('.')[-1],density=c.get('Density')) for n,c in C.items() if n.startswith('ACF.FuelTypes.') and isinstance(c,dict)]
keep={k:v for k,v in G2.items() if any(s in k for s in('Crew','Autoloader','Loader','Fuel','Armor','Density','Kw','Torque','Mass','Engine','Gear','Turret','Ammo','Cost','Spall','Ricochet'))}
out=dict(engines=sorted(eng,key=lambda e:e['peak_kw']),gearboxes=gb,guns=guns,crew=crew,armor=arm,fuel=fuels,globals=keep,
  source='ACF-3 dev checkout (lua/acf/entities), engine power recomputed with ACF.AddEnginePerformanceData; sizes from model bounding boxes (inches)')
json.dump(out,open('/home/claude/vg/data/toolkit.json','w'),indent=0)
print(len(eng),'engines',len(gb),'gearboxes',len(guns),'guns',len(crew),'crew',len(arm),'armor',len(fuels),'fuel')
for e in eng[-8:]: print(e['id'],e['type'],e['mass'],e['peak_kw'],e['cost'],e['size_in'])
for g in guns: print(g['id'],g['mass'],g['cal'],g['scale_factor'],g['size_in'])
for a in arm[:20]: print(a)
print({k:keep[k] for k in list(keep)[:40]})

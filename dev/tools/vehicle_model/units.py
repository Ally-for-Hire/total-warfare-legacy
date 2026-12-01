import lupa, glob, os, json, sys
from lupa import LuaRuntime
S='/home/claude/vg/src/s44'
L=LuaRuntime(unpack_returned_tuples=True,encoding='latin-1')
L.execute(r'''
Spring={Log=function() end,Echo=function() end}
function lowerkeys(t)
  local n={}
  for k,v in pairs(t) do if type(k)=="string" then n[k:lower()]=v else n[k]=v end end
  for k in pairs(t) do t[k]=nil end
  for k,v in pairs(n) do t[k]=v end
  return t
end
local function inherit(c,p,concat)
  lowerkeys(c)
  for k0,v in pairs(p) do
    local k=k0
    if type(k)=="string" and type(v)~="function" then k=k:lower() end
    if type(v)=="table" then if c[k]==nil then c[k]={} end; if type(c[k])=="table" then inherit(c[k],v) end
    else
      if concat and k=="name" then c[k]=v.." "..(c[k] or "") else if c[k]==nil then c[k]=v end end
    end
  end
end
local function chain(a,b) local r={} for _,x in ipairs(a or {}) do r[#r+1]=x end for _,x in ipairs(b or {}) do r[#r+1]=x end return r end
Def={}
function Def:New(n,concat)
  local c={}
  n=n or {}
  local ch=chain(rawget(self,"_chain"),n._chain)
  inherit(c,n) inherit(c,self,concat)
  c._chain=ch
  return c
end
function Def:Clone(name) local c={} inherit(c,self) c.unitname=name:lower() c._chain=chain(self._chain) return c end
function Def:Append(n) local c={} inherit(c,self) c._chain=chain(self._chain) return c end
Unit=Def:New{objectName="<SIDE>/<NAME>.s3o"}
Weapon=Def:New{}
Sides={"ger","gbr","rus","us","ita","jpn","swe","hun","fra"}
VFS={Include=function() return {} end,ZIP=1}
function loadf(path)
  local f,err=loadfile(path)
  if not f then return nil,err end
  local ok,res=pcall(f)
  if not ok then return nil,res end
  return res
end
function regclasses(t)
  for k,v in pairs(t) do if type(v)=="table" then v._chain={k}; _G[k]=v end end
end
function regchild(t)
  for k,v in pairs(t) do if type(v)=="table" then local c=v._chain or {}; _G[k]=v end end
end
''')
G=L.globals()
def tolist(t):
    if t is None: return None
    if lupa.lua_type(t)!='table': return t
    keys=list(t.keys())
    if keys and all(isinstance(k,int) for k in keys): return [tolist(t[k]) for k in sorted(keys)]
    return {str(k):tolist(t[k]) for k in keys if lupa.lua_type(t[k])!='function'}
pend=sorted(glob.glob(S+'/BaseClasses/Units/*.lua'))
for rnd in range(4):
    nxt=[]
    for f in pend:
        r=G.loadf(f)
        if isinstance(r,tuple) or r is None: nxt.append(f)
        else: G.regclasses(r)
    pend=nxt
print('baseclass fail',pend,file=sys.stderr)
out={}; fails=[]
files=[f for f in glob.glob(S+'/units/**/*.lua',recursive=True)]
for f in sorted(files):
    r=G.loadf(f)
    if isinstance(r,tuple) or r is None: fails.append((f,str(r)[:120])); continue
    d=tolist(r)
    if not isinstance(d,dict): continue
    rel=os.path.relpath(f,S+'/units').split('/')
    for k,v in d.items():
        if isinstance(v,dict):
            v['_file']='/'.join(rel); v['_side']=rel[0]; v['_kind']=rel[1] if len(rel)>2 else ''
            out[k]=v
print(len(out),'units',len(fails),'fails',file=sys.stderr)
for f in fails[:15]: print(f,file=sys.stderr)
json.dump(out,open('/home/claude/vg/data/units.json','w'))

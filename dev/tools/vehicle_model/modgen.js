// modgen.js - modern tanks as swappable modules.
// Model: each slot has families (discrete) with their own parameter statistics; couplings tie slots together
// (linear fits between parameters, co-occurrence between families). A design is rated per module and as a whole.
// Generation mixes modules from real parents, then "snaps" the couplings toward what real designs settle on.
// Frame: x forward (0 = hull rear), y left, z up, metres. Needs tankgen.js (convex hull, rng).
(function(root){
"use strict";
var TG=root.TankGen||(typeof require!=='undefined'?require('./tankgen.js'):null);
var hull=TG.hull,rng=TG.rng,DEG=Math.PI/180;
var SLOTS=[
  {id:'chassis',label:'Hull body',fam:null,p:['L','wl','Hr','cl']},
  {id:'gear',label:'Running gear',fam:'sp',p:['nr','rr','trw','rt']},
  {id:'front',label:'Front plates',fam:'app',p:['uf','lf','nzH','fw']},
  {id:'deck',label:'Engine deck',fam:'eng',p:['dl','ds']},
  {id:'crew',label:'Driver station',fam:'drv',p:[]},
  {id:'basket',label:'Turret ring and basket',fam:'al',p:['rdW','rx']},
  {id:'turret',label:'Turret armour shell',fam:'tf',p:['tlR','twW','th','ca']},
  {id:'bustle',label:'Bustle',fam:'bu',p:['blT']},
  {id:'gun',label:'Main gun',fam:null,p:['cal','glL']},
  {id:'skirt',label:'Side skirts',fam:'sk',p:[]}
];
var PARAMS=[];SLOTS.forEach(function(s){s.p.forEach(function(p){PARAMS.push(p);});});
var INT={nr:1,rt:1};
// couplings learned as straight-line fits: [target, predictor, reason shown to the user]
var COUP=[['twW','rdW','turret width follows ring size'],['tlR','twW','turret length follows its width'],['glL','cal','barrel length follows calibre'],
  ['th','crew','turret height follows who sits in it'],['Hr','L','hull height follows length'],['wl','L','hull width follows length'],
  ['rr','nr','wheel size follows wheel count'],['rx','dl','turret position follows the engine deck'],['ca','tier','cheek angle follows era'],['blT','crew','bustle length follows crew (autoloader in bustle)']];
// family pairs whose co-occurrence is learned
var PAIRS=[['al','bu'],['al','tf'],['al','drv'],['eng','sp'],['eng','drv'],['app','sk'],['tf','bu'],['app','tf'],['tf','sk']];
var LIMITS={L:[6,9],wl:[.4,.56],Hr:[1.3,1.95],cl:[.38,.56],nr:[5,7],rr:[.27,.45],trw:[.5,.72],rt:[0,5],uf:[55,84],lf:[30,62],nzH:[.5,.88],fw:[.75,.95],
  dl:[.3,.45],ds:[-.08,.12],rdW:[.48,.66],rx:[.36,.62],tlR:[1.05,2.5],twW:[.65,.99],th:[.65,1.05],ca:[0,45],blT:[0,.5],cal:[100,130],glL:[.6,.98]};
function mean(a){var s=0;a.forEach(function(x){s+=x;});return a.length?s/a.length:0;}
function sd(a,m){if(a.length<2)return 0;var s=0;a.forEach(function(x){s+=(x-m)*(x-m);});return Math.sqrt(s/(a.length-1));}
function clamp(v,a,b){return Math.max(a,Math.min(b,v));}
function deriv(v){var d=Object.assign({},v);d.wl=v.W/v.L;d.nzH=v.nz/v.Hr;d.rdW=v.rd/v.W;d.tlR=v.tl/v.rd;d.twW=v.tw/v.W;d.blT=v.bu==='none'?0:v.bl/v.tl;d.glL=v.glen/v.L;d.vol=v.L*v.W*v.Hr;return d;}
function absolute(d){var v=Object.assign({},d);v.W=d.wl*d.L;v.nz=d.nzH*d.Hr;v.rd=d.rdW*v.W;v.tl=d.tlR*v.rd;v.tw=d.twW*v.W;v.bl=d.blT*v.tl;v.glen=d.glL*d.L;return v;}
function famsOf(rows,f){var o=[];rows.forEach(function(r){if(o.indexOf(r[f])<0)o.push(r[f]);});return o.sort();}
// ---------- fit
function fit(rows){
  var S={N:rows.length,g:{},fam:{},cnt:{},pair:{},coup:[]};
  PARAMS.concat(['crew','tier','m','vol']).forEach(function(p){var a=rows.map(function(r){return r[p];}),m=mean(a);S.g[p]={m:m,s:Math.max(sd(a,m),1e-3)};});
  SLOTS.forEach(function(sl){
    var f=sl.fam,F={};rows.forEach(function(r){var k=f?r[f]:'_';(F[k]=F[k]||[]).push(r);});
    S.fam[sl.id]={};S.cnt[sl.id]={};
    Object.keys(F).forEach(function(k){var mem=F[k],o={n:mem.length,p:{}};S.cnt[sl.id][k]=mem.length;
      sl.p.forEach(function(p){var a=mem.map(function(r){return r[p];}),m=mean(a),s=sd(a,m),g=S.g[p],n=a.length;
        o.p[p]={m:(n*m+1*g.m)/(n+1),s:Math.max(Math.sqrt((Math.max(n-1,0)*s*s+2*g.s*g.s)/(Math.max(n-1,0)+2)),g.s*0.15)};});
      S.fam[sl.id][k]=o;});
  });
  PAIRS.forEach(function(pr){var c={};rows.forEach(function(r){var a=r[pr[0]],b=r[pr[1]];c[a]=c[a]||{};c[a][b]=(c[a][b]||0)+1;});S.pair[pr.join('|')]=c;});
  COUP.forEach(function(c){var x=rows.map(function(r){return r[c[1]];}),y=rows.map(function(r){return r[c[0]];}),mx=mean(x),my=mean(y),sxy=0,sxx=0;
    for(var i=0;i<x.length;i++){sxy+=(x[i]-mx)*(y[i]-my);sxx+=(x[i]-mx)*(x[i]-mx);}var b=sxx>1e-12?sxy/sxx:0,a=my-b*mx,res=y.map(function(v,i){return v-(a+b*x[i]);});
    S.coup.push({t:c[0],p:c[1],why:c[2],a:a,b:b,s:Math.max(sd(res,0),S.g[c[0]].s*0.2)});});
  var x=rows.map(function(r){return r.vol;}),y=rows.map(function(r){return r.m;}),mx=mean(x),my=mean(y),sxy=0,sxx=0;
  for(var i=0;i<x.length;i++){sxy+=(x[i]-mx)*(y[i]-my);sxx+=(x[i]-mx)*(x[i]-mx);}S.mass={b:sxy/sxx,a:my-sxy/sxx*mx};
  return S;
}
function famCount(S,sl){var o=S.cnt[sl.id],n=0;for(var k in o)n+=o[k];return n;}
function pFam(S,sl,f){var o=S.cnt[sl.id],k=Object.keys(o).length+1;return((o[f]||0)+0.5)/(famCount(S,sl)+0.5*k);}
function pCond(S,pr,a,b){var c=S.pair[pr.join('|')]||{},row=c[a]||{},na=0,nb=0,tot=0,k;for(k in row)na+=row[k];
  for(var aa in c)for(k in c[aa]){tot+=c[aa][k];if(k===b)nb+=c[aa][k];}var pb=(nb+0.5)/(tot+1);return((row[b]||0)+1*pb)/(na+1);}
function pMarg(S,pr,b){var c=S.pair[pr.join('|')]||{},nb=0,tot=0;for(var a in c)for(var k in c[a]){tot+=c[a][k];if(k===b)nb+=c[a][k];}return(nb+0.5)/(tot+1);}
function famStat(S,sl,f,p){var F=S.fam[sl.id][f||'_'];return F?F.p[p]:{m:S.g[p].m,s:S.g[p].s*1.5};}
// ---------- energy: lower is more ordinary. Split per module and for how the modules fit together.
function energy(d,S){
  var out={slot:{},detail:{},coup:0,pairs:0,worst:[]};
  SLOTS.forEach(function(sl){var f=sl.fam?d[sl.fam]:'_',e=sl.fam?-Math.log(pFam(S,sl,f)):0,zs=[];
    sl.p.forEach(function(p){var st=famStat(S,sl,f,p),z=(d[p]-st.m)/st.s;zs.push([p,z]);e+=0.5*z*z;});
    out.slot[sl.id]=e;out.detail[sl.id]=zs;});
  S.coup.forEach(function(c){var z=(d[c.t]-(c.a+c.b*d[c.p]))/c.s;out.coup+=0.5*z*z;out.worst.push({why:c.why,t:c.t,z:z});});
  PAIRS.forEach(function(pr){var a=d[pr[0]],b=d[pr[1]],e=-Math.log(pCond(S,pr,a,b)/pMarg(S,pr,b));out.pairs+=e;if(e>1.2)out.worst.push({why:pr[0]+' '+a+' rarely goes with '+pr[1]+' '+b,z:Math.sqrt(2*e),pair:true});});
  out.join=out.coup+out.pairs;
  var t=out.join;for(var k in out.slot)t+=out.slot[k];out.total=t;
  out.worst.sort(function(a,b){return Math.abs(b.z)-Math.abs(a.z);});
  return out;
}
// ---------- distance between whole designs (standardised parameters plus family mismatches)
function dist(S,a,b){var s=0,n=0;PARAMS.forEach(function(p){var z=(a[p]-b[p])/S.g[p].s;s+=z*z;n++;});
  SLOTS.forEach(function(sl){if(sl.fam){s+=a[sl.fam]===b[sl.fam]?0:1.5;n++;}});return Math.sqrt(s/n);}
// ---------- model object
function Model(raw){
  var rows=raw.map(deriv);this.rows=rows;this.S=fit(rows);var self=this;
  this.FAMV={};SLOTS.forEach(function(sl){self.FAMV[sl.id]=sl.fam?famsOf(rows,sl.fam):['_'];});
  // leave-one-out energies of real designs: the yardstick for typicality
  this.loo=rows.map(function(r,i){var Si=fit(rows.slice(0,i).concat(rows.slice(i+1)));return{S:Si,e:energy(r,Si)};});
  var nn=rows.map(function(r,i){var b=1e9;rows.forEach(function(q,j){if(i!==j)b=Math.min(b,dist(self.S,r,q));});return b;}).sort(function(a,b){return a-b;});
  this.nn=nn;this.copyLine=nn[Math.floor(nn.length*0.25)];this.reach=nn[Math.floor(nn.length*0.9)];
}
function share(arr,v){var n=0;arr.forEach(function(x){if(x>v)n++;});return n/arr.length;}
Model.prototype.rate=function(d,excludeId){
  var i=-1;if(excludeId)this.rows.forEach(function(r,k){if(r.id===excludeId)i=k;});
  var S=i>=0?this.loo[i].S:this.S,e=energy(d,S),L=this.loo,self=this,mod={};
  SLOTS.forEach(function(sl){mod[sl.id]=share(L.map(function(x){return x.e.slot[sl.id];}),e.slot[sl.id]);});
  var nb=this.rows.map(function(r){return{id:r.id,n:r.n,d:dist(self.S,d,r),r:r};}).filter(function(x){return x.id!==excludeId;}).sort(function(a,b){return a.d-b.d;});
  var mass=S.mass.a+S.mass.b*(d.L*d.wl*d.L*d.Hr);
  return{e:e,module:mod,join:share(L.map(function(x){return x.e.join;}),e.join),total:share(L.map(function(x){return x.e.total;}),e.total),
    nearest:nb.slice(0,6),novelty:nb[0].d,kin:nb.filter(function(x){return x.d<=self.reach;}).length,copy:nb[0].d<this.copyLine,mass:mass};
};
// ---------- generation helpers
function wpick(R,items,wf){var s=0;items.forEach(function(x){s+=wf(x);});var u=R()*s;for(var i=0;i<items.length;i++){u-=wf(items[i]);if(u<=0)return items[i];}return items[items.length-1];}
function compat(S,field,f,d){var w=1;PAIRS.forEach(function(pr){
  if(pr[1]===field&&d[pr[0]]!==undefined)w*=pCond(S,pr,d[pr[0]],f)/pMarg(S,pr,f);
  if(pr[0]===field&&d[pr[1]]!==undefined)w*=pCond(S,pr,f,d[pr[1]])/pMarg(S,pr,d[pr[1]]);});return w;}
function finish(d){
  d.crew=d.al==='none'?4:3;
  if(d.tf==='unmanned')d.drv='c';
  if(d.bu==='none')d.blT=0;else d.blT=Math.max(d.blT,0.12);
  for(var k in LIMITS)if(d[k]!==undefined)d[k]=clamp(d[k],LIMITS[k][0],LIMITS[k][1]);
  for(k in INT)d[k]=Math.round(d[k]);
  if(d.tf==='dome')d.ca=Math.max(d.ca,25);
  return d;
}
// pull every coupling to within `band` standard deviations of the line real designs sit on; fix rare family pairs
function snap(S,d,k,band){band=band===undefined?0.7:band;
  PAIRS.forEach(function(pr){var a=d[pr[0]],b=d[pr[1]];if(pCond(S,pr,a,b)<0.06){var best=b,bp=0,c=S.pair[pr.join('|')][a]||{};for(var q in c)if(c[q]>bp){bp=c[q];best=q;}d[pr[1]]=best;}});
  finish(d);
  for(var it=0;it<2;it++)S.coup.forEach(function(c){var pred=c.a+c.b*d[c.p],z=(d[c.t]-pred)/c.s;if(Math.abs(z)>band){d[c.t]-=k*(d[c.t]-pred)*(1-band/Math.abs(z));}});
  return finish(d);
}
Model.prototype.sample=function(tier,seed,opt){opt=opt||{};
  var R=rng(seed*7919+tier*131+3),S=this.S,rows=this.rows,self=this,cands=[];
  var pool=rows.map(function(r){return{r:r,w:r.tier===tier?1:Math.abs(r.tier-tier)===1?0.15:0.02};});
  for(var q=0;q<(opt.tries||40);q++){
    var ps=[];while(ps.length<3){var p=wpick(R,pool,function(x){return ps.indexOf(x)<0?x.w:0;});ps.push(p);}
    var w=ps.map(function(){return-Math.log(Math.max(R(),1e-9));}),sw=w.reduce(function(a,b){return a+b;},0);w=w.map(function(x){return x/sw;});
    var d={tier:tier,prov:{}};
    SLOTS.forEach(function(sl){
      var fam='_';
      if(sl.fam){var W={};ps.forEach(function(p,i){W[p.r[sl.fam]]=(W[p.r[sl.fam]]||0)+w[i];});
        self.FAMV[sl.id].forEach(function(f){W[f]=(W[f]||0)+0.03;});
        var ks=Object.keys(W);ks.forEach(function(f){W[f]*=compat(S,sl.fam,f,d);});
        fam=wpick(R,ks,function(f){return W[f];});d[sl.fam]=fam;}
      var mem=ps.map(function(p,i){return{r:p.r,w:w[i]};}).filter(function(x){return!sl.fam||x.r[sl.fam]===fam;});
      if(!mem.length)mem=rows.filter(function(r){return r[sl.fam]===fam;}).map(function(r){return{r:r,w:1/(1+Math.abs(r.tier-tier))};});
      var s2=mem.reduce(function(a,x){return a+x.w;},0);mem.forEach(function(x){x.w/=s2;});
      sl.p.forEach(function(p){var v=0;mem.forEach(function(x){v+=x.w*x.r[p];});v+=R.n()*0.35*famStat(S,sl,fam,p).s;d[p]=v;});
      d.prov[sl.id]={fam:fam,from:mem.map(function(x){return{id:x.r.id,n:x.r.n,w:x.w};}).sort(function(a,b){return b.w-a.w;})};
    });
    d.parents=ps.map(function(p,i){return{id:p.r.id,n:p.r.n,w:w[i]};});
    finish(d);if(opt.snap!==false)snap(S,d,0.6);
    var r=this.rate(d);cands.push({d:d,r:r});
  }
  var ok=cands.filter(function(c){return!c.r.copy;});if(!ok.length)ok=cands;
  ok.sort(function(a,b){return a.r.e.total-b.r.e.total;});
  return ok[Math.floor(R()*Math.max(1,Math.ceil(ok.length*0.3)))].d;
};
// A to B, module by module. Each module switches family at its own point; numbers slide continuously.
function hashf(s){var h=2166136261;for(var i=0;i<s.length;i++){h^=s.charCodeAt(i);h=Math.imul(h,16777619);}return((h>>>0)%1000)/1000;}
Model.prototype.blend=function(A,B,t,doSnap){
  var d={tier:Math.round(A.tier+(B.tier-A.tier)*t),prov:{}};
  SLOTS.forEach(function(sl){var ts=0.3+0.4*hashf(sl.id),src=t<ts?A:B;
    if(sl.fam)d[sl.fam]=src[sl.fam];
    sl.p.forEach(function(p){d[p]=A[p]+(B[p]-A[p])*t;});
    d.prov[sl.id]={fam:sl.fam?src[sl.fam]:'_',from:[{id:A.id,n:A.n,w:1-t},{id:B.id,n:B.n,w:t}],switchAt:ts};});
  finish(d);if(doSnap)snap(this.S,d,0.8,0.5);return d;
};
Model.prototype.real=function(id){var r=this.rows.filter(function(x){return x.id===id;})[0];var d=Object.assign({},r);d.prov={};SLOTS.forEach(function(sl){d.prov[sl.id]={fam:sl.fam?r[sl.fam]:'_',from:[{id:r.id,n:r.n,w:1}]};});return d;};

// ======================= builder =======================
// ---- convex pieces built face by face (fast and exact for prisms; hull() only for irregular point sets)
function sub3(a,b){return[a[0]-b[0],a[1]-b[1],a[2]-b[2]];}function dot3(a,b){return a[0]*b[0]+a[1]*b[1]+a[2]*b[2];}
function cross3(a,b){return[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];}
function poly3(verts,faceIdx){var c=[0,0,0];verts.forEach(function(v){c=[c[0]+v[0],c[1]+v[1],c[2]+v[2]];});c=[c[0]/verts.length,c[1]/verts.length,c[2]/verts.length];
  var faces=[];faceIdx.forEach(function(idx){var n=[0,0,0],k=idx.length,fc=[0,0,0];
    for(var i=0;i<k;i++){var a=verts[idx[i]],b=verts[idx[(i+1)%k]];n[0]+=(a[1]-b[1])*(a[2]+b[2]);n[1]+=(a[2]-b[2])*(a[0]+b[0]);n[2]+=(a[0]-b[0])*(a[1]+b[1]);fc=[fc[0]+a[0]/k,fc[1]+a[1]/k,fc[2]+a[2]/k];}
    var l=Math.hypot(n[0],n[1],n[2]);if(l<1e-10)return;n=[n[0]/l,n[1]/l,n[2]/l];var d=dot3(n,fc);
    if(dot3(n,c)-d>0){n=[-n[0],-n[1],-n[2]];d=-d;idx=idx.slice().reverse();}
    faces.push({n:n,d:d,idx:idx,c:fc});});
  return{verts:verts,faces:faces,c:c};}
function dedupe(r){var o=[];r.forEach(function(p){var q=o[o.length-1];if(!q||Math.hypot(p[0]-q[0],p[1]-q[1],p[2]-q[2])>1e-6)o.push(p);});
  while(o.length>2&&Math.hypot(o[0][0]-o[o.length-1][0],o[0][1]-o[o.length-1][1],o[0][2]-o[o.length-1][2])<1e-6)o.pop();return o;}
function prismRings(A,B){var n=A.length,f=[[],[]];for(var i=0;i<n;i++){f[0].push(i);f[1].push(n+i);}for(i=0;i<n;i++)f.push([i,(i+1)%n,n+(i+1)%n,n+i]);return poly3(A.concat(B),f);}
function box(x0,x1,y0,y1,z0,z1){return prismRings([[x0,y0,z0],[x1,y0,z0],[x1,y1,z0],[x0,y1,z0]],[[x0,y0,z1],[x1,y0,z1],[x1,y1,z1],[x0,y1,z1]]);}
function ringPts(n,f){var o=[];for(var i=0;i<n;i++){var a=(i+0.5)/n*2*Math.PI;o.push(f(Math.cos(a),Math.sin(a)));}return o;}
function cylY(cx,cz,r,y0,y1,n){return prismRings(ringPts(n,function(c,s){return[cx+r*c,y0,cz+r*s];}),ringPts(n,function(c,s){return[cx+r*c,y1,cz+r*s];}));}
function cylX(cy,cz,r,x0,x1,n){return prismRings(ringPts(n,function(c,s){return[x0,cy+r*c,cz+r*s];}),ringPts(n,function(c,s){return[x1,cy+r*c,cz+r*s];}));}
function cylZ(cx,cy,r,z0,z1,n){return prismRings(ringPts(n,function(c,s){return[cx+r*c,cy+r*s,z0];}),ringPts(n,function(c,s){return[cx+r*c,cy+r*s,z1];}));}
function cylAxis(p0,p1,r,n){var a=norm(sub3(p1,p0)),u=norm(Math.abs(a[2])<0.9?cross3(a,[0,0,1]):cross3(a,[1,0,0])),v=cross3(a,u);
  function ring(p){return ringPts(n,function(c,s){return add(p,add(mul(u,r*c),mul(v,r*s)));});}return prismRings(ring(p0),ring(p1));}
function clip(P,zc,above){var o=[];for(var i=0;i<P.length;i++){var a=P[i],b=P[(i+1)%P.length],ia=above?a[1]>=zc-1e-9:a[1]<=zc+1e-9,ib=above?b[1]>=zc-1e-9:b[1]<=zc+1e-9;
  if(ia)o.push(a);if(ia!==ib){var t=(zc-a[1])/(b[1]-a[1]);if(t>1e-9&&t<1-1e-9)o.push([a[0]+(b[0]-a[0])*t,zc]);}}return o;}
function extrude(P,hw){var Q=[];P.forEach(function(p){var q=Q[Q.length-1];if(!q||Math.hypot(p[0]-q[0],p[1]-q[1])>1e-6)Q.push(p);});
  return prismRings(Q.map(function(p){return[p[0],hw(p[0],p[1]),p[1]];}),Q.map(function(p){return[p[0],-hw(p[0],p[1]),p[1]];}));}
function hull2d(pts){var p=pts.slice().sort(function(a,b){return a[0]-b[0]||a[1]-b[1];}),lo=[],up=[],i;
  function cr(o,a,b){return(a[0]-o[0])*(b[1]-o[1])-(a[1]-o[1])*(b[0]-o[0]);}
  for(i=0;i<p.length;i++){while(lo.length>=2&&cr(lo[lo.length-2],lo[lo.length-1],p[i])<=1e-9)lo.pop();lo.push(p[i]);}
  for(i=p.length-1;i>=0;i--){while(up.length>=2&&cr(up[up.length-2],up[up.length-1],p[i])<=1e-9)up.pop();up.push(p[i]);}lo.pop();up.pop();return lo.concat(up);}
function add(a,b){return[a[0]+b[0],a[1]+b[1],a[2]+b[2]];}function mul(a,s){return[a[0]*s,a[1]*s,a[2]*s];}
function norm(a){var l=Math.hypot(a[0],a[1],a[2])||1;return[a[0]/l,a[1]/l,a[2]/l];}
function onPlane(o,u,v,n,a0,a1,b0,b1,t){var A=[[a0,b0],[a1,b0],[a1,b1],[a0,b1]].map(function(q){return add(add(o,mul(u,q[0])),mul(v,q[1]));});return prismRings(A,A.map(function(p){return add(p,mul(n,t));}));}
function inPoly(P,x,y){var c=false;for(var i=0,j=P.length-1;i<P.length;j=i++){var a=P[i],b=P[j];if(((a[1]>y)!==(b[1]>y))&&(x<(b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0]))c=!c;}return c;}
// ---- surfaces: a flat convex polygon on a piece, used to lay add-on armour and fittings directly onto it
function surfOf(h,f){var pts=f.idx.map(function(i){return h.verts[i];});return mkSurf(pts,f.n);}
function mkSurf(pts,n){var c=[0,0,0];pts.forEach(function(p){c=add(c,p);});c=mul(c,1/pts.length);
  var u=Math.abs(n[2])<0.95?norm(cross3([0,0,1],n)):[1,0,0],v=cross3(n,u);return{pts:pts,n:n,c:c,u:u,v:v};}
function surfs(h,pred){return h.faces.filter(function(f){return pred(f.n,f);}).map(function(f){return surfOf(h,f);});}
function clipSurf(s,axis,val,keepGreater){var o=[],P=s.pts;for(var i=0;i<P.length;i++){var a=P[i],b=P[(i+1)%P.length],ia=keepGreater?a[axis]>=val:a[axis]<=val,ib=keepGreater?b[axis]>=val:b[axis]<=val;
  if(ia)o.push(a);if(ia!==ib){var t=(val-a[axis])/(b[axis]-a[axis]);o.push([a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t]);}}
  o=dedupe(o);return o.length>=3?mkSurf(o,s.n):null;}
function to2(s){return s.pts.map(function(p){var q=sub3(p,s.c);return[dot3(q,s.u),dot3(q,s.v)];});}
function from2(s,q,off){return add(add(add(s.c,mul(s.u,q[0])),mul(s.v,q[1])),mul(s.n,off||0));}
function area2(P){var a=0;for(var i=0;i<P.length;i++){var p=P[i],q=P[(i+1)%P.length];a+=p[0]*q[1]-q[0]*p[1];}return Math.abs(a)/2;}
function clip2(P,a,b,c){var o=[];for(var i=0;i<P.length;i++){var p=P[i],q=P[(i+1)%P.length],ip=a*p[0]+b*p[1]<=c,iq=a*q[0]+b*q[1]<=c;
  if(ip)o.push(p);if(ip!==iq){var t=(c-a*p[0]-b*p[1])/(a*(q[0]-p[0])+b*(q[1]-p[1]));o.push([p[0]+(q[0]-p[0])*t,p[1]+(q[1]-p[1])*t]);}}return o;}
function rect2(P,x0,x1,y0,y1){return clip2(clip2(clip2(clip2(P,1,0,x1),-1,0,-x0),0,1,y1),0,-1,-y0);}
function shrink2(P,d){var c=[0,0];P.forEach(function(p){c[0]+=p[0]/P.length;c[1]+=p[1]/P.length;});
  return P.map(function(p){var dx=p[0]-c[0],dy=p[1]-c[1],l=Math.hypot(dx,dy)||1,k=Math.max(0,l-d)/l;return[c[0]+dx*k,c[1]+dy*k];});}
function slab(s,P2,t,base){var A=P2.map(function(q){return from2(s,q,base||0);});return prismRings(A,A.map(function(p){return add(p,mul(s.n,t));}));}
function wrapSurf(s,t,inset){var P2=shrink2(to2(s),inset||0);return area2(P2)>0.005?slab(s,P2,t):null;}
function gridSurf(s,cell,gap,t,inset,minFrac){var P2=shrink2(to2(s),inset||0),out=[];if(area2(P2)<0.01)return out;
  var x0=1e9,x1=-1e9,y0=1e9,y1=-1e9;P2.forEach(function(p){x0=Math.min(x0,p[0]);x1=Math.max(x1,p[0]);y0=Math.min(y0,p[1]);y1=Math.max(y1,p[1]);});
  var nx=Math.max(1,Math.round((x1-x0)/cell)),ny=Math.max(1,Math.round((y1-y0)/cell)),cx=(x1-x0)/nx,cy=(y1-y0)/ny;
  for(var i=0;i<nx;i++)for(var j=0;j<ny;j++){var c=rect2(P2,x0+i*cx+gap/2,x0+(i+1)*cx-gap/2,y0+j*cy+gap/2,y0+(j+1)*cy-gap/2);
    if(c.length>=3&&area2(c)>=(minFrac||0.45)*(cx-gap)*(cy-gap))out.push(slab(s,c,t));}return out;}
function mountSurf(s,uf,vf,w,h,t){var P2=to2(s),x0=1e9,x1=-1e9,y0=1e9,y1=-1e9;P2.forEach(function(p){x0=Math.min(x0,p[0]);x1=Math.max(x1,p[0]);y0=Math.min(y0,p[1]);y1=Math.max(y1,p[1]);});
  var cx=x0+(x1-x0)*uf,cy=y0+(y1-y0)*vf;
  for(var k=0;k<5;k++){var r=[[cx-w/2,cy-h/2],[cx+w/2,cy-h/2],[cx+w/2,cy+h/2],[cx-w/2,cy+h/2]];
    if(r.every(function(q){return inPoly(P2,q[0],q[1]);}))return{hull:slab(s,r,t),at:function(a,b,off){return from2(s,[cx+a,cy+b],off);},s:s};
    w*=0.8;h*=0.8;cx=cx*0.85;cy=cy*0.85;}return null;}

function build(d,opt){opt=opt||{};['L','wl','Hr','rdW','rx','tlR','twW','dl','glL','nr','trw'].forEach(function(k){if(!isFinite(d[k]))throw new Error('build: '+k+' is not a number');});
  var v=absolute(d),tier=d.tier||0,parts=[],internals=[],checks=[];
  function P(slot,name,h,extra){var o={slot:slot,name:name,hull:h};if(extra)for(var k in extra)o[k]=extra[k];parts.push(o);return o;}
  function C(ok,msg){checks.push({ok:ok,msg:msg});}
  var L=v.L,W=v.W,Hr=v.Hr,cl=v.cl,trw=v.trw,rr=v.rr;
  var Wi=W-2*trw-0.06,zt=2*rr+0.07,zs=Math.max(zt+0.06,cl+0.32);
  if(Hr<zs+0.4){C(false,'Hull roof raised to '+(zs+0.4).toFixed(2)+' m to clear the tracks');Hr=zs+0.4;}
  // ---- hull regions along x
  var engFront=v.eng==='front',dlen=v.dl*L,Hd=Hr+v.ds;
  var nzRaw=v.nz,nz=clamp(nzRaw,cl+0.25,Hr-0.12);
  var xg0=L-(Hr-nz)*Math.tan(v.uf*DEG),xg=Math.max(0.55*L,xg0);
  var regions;
  if(!engFront){var xd=Math.min(dlen,xg-1.4);regions=[{x0:0,x1:xd,top:Hd,kind:'deck'},{x0:xd,x1:xg,top:Hr,kind:'crew'}];}
  else{var xd2=Math.max(0.42*L,xg-Math.max(dlen-(L-xg),0.6));regions=[{x0:0,x1:xd2,top:Hr,kind:'crew'},{x0:xd2,x1:xg,top:Hd,kind:'deck'}];}
  var Hg=regions[regions.length-1].top;
  if(Hg!==Hr){xg=Math.max(0.55*L,L-(Hg-nz)*Math.tan(v.uf*DEG));regions[regions.length-1].x1=xg;}
  var xlb=Math.max(xg+0.05,L-(nz-cl)*Math.tan(v.lf*DEG));
  function roof(x){if(x>=xg){if(HG.bulge>0.01){var bX=xg+(L-xg)*clamp(HG.bulgePos,0.25,0.75),bZ=Hg+(nz-Hg)*clamp(HG.bulgePos,0.25,0.75)+clamp(HG.bulge,0,0.15);return x<=bX?Hg+(bZ-Hg)*(x-xg)/(bX-xg):bZ+(nz-bZ)*(x-bX)/(L-bX);}return Hg+(nz-Hg)*(x-xg)/(L-xg);}for(var i=0;i<regions.length;i++)if(x>=regions[i].x0-1e-9&&x<=regions[i].x1+1e-9)return regions[i].top;return regions[0].top;}
  var crewR=regions.filter(function(r){return r.kind==='crew';})[0],deckR=regions.filter(function(r){return r.kind==='deck';})[0];
  // ---- hull pieces: each region profile split at the sponson line; lower part between the tracks, upper part full width
  var HG=Object.assign({bulge:0,bulgePos:0.5,rearLow:0.28,rearTop:0.05,rearRun:0.06,fenderBoxes:0,boxSeed:1},v.hg||{});
  regions.forEach(function(rg,i){
    var poly=i===0?[[0,cl+HG.rearLow],[0,rg.top-HG.rearTop],[HG.rearRun,rg.top],[rg.x1,rg.top],[rg.x1,cl],[0.4,cl]]:[[rg.x0,cl],[rg.x0,rg.top],[rg.x1,rg.top],[rg.x1,cl]];
    var lo=clip(poly,zs,false),up=clip(poly,zs,true),slot=rg.kind==='deck'?'deck':'crew';
    if(lo.length>=3)P('chassis','lower hull '+rg.kind,extrude(lo,function(){return Wi/2;}));
    if(up.length>=3)P(slot,(rg.kind==='deck'?'engine deck':'fighting compartment'),extrude(up,function(){return W/2;}));
    if(i>0){var a=regions[i-1].top,b=rg.top;if(Math.abs(a-b)>0.01){}}
  });
  var bpX=xg+(L-xg)*clamp(HG.bulgePos,0.25,0.75),bpZ=Hg+(nz-Hg)*clamp(HG.bulgePos,0.25,0.75)+clamp(HG.bulge,0,0.15);
  var fpoly=HG.bulge>0.01?[[xg,cl],[xg,Hg],[bpX,bpZ],[L,nz],[xlb,cl]]:[[xg,cl],[xg,Hg],[L,nz],[xlb,cl]],flo=clip(fpoly,zs,false),fup=clip(fpoly,zs,true);
  var fwHalf=function(x){return W/2+(v.fw*W/2-W/2)*clamp((x-xg)/(L-xg),0,1);};
  if(fup.length>=3)P('front','upper front plate',extrude(fup,function(x){return fwHalf(x);}));
  if(flo.length>=3)P('front','lower front plate',extrude(flo,function(){return Wi/2;}));
  var xus=nz>=zs?L:xg+(Hg-zs)/(Hg-nz)*(L-xg);           // where the sponson ends at the front
  // ---- running gear
  var rs=Math.max(rr*0.9,0.28),zi=Math.min(zs-rs-0.05,rr+0.25),lfpX=function(z){return xlb+(z-cl)*(L-xlb)/Math.max(nz-cl,1e-3);};
  var xRear=rs+0.03,xFront=Math.min(L-rs*0.55,(zi<nz?lfpX(zi):L)+rs*0.35);
  var n=Math.round(v.nr),x0=xRear+rs+rr*0.3,x1=xFront-rs-rr*0.3,pitch=(x1-x0)/(n-1),rre=rr;
  if(pitch<2*rr+0.05){rre=(pitch-0.05)/2;C(rre>rr*0.85,'Road wheels shrunk to '+(rre*2).toFixed(2)+' m diameter so '+n+' fit');}
  var yo=W/2,yi=W/2-trw;
  [1,-1].forEach(function(sd){var ring=[],nm=sd>0?'left':'right';
    for(var i=0;i<n;i++){var cx=x0+pitch*i;P('gear','road wheel '+nm+' '+(i+1),cylY(cx,rre,rre,sd*(yi+0.04),sd*(yo+0.03),12));ring.push([cx,rre,rre]);}
    var sprX=v.sp==='front'?xFront:xRear,idlX=v.sp==='front'?xRear:xFront;
    P('gear','sprocket '+nm,cylY(sprX,zi,rs,sd*(yi+0.03),sd*(yo+0.04),14));P('gear','idler '+nm,cylY(idlX,zi,rs*0.92,sd*(yi+0.06),sd*(yo+0.02),12));
    ring.push([sprX,zi,rs],[idlX,zi,rs*0.92]);
    var nrt=Math.round(v.rt),zr=zs-0.13;
    for(i=0;i<nrt;i++){var xr=x0+(x1-x0)*(i+0.5)/nrt;P('gear','return roller '+nm+' '+(i+1),cylY(xr,zr,0.09,sd*(yi+0.08),sd*(yo-0.06),8),{detail:true});ring.push([xr,zr,0.09]);}
    var p2=[];ring.forEach(function(c){for(var k=0;k<12;k++){var a=k/12*2*Math.PI;p2.push([c[0]+(c[2]+0.05)*Math.cos(a),Math.max(0,c[1]+(c[2]+0.05)*Math.sin(a))]);}});
    var h2d=hull2d(p2);P('gear','track '+nm,prismRings(h2d.map(function(p){return[p[0],sd*yi,p[1]];}),h2d.map(function(p){return[p[0],sd*yo,p[1]];})));
    // ---- skirts hang from the sponson side and start where the front plate meets the sponson line
    var sk=v.sk;if(sk==='none')return;
    var top=Math.min(Hr-0.06,zs+0.22),xf=Math.min(xus,xFront+rs*0.6),xb=Math.max(xRear-rs*0.2,0.05),bot=sk==='rubber'?zs-0.32:Math.max(rre*1.15,zi-rs*0.4);
    var thin=sk==='rubber'?0.015:0.03,ys=sd*(yo+0.012);
    function panel(xa,xbb,t,rake){var pts=[[xbb,top],[xa,top],[xa-rake,bot],[xbb,bot]],o2=[];pts.forEach(function(p){o2.push([p[0],ys,p[1]],[p[0],ys+sd*t,p[1]]);});return hull(o2);}
    if(sk==='rubber'||sk==='plate'&&tier===0){P('skirt','skirt '+nm,panel(xf,xb,thin,0.25));return;}
    var len=xf-xb,np=Math.max(3,Math.round(len/(tier>=2?0.9:1.25))),pl=len/np;
    for(i=0;i<np;i++){var xa=xf-i*pl,xbb=xa-pl+0.02,heavy=sk==='heavyfront'&&i<Math.max(2,Math.round(np*0.38));
      P('skirt',(heavy?'armoured skirt ':'skirt ')+nm+' '+(i+1),panel(xa,xbb,heavy?0.11:thin,i===0?0.3:0));}
  });
  // ---- add-on front armour, laid onto the upper front plate's own faces
  var ufp=parts.filter(function(p){return p.name==='upper front plate';})[0],app=(v.tg&&v.tg.hullApp)||v.app,hlay=(v.tg&&v.tg.hullLayers)||1,ecell=(v.tg&&v.tg.eraCell)||0.4;
  if(ufp){var ufs=surfs(ufp.hull,function(n){return n[0]>0.3&&n[2]>0.15;});
    if(app==='era')ufs.forEach(function(s){gridSurf(s,ecell,0.035,0.09,0.12).forEach(function(h){P('front','ERA block',h,{detail:true});});});
    if(app==='module')ufs.forEach(function(s){var c=clipSurf(s,0,xg+0.25,true);if(!c)return;var h=wrapSurf(c,0.16,0.1);if(!h)return;P('front','add-on front module',h);
      for(var k=1;k<hlay;k++){var top=surfs(h,function(n){return n[0]>0.3&&n[2]>0.15;})[0];if(!top)break;h=wrapSurf(top,0.1,0.12);if(!h)break;P('front','add-on front module',h);}});}
  if(v.tg&&v.tg.skirtEra)parts.filter(function(p){return p.slot==='skirt'&&/armoured/.test(p.name);}).forEach(function(p){
    surfs(p.hull,function(n){return Math.abs(n[1])>0.9;}).forEach(function(s){if(s.n[1]*s.c[1]>0)gridSurf(s,ecell,0.03,0.08,0.04).forEach(function(h){P('skirt','skirt ERA',h,{detail:true});});});});
  // ---- engine deck details
  if(deckR&&tier>=1){var gx0=deckR.x0+0.25,gx1=deckR.x1-0.25,ng=tier>=2?3:2,gl=(gx1-gx0)/ng;
    for(i=0;i<ng;i++)P('deck','grille',box(gx0+i*gl+0.05,gx0+(i+1)*gl-0.05,-W/2+0.35,W/2-0.35,deckR.top,deckR.top+0.025),{detail:true});}
  if(!engFront){P('deck','exhaust',box(-0.06,0,-W/2+0.25,-W/2+0.75,Hd-0.4,Hd-0.12),{detail:true});}
  else P('deck','rear door',box(-0.04,0,-0.45,0.45,cl+0.35,Hr-0.15),{detail:true});
  // ---- turret: ring, seat, shell, bustle, gun
  var R=v.rd/2,xr=L-v.rx*L,seat=0,lowR=1e9,i;
  for(i=0;i<=10;i++){var rx_=xr-R+2*R*i/10,h=roof(rx_);seat=Math.max(seat,h);lowR=Math.min(lowR,h);}
  C(v.rd<=W-0.35,'Turret ring '+v.rd.toFixed(2)+' m on a '+W.toFixed(2)+' m hull'+(v.rd<=W-0.35?'':': too wide for the roof'));
  C(seat-lowR<0.06,seat-lowR<0.06?'Turret ring sits on a flat roof':'Turret ring crosses a '+((seat-lowR)*100).toFixed(0)+' cm step in the roof');
  if(crewR){var inC=xr-R>=crewR.x0-0.15&&xr+R<=Math.max(crewR.x1,xg)+0.3;C(inC,inC?'Turret ring is over the fighting compartment':'Turret ring reaches over the engine bay');}
  // ---- turret: core shell, then armour and fittings laid onto its faces so nothing floats
  var G=Object.assign({rearW:0.95,rearCh:0.15,tumble:v.tf==='unmanned'?0.2:0.08,rec:v.tf==='unmanned'?0.32:0.25,roofDrop:0,cheek:v.tf==='wedge'?'wedge':'flush',wedgeDepth:0.55,
     sideMod:0,sideModLen:0.55,sideEra:0,mantlet:v.tf==='dome'?'round':v.tf==='unmanned'?'slot':'block',smoke:0,bustle:v.bu==='ammo'?'box':'rack',eraCell:0.4,hullApp:v.app,hullLayers:1,
     domeP:0.8,domeTop:0.62,domeMid:0.93,rws:tier>=2?1:0,sightU:0,cupola:tier===0,antenna:tier>=1?1:0,skirtEra:0,cheekT:0.16},v.tg||{});
  var tf=v.tf,tl=v.tl,tw=Math.min(v.tw,W),th=v.th,ca=v.ca*DEG,xf=xr+(tf==='unmanned'?0.5:0.58)*tl,xb=xf-tl,topPoly,core,roofAt,tpieces=null,xGF=null;
  var g={block:0.36,narrow:0.28,slot:0.24,round:0.33}[G.mantlet]||0.34;
  var mz=tf==='dome'?0.5:tf==='unmanned'?0.48:0.55,zg=seat+th*mz,hwAtt;
  if(tf==='dome'){var xc=xr+0.06*tl;
    function ring2(sc,z,xs){var o=[];for(var k=0;k<16;k++){var a=k/16*2*Math.PI,cx=Math.cos(a),cy=Math.sin(a),px=cx>0?Math.pow(cx,G.domeP):-Math.pow(-cx,1.25);o.push([xs+px*tl/2*sc,cy*tw/2*sc,z]);}return o;}
    var r0=ring2(1,seat,xc),r1=ring2(G.domeMid,seat+th*0.5,xc-0.05),r2=ring2(G.domeTop,seat+th,xc-0.2);
    core=hull(r0.concat(r1,r2));
    topPoly=r2.map(function(p){return[p[0],p[1]];});roofAt=function(){return seat+th;};xb=xc-tl/2;xf=xc+tl/2*0.92;hwAtt=tw*0.28;}
  else if(G.st&&G.st.length>=2){
    var ST=G.st.map(function(q){return{x:xb+q[0]*tl,hb:q[1]*tw/2,ht:Math.min(q[2],q[1])*tw/2,zt:seat+q[3]*th};});
    for(var k=1;k<ST.length;k++)if(ST[k].x<ST[k-1].x+0.05)ST[k].x=ST[k-1].x+0.05;
    var chm=clamp(G.chamfer||0,0,0.2);
    var secT=function(q,zb){var ch=Math.min(chm,q.ht*0.4,(q.zt-zb)*0.3);return[[q.x,q.hb,zb],[q.x,-q.hb,zb],[q.x,q.ht,q.zt-ch],[q.x,-q.ht,q.zt-ch],[q.x,q.ht-ch,q.zt],[q.x,-(q.ht-ch),q.zt]];};
    tpieces=[];for(k=0;k<ST.length-1;k++)tpieces.push(hull(secT(ST[k],seat).concat(secT(ST[k+1],seat))));
    roofAt=function(x){if(x<=ST[0].x)return ST[0].zt;for(var k=0;k<ST.length-1;k++)if(x<=ST[k+1].x){var t=(x-ST[k].x)/(ST[k+1].x-ST[k].x);return ST[k].zt+(ST[k+1].zt-ST[k].zt)*t;}return ST[ST.length-1].zt;};
    topPoly=ST.map(function(q){return[q.x,Math.max(0.08,(q.ht-chm)*0.9)];}).concat(ST.slice().reverse().map(function(q){return[q.x,-Math.max(0.08,(q.ht-chm)*0.9)];}));
    hwAtt=Math.min(ST[0].hb,ST[0].ht)-0.03;xf=ST[ST.length-1].x;
    var fst=ST[ST.length-1],gf=ST.filter(function(q){return q.hb>=0.5;}).pop()||fst;xGF=gf.x;g=Math.min(g,Math.max(0.12,fst.hb-0.05));zg=Math.max(seat+0.25,Math.min(zg,gf.zt-0.2));core=null;}
  else{var cut=(tw/2-g)*Math.tan(ca),hwR=tw/2*clamp(G.rearW,0.6,1),rc=Math.min(G.rearCh,hwR*0.5),rec=th*G.rec,tum=G.tumble;
    var base=[[xf,g],[xf-cut,tw/2],[xb+rc,hwR],[xb,hwR-rc],[xb,-(hwR-rc)],[xb+rc,-hwR],[xf-cut,-tw/2],[xf,-g]];
    roofAt=function(x){return seat+th-G.roofDrop*clamp((xf-x)/tl,0,1);};
    var topP=base.map(function(p){var x=p[0],y=p[1];if(x>xf-cut-0.01)x-=rec;y=y>0?Math.max(y-tum,0.05):Math.min(y+tum,-0.05);return[x,y];});
    var A=base.map(function(p){return[p[0],p[1],seat];}),B=topP.map(function(p){return[p[0],p[1],roofAt(p[0])];});
    core=hull(A.concat(B));topPoly=topP;hwAtt=hwR-rc-0.03;}
  var TP=tpieces||[core];TP.forEach(function(h){P('turret','turret shell',h);});
  // only faces on the outside of the turret count (not the joins between lofted sections)
  function exposed(q){var p=add(q.c,mul(q.n,0.03));return!TP.some(function(h){return TG.inside(h,p,-0.005);});}
  var fronts=[],sides0=[];var xFrontZone=xf-(xf-xb)*0.45;TP.forEach(function(h){fronts=fronts.concat(surfs(h,function(n){return n[0]>0.3&&n[2]<0.55;}).filter(function(q){return exposed(q)&&q.c[0]>xFrontZone;}));sides0=sides0.concat(surfs(h,function(n){return Math.abs(n[1])>0.75&&n[2]<0.6;}).filter(exposed));});
  var cheeks=[];
  [1,-1].forEach(function(sd){fronts.forEach(function(s){var c=clipSurf(s,1,sd*(g+0.04),sd>0);if(c&&area2(to2(c))>0.03)cheeks.push({s:c,sd:sd});});});
  var sides=sides0.map(function(q){return{s:q,sd:Math.sign(q.n[1])};});
  var cheekT=G.cheekT*(tier>=2?1.25:1);
  // one solid add-on per side, hugging every cheek face on that side (cleaner than a plate per small face)
  function cheekCap(sd,t,name){var pts=[];cheeks.forEach(function(c){if(c.sd===sd)c.s.pts.forEach(function(p){pts.push(p);});});if(pts.length<3)return;
    var zmin=1e9,zmax=-1e9;pts.forEach(function(p){zmin=Math.min(zmin,p[2]);zmax=Math.max(zmax,p[2]);});
    var out=pts.map(function(p){var f=(p[2]-zmin)/(zmax-zmin+1e-9);return[p[0]+t*(1-0.35*f),p[1]+sd*t*0.15,Math.max(zmin+0.04,p[2]-0.03)];});
    P('turret',name,hull(pts.concat(out)));}
  if(G.cheek==='block')[1,-1].forEach(function(sd){cheekCap(sd,cheekT,'cheek armour');});
  if(G.cheek==='module'){[1,-1].forEach(function(sd){cheekCap(sd,cheekT*1.6,'cheek module');});
    sides.forEach(function(sd){var c=clipSurf(sd.s,0,xf-tl*0.45,true);if(c){var h=wrapSurf(c,0.12,0.04);if(h)P('turret','side module',h);}});}
  if(G.cheek==='wedge'||G.cheek==='arrow'){var depth=G.cheek==='arrow'?Math.max(0.8,G.wedgeDepth):G.wedgeDepth;
    cheeks.forEach(function(c){var P3=c.s.pts,zmin=1e9,zmax=-1e9;P3.forEach(function(p){zmin=Math.min(zmin,p[2]);zmax=Math.max(zmax,p[2]);});
      var fr=P3.map(function(p){var f=clamp((Math.abs(p[1])-g)/(tw/2-g),0,1),dx=depth*(0.12+0.88*(1-f)),dz=(p[2]-zmin)/(zmax-zmin+1e-9)*(zmax-zmin)*(G.cheek==='arrow'?0.45:0.2);return[p[0]+dx,p[1],p[2]-dz];});
      P('turret',G.cheek==='arrow'?'arrowhead armour':'spaced wedge',hull(P3.concat(fr)));});}
  if(G.cheek==='era')cheeks.forEach(function(c){gridSurf(c.s,G.eraCell,0.035,0.1,0.04).forEach(function(h){P('turret','turret ERA',h,{detail:true});});});
  if(G.sideMod)sides.forEach(function(sd){var c=clipSurf(sd.s,0,xf-tl*G.sideModLen,true);if(c)gridSurf(c,0.7,0.05,0.16,0.05,0.5).forEach(function(h){P('turret','side armour module',h);});});
  if(G.sideEra)sides.forEach(function(sd){var c=clipSurf(sd.s,0,xf-tl*0.5,true);if(c)gridSurf(c,G.eraCell,0.035,0.09,0.06).forEach(function(h){P('turret','side ERA',h,{detail:true});});});
  var smokeSides=[1,-1].map(function(sg){var best=null,ba=0;sides.forEach(function(q){if(q.sd!==sg)return;var a=area2(to2(q.s))*(q.s.c[0]>xb+(xf-xb)*0.3?1:0.2);if(a>ba){ba=a;best=q;}});return best;}).filter(Boolean);
  if(G.smoke>0)smokeSides.forEach(function(sd){var m=mountSurf(sd.s,0.8,0.7,0.1*G.smoke+0.1,0.2,0.05);if(!m)return;P('turret','smoke launcher mount',m.hull,{detail:true});
    for(var k=0;k<G.smoke;k++){var o=m.at(-0.05*G.smoke+0.1*k+0.05,0,0.05),dir=norm(add(m.s.n,[0.25,0,0.55]));P('turret','smoke tube',cylAxis(o,add(o,mul(dir,0.22)),0.04,6),{detail:true});}});
  // bustle, attached to the rear face
  var bl=v.bl,bu=v.bu,bst=G.bustle;
  var bustleBox=null,bY=clamp(v.buY||0,-hwAtt*0.25,hwAtt*0.25),bW=clamp(v.buW||1,0.75,1.15),bH=clamp(v.buH||1,0.8,1.15),bZ=v.buZ||0,bz0=null;
  if(bu!=='none'&&bl>0.05){var bx0=xb-bl,deckUnder=0;bz0=seat+0.12+Math.max(0,bZ);for(i=0;i<=6;i++)deckUnder=Math.max(deckUnder,roof(clamp(bx0+bl*i/6,0,L)));
    if(bz0<deckUnder+0.05){bz0=deckUnder+0.05;}C(bz0<seat+th*0.6,bz0<seat+th*0.6?'Bustle clears the engine deck':'Bustle had to be lifted '+((bz0-seat-0.12)*100).toFixed(0)+' cm over a tall deck');
    C(bx0>-0.5,bx0>-0.5?'Bustle stays within '+Math.max(0,-bx0).toFixed(2)+' m of the hull rear':'Bustle hangs '+(-bx0).toFixed(2)+' m past the hull rear');
    var rTop=(tf==='dome'?seat+th*0.62:roofAt(xb))-0.03,bwMax=2*(hwAtt-Math.abs(bY));
    if(bu==='ammo'&&G.bst&&G.bst.length>=2&&bst!=='basket'&&bst!=='rack'){
      var rt0=roofAt(xb)-0.02,BS=G.bst.map(function(q){var hb=Math.min(q[1]*tw/2,hwAtt-Math.abs(bY)),ht=Math.min(q[2]*tw/2,hb);return{x:bx0+q[0]*bl,hb:hb,ht:ht,zt:Math.min(seat+q[3]*th,rt0),zb:Math.max(bz0,seat+q[4]*th)};});
      BS[BS.length-1].x=xb+0.06;BS.forEach(function(q){if(q.zt<q.zb+0.3)q.zt=Math.min(rt0,q.zb+0.3);});
      for(var k2=1;k2<BS.length;k2++)if(BS[k2].x<BS[k2-1].x+0.05)BS[k2].x=BS[k2-1].x+0.05;
      var bch=Math.min(clamp(G.chamfer||0,0,0.15),0.1),secB=function(q){var ch=Math.min(bch,q.ht*0.3,(q.zt-q.zb)*0.25),zb2=q.zb+0.06;
        return[[q.x,bY+q.hb-0.04,q.zb],[q.x,bY-q.hb+0.04,q.zb],[q.x,bY+q.hb,zb2],[q.x,bY-q.hb,zb2],[q.x,bY+q.ht,q.zt-ch],[q.x,bY-q.ht,q.zt-ch],[q.x,bY+q.ht-ch,q.zt],[q.x,bY-(q.ht-ch),q.zt]];};
      var bpieces=[];for(k2=0;k2<BS.length-1;k2++){var bh=hull(secB(BS[k2]).concat(secB(BS[k2+1])));bpieces.push(bh);P('bustle','ammunition bustle',bh);}
      var mhw=1e9,mz0=-1e9,mz1=1e9;BS.forEach(function(q){mhw=Math.min(mhw,q.hb,q.ht-bch);mz0=Math.max(mz0,q.zb+0.06);mz1=Math.min(mz1,q.zt-bch);});
      bustleBox={x0:bx0+0.12,x1:xb-0.02,y0:bY-mhw*0.9+0.03,y1:bY+mhw*0.9-0.03,z0:mz0+0.03,z1:mz1-0.05};
      if(tier>=2)bpieces.forEach(function(h){surfs(h,function(n){return n[2]>0.9;}).forEach(function(q){var w=wrapSurf(q,0.02,0.12);if(w)P('bustle','blow-off panel',w,{detail:true});});});}
    else if(bu==='ammo'){var bw=Math.min(tw*0.84*bW,bwMax),bt=Math.min(bz0+(rTop-bz0)*bH,rTop),tr=bst==='taper'?0.78:0.92,tz2=bst==='taper'?bz0+(bt-bz0)*0.75:bt-0.04;
      function bx(xa,xbk,w0,w1,ztop0,ztop1,zb){return hull([[xa,bY+w0/2,zb],[xa,bY-w0/2,zb],[xbk+0.1,bY+w1/2,zb],[xbk+0.1,bY-w1/2,zb],[xbk,bY+w1/2*0.97,zb+0.1],[xbk,bY-w1/2*0.97,zb+0.1],
        [xa,bY+w0/2,ztop0],[xa,bY-w0/2,ztop0],[xbk,bY+w1/2,ztop1],[xbk,bY-w1/2,ztop1]]);}
      var bhw=Math.min(bw,bw*tr)/2-0.06,bzTop=(bst==='stepped'?bz0+(bt-bz0)*0.62:Math.min(bt,tz2))-0.05;bustleBox={x0:bx0+0.12,x1:xb-0.02,y0:bY-bhw,y1:bY+bhw,z0:bz0+0.04,z1:bzTop};
      if(bst==='stepped'){var zm=bz0+(bt-bz0)*0.62;P('bustle','ammunition bustle',bx(xb+0.04,bx0,bw,bw*0.95,zm,zm,bz0));P('bustle','bustle upper box',bx(xb+0.04,xb-bl*0.55,bw*0.92,bw*0.9,bt,bt-0.03,zm-0.01));}
      else P('bustle','ammunition bustle',bx(xb+0.04,bx0,bw,bw*tr,bt,tz2,bz0));
      if(tier>=2){var bpz=bst==='stepped'?bt:Math.min(bt,tz2);P('bustle','blow-off panels',box(xb-bl*0.5,xb-0.08,bY-bw*0.3,bY+bw*0.3,bpz-0.04,bpz+0.015),{detail:true});}}
    else{var rw=Math.min(tw*0.9*bW,bwMax+0.3),rh=0.35*bH,y0=bY-rw/2,y1=bY+rw/2,walls=bst==='basket';
      P('bustle','rack floor',box(bx0,xb+0.05,y0,y1,bz0,bz0+0.04));P('bustle','rack rail rear',box(bx0,bx0+(walls?0.03:0.04),y0,y1,bz0,bz0+rh),{detail:true});
      [y0,y1].forEach(function(yy){P('bustle',walls?'basket wall':'rack rail',box(bx0,xb+0.05,yy-0.015,yy+0.015,bz0,bz0+rh),{detail:true});});
      var nb=Math.max(1,Math.round(rw/0.7));for(var q=0;q<nb;q++){var by0=y0+0.06+q*(rw-0.12)/nb,by1=by0+(rw-0.12)/nb-0.05;if(((q*7+Math.round(bl*100))%3)!==0)P('bustle','stowage box',box(bx0+0.06,Math.min(xb-0.02,bx0+0.06+bl*0.7),by0,by1,bz0+0.04,bz0+0.04+rh*0.85),{detail:true});}}}
  // gun and mantlet
  var cal=v.cal/1000,rb=cal*0.9,xMF=xGF!==null?xGF:xf,xt=xMF-(tf==='dome'?0.45:Math.max(tf==='unmanned'?0.4:0.3,G.rec*(zg-seat+cal*2.3)+0.08)),tip=xt+v.glen;
  if(G.mantlet==='round')P('gun','mantlet',cylX(0,zg,0.3,xMF-0.35,xMF+0.12,12));
  else if(G.mantlet==='slot')P('gun','gun slot cover',box(xMF-0.25,xMF+0.1,-0.22,0.22,zg-0.22,zg+0.18));
  else{var mw=clamp((g-0.04)*(v.mantW||1),0.18,Math.max(0.2,g-0.02)),mlen=G.mantlet==='narrow'?0.4:0.3;P('gun','mantlet',box(xMF-0.05,xMF+mlen-0.05,-mw,mw,zg-0.28,zg+0.24));}
  P('gun','barrel',cylX(0,zg,rb,xt,tip,10));
  P('gun','fume extractor',cylX(0,zg,rb*1.55,xt+v.glen*0.42,xt+v.glen*0.42+0.55,10),{detail:true});
  if(tier>=2)P('gun','thermal sleeve band',cylX(0,zg,rb*1.2,xt+v.glen*0.75,xt+v.glen*0.75+0.12,10),{detail:true});
  var dep=90;if(!isFinite(xt)||!isFinite(tip))throw new Error('build: non-finite gun position');for(var x=xt+0.3;x<=Math.min(tip,L+0.5);x+=0.05){var h2=x<=L?roof(x):0;dep=Math.min(dep,Math.atan2(zg-rb-h2-0.03,x-xt)/DEG);}
  C(dep>=5,'Gun depression over the front plate: '+dep.toFixed(1)+'°'+(dep>=5?'':' (real tanks manage 5–10°)'));
  C(true,'Gun overhang past the nose: '+Math.max(0,tip-L).toFixed(2)+' m');
  // roof fittings, inside the turret top outline and seated on the roof height at that point
  var tc=[0,0];topPoly.forEach(function(p){tc[0]+=p[0]/topPoly.length;tc[1]+=p[1]/topPoly.length;});
  function onTop(fx,fy,rad){var x=tc[0]+fx,y=tc[1]+fy;rad=rad||0;var ok=[[0,0],[rad,rad],[rad,-rad],[-rad,rad],[-rad,-rad]].every(function(o){return inPoly(topPoly,x+o[0],y+o[1]);});return ok?[x,y]:null;}
  var ext=[1e9,-1e9,1e9,-1e9];topPoly.forEach(function(p){ext[0]=Math.min(ext[0],p[0]);ext[1]=Math.max(ext[1],p[0]);ext[2]=Math.min(ext[2],p[1]);ext[3]=Math.max(ext[3],p[1]);});
  var hx=(ext[1]-ext[0])/2,hy=(ext[3]-ext[2])/2,su=G.sightU||0;
  function seatZ(x,y,r){var z=-1e9;[[0,0],[r,r],[r,-r],[-r,r],[-r,-r]].forEach(function(o){z=Math.max(z,roofAt(x+o[0]));});return z-0.01;}
  if(tf!=='unmanned'){var cr=G.cupola?0.32:0.2,cp=onTop((-0.15+su)*hx,0.45*hy,cr);if(cp){var cz=seatZ(cp[0],cp[1],cr);P('turret',G.cupola?'commander cupola':'commander sight',cylZ(cp[0],cp[1],cr,cz,cz+(G.cupola?0.18:0.38),10),{detail:true});}
    var gp=onTop((0.45-su*0.5)*hx,-0.5*hy,0.22);if(gp&&tier>=1){var gz=seatZ(gp[0],gp[1],0.22);P('turret','gunner sight',box(gp[0]-0.22,gp[0]+0.22,gp[1]-0.17,gp[1]+0.17,gz,gz+0.28),{detail:true});}
    var lp=onTop(-0.2*hx,-0.45*hy,0.3);if(lp&&v.crew>=4){var lz=seatZ(lp[0],lp[1],0.3);P('turret','loader hatch',box(lp[0]-0.3,lp[0]+0.3,lp[1]-0.28,lp[1]+0.28,lz,lz+0.06),{detail:true});}}
  else{[[0.2,0.4,0.35],[0.2,-0.4,0.3]].forEach(function(o){var sp=onTop((o[0]+su)*hx,o[1]*hy,0.2);if(sp){var sz=seatZ(sp[0],sp[1],0.2);P('turret','sight head',box(sp[0]-0.2,sp[0]+0.2,sp[1]-0.18,sp[1]+0.18,sz,sz+o[2]),{detail:true});}});}
  if(G.rws){var wp=onTop(-0.45*hx,0.15*hy,0.25);if(wp){var wz=seatZ(wp[0],wp[1],0.25);P('turret','remote weapon station',box(wp[0]-0.25,wp[0]+0.25,wp[1]-0.22,wp[1]+0.22,wz,wz+0.3),{detail:true});P('turret','RWS gun',cylX(wp[1],wz+0.2,0.03,wp[0]+0.2,wp[0]+1.1,6),{detail:true});}}
  if(G.antenna){[1,-1].forEach(function(sd){var ap=onTop(-0.75*hx,sd*0.6*hy,0.05);if(ap){var az=seatZ(ap[0],ap[1],0.05);P('turret','antenna',cylZ(ap[0],ap[1],0.012,az,az+1.4,5),{detail:true});}});}
  if(tf==='dome'&&G.cheek==='era'){[1,-1].forEach(function(sd){var ep=onTop(0.6*hx,sd*0.5*hy,0.3);if(ep){var ez=seatZ(ep[0],ep[1],0.3);P('turret','turret ERA',box(ep[0]-0.3,ep[0]+0.25,ep[1]-0.3,ep[1]+0.3,ez,ez+0.12),{detail:true});}});}
  if(HG.fenderBoxes){var tx0=xb-(bl||0)-0.15,tx1=xf+0.15,thw=tw/2+0.08,rnd=HG.boxSeed;
    parts.filter(function(p){return(p.slot==='crew'||p.slot==='deck')&&!p.detail;}).forEach(function(p){surfs(p.hull,function(n){return n[2]>0.95;}).forEach(function(q){
      [0.93,0.07].forEach(function(vf){for(var k=0;k<3;k++){rnd=(rnd*9301+49297)%233280;var uf=0.15+0.7*rnd/233280;rnd=(rnd*9301+49297)%233280;if(rnd/233280<0.45)continue;
        var m=mountSurf(q,uf,vf,0.8,0.36,0.32);if(!m)continue;var cc=m.at(0,0,0);if(cc[0]>tx0&&cc[0]<tx1&&Math.abs(cc[1])-0.2<thw)continue;P('deck','fender stowage box',m.hull,{detail:true});}});});});}
  var solids=parts.filter(function(p){return(p.slot==='chassis'||p.slot==='crew'||p.slot==='deck'||p.slot==='front'||p.slot==='turret'||p.slot==='bustle')&&!p.detail;});
  var meta0={xt:xt,bustleBox:bustleBox,roofAt:roofAt,buY:bY,bz0:(typeof bz0!=='undefined'?bz0:null),zs:zs,xg:xg,seat:seat,zg:zg,xr:xr,xf:xf,xb:xb,regions:regions,Hr:Hr,dep:dep,Wi:Wi,W:W,L:L,cl:cl,tl:tl,tw:tw,th:th,bl:bl,nz:nz,xlb:xlb,Hd:Hd,roof:roof,xRear:xRear,xFront:xFront,rs:rs,zi:zi,x0:x0,x1:x1,rre:rre,
    inside:function(p){for(var k=0;k<solids.length;k++)if(TG.inside(solids[k].hull,p,0.02))return true;return false;}};
  if(opt.internals===false)return{L:L,W:W,parts:parts,internals:[],checks:checks,meta:meta0};
  // ---- internals: each part fitted to the space inside the hull and turret, or reported as not fitting
  solids=parts.filter(function(p){return(p.slot==='chassis'||p.slot==='crew'||p.slot==='deck'||p.slot==='front'||p.slot==='turret'||p.slot==='bustle')&&!p.detail;});
  function inside(p){for(var k=0;k<solids.length;k++)if(TG.inside(solids[k].hull,p,0.02))return true;return false;}
  var floor=cl+0.08,fails=[];
  function fitBox(name,kind,x0,x1,y0,y1,z0,z1){var c=[[x0,y0,z0],[x1,y0,z0],[x0,y1,z0],[x1,y1,z0],[x0,y0,z1],[x1,y0,z1],[x0,y1,z1],[x1,y1,z1]];
    for(var tryz=0;tryz<4;tryz++){if(c.every(inside)){internals.push({name:name,kind:kind,hull:box(x0,x1,y0,y1,z0,z1)});return true;}z1-=0.06;c.forEach(function(p,k){if(k>=4)p[2]=z1;});}
    fails.push(name);return false;}
  var dy=v.drv==='l'?Wi/2-0.38:v.drv==='r'?-(Wi/2-0.38):0;
  if(tf==='unmanned'){[-0.62,0,0.62].forEach(function(y,k){fitBox(['gunner','driver','commander'][k]+' (hull capsule)','crew',xg-0.95,xg-0.2,y-0.27,y+0.27,floor,Hr-0.06);});}
  else fitBox('driver','crew',xg-0.85,xg-0.1,dy-0.3,dy+0.3,floor,Hr-0.06);
  if(v.crew>=4&&tf!=='unmanned'){var ay=v.drv==='l'?-(Wi/2-0.3):v.drv==='r'?Wi/2-0.3:Wi/2-0.25;fitBox('hull ammunition rack','ammo',xg-0.85,xg-0.15,ay-0.22,ay+0.22,floor,zs);}
  var bR=Math.min(R*0.92,Wi/2-0.04),bz=floor+0.05;if(R*0.92>Wi/2-0.04){C(true,'Turret basket ('+(R*1.84).toFixed(2)+' m) is wider than the space between the tracks ('+Wi.toFixed(2)+' m); kept to '+(2*bR).toFixed(2)+' m');}
  internals.push({name:'turret basket',kind:'basket',hull:cylZ(xr,0,bR,bz,seat,16)});
  if(v.al==='carousel')internals.push({name:'carousel autoloader',kind:'ammo',hull:cylZ(xr,0,Math.min(bR,1.0),floor,floor+0.32,18)});
  if(tf!=='unmanned'){var cz0=v.al==='carousel'?floor+0.36:floor+0.15;
    fitBox('gunner','crew',xr+0.15,xr+0.7,-0.75,-0.25,cz0,seat+th*0.65);fitBox('commander','crew',xr-0.6,xr-0.05,0.25,0.75,cz0,seat+th*0.7);
    if(v.crew>=4)fitBox('loader','crew',xr-0.55,xr+0.05,-0.75,-0.2,cz0,seat+th*0.7);}
  if(bu==='ammo'&&bl>0.3)fitBox(v.al==='bustle'?'bustle autoloader':'bustle ammunition','ammo',xb-bl+0.2,xb-0.05,-tw*0.32,tw*0.32,seat+0.22,seat+th*0.72);
  if(deckR){var dx0=deckR.x0+(engFront?0.1:0.35),dx1=deckR.x1-0.12,elen=Math.min(dx1-dx0,1.9);
    var ex0=engFront?dx1-elen:dx0+0.55,ex1=engFront?dx1:Math.min(ex0+elen-0.55,dx1);fitBox('engine','engine',ex0,ex1,-Wi/2*0.85,Wi/2*0.85,floor,deckR.top-0.1);
    var tx0=engFront?Math.max(xg-0.1,ex1-0.05):dx0,tx1=engFront?tx0+0.5:dx0+0.5;if(!engFront)fitBox('transmission','engine',0.12,ex0-0.05,-Wi/2*0.85,Wi/2*0.85,floor,Math.min(deckR.top,Hd)-0.25);
    else fitBox('transmission','engine',xg-0.05,xg+0.45,-Wi/2*0.8,Wi/2*0.8,floor,roof(xg+0.45)-0.12);}
  if(crewR){var fx0=engFront?crewR.x0+0.3:crewR.x0+0.15,fx1=fx0+0.9;[1,-1].forEach(function(sd){fitBox('fuel cell '+(sd>0?'left':'right'),'fuel',fx0,fx1,sd>0?Wi/2+0.03:-W/2+0.06,sd>0?W/2-0.06:-Wi/2-0.03,zs+0.04,Hr-0.06);});}
  fails.forEach(function(f){C(false,f+' did not fit and was left out');});
  return{L:L,W:W,parts:parts,internals:internals,checks:checks,meta:{zs:zs,xg:xg,seat:seat,zg:zg,xr:xr,regions:regions,Hr:Hr,dep:dep}};
}
var api={surfs:surfs,wrapSurf:wrapSurf,gridSurf:gridSurf,prismRings:prismRings,box:box,cylX:cylX,cylY:cylY,cylZ:cylZ,SLOTS:SLOTS,PARAMS:PARAMS,COUP:COUP,PAIRS:PAIRS,Model:Model,build:build,deriv:deriv,absolute:absolute,energy:energy,fit:fit,snap:snap};
if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.ModGen=api;
})(typeof window!=='undefined'?window:this);

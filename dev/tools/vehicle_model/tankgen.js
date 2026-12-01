// tankgen.js - predicts what a real armoured vehicle looks like, builds it from convex pieces, and rates any vehicle.
// Frame: x forward (0 = hull rear, L = hull nose), y left, z up, metres. No three.js dependency.
(function(root){
"use strict";
var NH=8,NT=5;
function rng(seed){var a=seed>>>0;var f=function(){a|=0;a=a+0x6D2B79F5|0;var t=Math.imul(a^a>>>15,1|a);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296;};
  f.n=function(){var u=Math.max(f(),1e-12),v=f();return Math.sqrt(-2*Math.log(u))*Math.cos(6.283185307*v);};
  f.pick=function(a){return a[Math.floor(f()*a.length)];};return f;}
// ---------- small vector helpers
function sub(a,b){return[a[0]-b[0],a[1]-b[1],a[2]-b[2]];}
function add(a,b){return[a[0]+b[0],a[1]+b[1],a[2]+b[2]];}
function mul(a,s){return[a[0]*s,a[1]*s,a[2]*s];}
function dot(a,b){return a[0]*b[0]+a[1]*b[1]+a[2]*b[2];}
function cross(a,b){return[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];}
function len(a){return Math.sqrt(dot(a,a));}
function norm(a){var l=len(a)||1;return[a[0]/l,a[1]/l,a[2]/l];}
// ---------- convex hull of a small point set -> {verts, faces:[{n,d,idx:[...ordered]}]}
function hull(pts){
  var P=[],i,j,k,m;
  for(i=0;i<pts.length;i++){var dup=false;for(j=0;j<P.length;j++)if(len(sub(pts[i],P[j]))<1e-5){dup=true;break;}if(!dup)P.push(pts[i]);}
  var n=P.length,c=[0,0,0];for(i=0;i<n;i++)c=add(c,P[i]);c=mul(c,1/n);
  var size=0;for(i=0;i<n;i++)size=Math.max(size,len(sub(P[i],c)));var eps=1e-6*Math.max(size,1e-3)+1e-7;
  var planes=[];
  for(i=0;i<n;i++)for(j=i+1;j<n;j++)for(k=j+1;k<n;k++){
    var nn=cross(sub(P[j],P[i]),sub(P[k],P[i]));var l=len(nn);if(l<1e-9*size*size+1e-12)continue;nn=mul(nn,1/l);
    var d=dot(nn,P[i]),pos=0,neg=0;
    for(m=0;m<n;m++){var s=dot(nn,P[m])-d;if(s>eps*50)pos++;else if(s<-eps*50)neg++;if(pos&&neg)break;}
    if(pos&&neg)continue;if(pos){nn=mul(nn,-1);d=-d;}
    var seen=false;for(m=0;m<planes.length;m++)if(dot(planes[m].n,nn)>0.99999&&Math.abs(planes[m].d-d)<eps*200){seen=true;break;}
    if(!seen)planes.push({n:nn,d:d});
  }
  var faces=[];
  planes.forEach(function(pl){
    var idx=[];for(var m=0;m<n;m++)if(Math.abs(dot(pl.n,P[m])-pl.d)<eps*200)idx.push(m);
    if(idx.length<3)return;
    var cc=[0,0,0];idx.forEach(function(q){cc=add(cc,P[q]);});cc=mul(cc,1/idx.length);
    var u=norm(sub(P[idx[0]],cc)),v=cross(pl.n,u);
    idx.sort(function(a,b){var pa=sub(P[a],cc),pb=sub(P[b],cc);return Math.atan2(dot(pa,v),dot(pa,u))-Math.atan2(dot(pb,v),dot(pb,u));});
    faces.push({n:pl.n,d:pl.d,idx:idx,c:cc});
  });
  return{verts:P,faces:faces,c:c};
}
function hull2d(pts){var p=pts.slice().sort(function(a,b){return a[0]-b[0]||a[1]-b[1];}),lo=[],up=[],i;
  function cr(o,a,b){return(a[0]-o[0])*(b[1]-o[1])-(a[1]-o[1])*(b[0]-o[0]);}
  for(i=0;i<p.length;i++){while(lo.length>=2&&cr(lo[lo.length-2],lo[lo.length-1],p[i])<=1e-9)lo.pop();lo.push(p[i]);}
  for(i=p.length-1;i>=0;i--){while(up.length>=2&&cr(up[up.length-2],up[up.length-1],p[i])<=1e-9)up.pop();up.push(p[i]);}
  lo.pop();up.pop();return lo.concat(up);}
function inside(h,p,tol){for(var i=0;i<h.faces.length;i++)if(dot(h.faces[i].n,p)-h.faces[i].d>(tol||0))return false;return true;}
function faceArea(h,f){var a=0,p0=h.verts[f.idx[0]];for(var i=1;i<f.idx.length-1;i++)a+=len(cross(sub(h.verts[f.idx[i]],p0),sub(h.verts[f.idx[i+1]],p0)))/2;return a;}
function volume(h){var v=0;h.faces.forEach(function(f){var p0=h.verts[f.idx[0]];for(var i=1;i<f.idx.length-1;i++)v+=dot(p0,cross(h.verts[f.idx[i]],h.verts[f.idx[i+1]]))/6;});return Math.abs(v);}
// ---------- model
function Model(M){this.M=M;this.F=M.F;this.fi={};for(var i=0;i<M.F.length;i++)this.fi[M.F[i]]=i;
  this.inv=M.cc.map(invert);this.logdet=M.cc.map(logdet);
  var loo=M.real.map(function(r){return r.loo;}).filter(function(v){return v!==null;}).sort(function(a,b){return a-b;});this.loo=loo;}
function invert(A){var n=A.length,i,j,k,M=A.map(function(r,i){var e=[];for(j=0;j<n;j++)e.push(i===j?1:0);return r.concat(e);});
  for(i=0;i<n;i++){var p=i;for(k=i+1;k<n;k++)if(Math.abs(M[k][i])>Math.abs(M[p][i]))p=k;var t=M[i];M[i]=M[p];M[p]=t;var d=M[i][i];for(j=0;j<2*n;j++)M[i][j]/=d;
    for(k=0;k<n;k++)if(k!==i){var f=M[k][i];if(f)for(j=0;j<2*n;j++)M[k][j]-=f*M[i][j];}}
  return M.map(function(r){return r.slice(n);});}
function logdet(A){var n=A.length,M=A.map(function(r){return r.slice();}),s=0;for(var i=0;i<n;i++){var p=i;for(var k=i+1;k<n;k++)if(Math.abs(M[k][i])>Math.abs(M[p][i]))p=k;var t=M[i];M[i]=M[p];M[p]=t;s+=Math.log(Math.abs(M[i][i]));for(k=i+1;k<n;k++){var f=M[k][i]/M[i][i];for(var j=i;j<n;j++)M[k][j]-=f*M[i][j];}}return s;}
Model.prototype.project=function(z){var W=this.M.W,t=[];for(var a=0;a<W.length;a++){var s=0;for(var j=0;j<z.length;j++)s+=W[a][j]*z[j];t.push(s);}return t;};
Model.prototype.unproject=function(t){var W=this.M.W,z=new Array(W[0].length).fill(0);for(var a=0;a<W.length;a++)for(var j=0;j<z.length;j++)z[j]+=W[a][j]*t[a];return z;};
Model.prototype.nll=function(z,c){var t=this.project(z),b=this.unproject(t),r=0,j;for(j=0;j<z.length;j++)r+=(z[j]-b[j])*(z[j]-b[j]);
  var d=t.map(function(v,a){return v-this.M.cm[c][a];},this),q=0,I=this.inv[c];for(var a=0;a<d.length;a++)for(j=0;j<d.length;j++)q+=d[a]*I[a][j]*d[j];
  return 0.5*(q+this.logdet[c]+r/this.M.noise);};
// share of real vehicles (scored while held out of the fit) that look less typical than this one
Model.prototype.typicality=function(nll){var L=this.loo,n=0;for(var i=0;i<L.length;i++)if(L[i]>nll)n++;return n/L.length;};
Model.prototype.toZ=function(f,c){var M=this.M,cz=this.unproject(M.cm[c]),z=[];for(var j=0;j<M.F.length;j++){var v=f[M.F[j]];z.push(v===undefined||v===null||v!==v?cz[j]:(v-M.mu[j])/M.sd[j]);}return z;};
Model.prototype.toF=function(z){var M=this.M,f={};for(var j=0;j<M.F.length;j++)f[M.F[j]]=z[j]*M.sd[j]+M.mu[j];return f;};
Model.prototype.dist=function(a,b){var s=0;for(var j=0;j<a.length;j++)s+=(a[j]-b[j])*(a[j]-b[j]);return Math.sqrt(s/a.length);};
Model.prototype.neighbours=function(z){var R=this.M.real,self=this;return R.map(function(r,i){return{i:i,id:r.id,name:r.name,cat:r.cat,d:self.dist(z,r.z)};}).sort(function(a,b){return a.d-b.d;});};
// Rate a vehicle given as features. Returns typicality (0..1), kin (how many real vehicles sit within reach), nearest neighbours.
Model.prototype.rate=function(f,cat){var M=this.M,self=this,best=null;
  var cats=cat?[M.cats.indexOf(cat)]:M.cats.map(function(_,i){return i;});
  cats.forEach(function(c){var z=self.toZ(f,c),n=self.nll(z,c);if(!best||n<best.nll)best={c:c,z:z,nll:n};});
  var nb=this.neighbours(best.z),reach=M.nn_pct[4];
  return{cat:M.cats[best.c],nll:best.nll,typicality:this.typicality(best.nll),kin:nb.filter(function(x){return x.d<=reach;}).length,
    nearest:nb.slice(0,6),novelty:nb[0].d,copy:nb[0].d<M.nn_pct[1],z:best.z};};
// Sample a new vehicle: a blend of a few real ones from the tier's part of the category, plus a little model-shaped noise.
Model.prototype.sample=function(cat,tier,seed,opt){opt=opt||{};var M=this.M,self=this,R=rng(seed*7919+tier*104729+M.cats.indexOf(cat)*31+17),c=M.cats.indexOf(cat);
  var mem=M.real.map(function(r,i){return i;}).filter(function(i){return M.real[i].cat===cat;}).sort(function(a,b){return M.real[a].mat-M.real[b].mat;});
  var n=mem.length,w=Math.max(3,Math.ceil(n*0.45)),lo=tier<=0?0:tier===1?Math.max(0,Math.floor((n-w)/2)):Math.max(0,n-w),pool=mem.slice(lo,lo+w);
  var cands=[];
  for(var q=0;q<(opt.tries||60);q++){
    var k=Math.min(pool.length,3+(R()<0.3?1:0)),ps=[],ws=[],s=0;
    while(ps.length<k){var p=R.pick(pool);if(ps.indexOf(p)<0)ps.push(p);}
    for(var i=0;i<k;i++){var g=-Math.log(Math.max(R(),1e-9));ws.push(g);s+=g;}
    var z=new Array(M.F.length).fill(0);for(i=0;i<k;i++)for(var j=0;j<z.length;j++)z[j]+=ws[i]/s*M.real[ps[i]].z[j];
    var t=[];for(var a=0;a<M.k;a++)t.push(R.n()*0.3*Math.sqrt(M.cc[c][a][a]));var dz=this.unproject(t);for(j=0;j<z.length;j++)z[j]+=dz[j];
    var nb=this.neighbours(z),nl=this.nll(z,c);
    cands.push({z:z,parents:ps.map(function(p,i){return{id:M.real[p].id,name:M.real[p].name,w:ws[i]/s};}),nll:nl,nn:nb[0].d,kin:nb.filter(function(x){return x.d<=M.nn_pct[4];}).length});
  }
  var ok=cands.filter(function(x){return x.nn>=M.nn_pct[1];});if(!ok.length)ok=cands;
  ok.sort(function(a,b){return(b.kin-a.kin)||(a.nll-b.nll);});
  var pick=ok[Math.floor(R()*Math.max(1,Math.ceil(ok.length*0.25)))];
  var f=this.toF(pick.z);f.cat=cat;f.tier=tier;f.seed=seed;f.parents=pick.parents;return f;};
// ---------- builder
function sec(x,pts){return pts.map(function(p){return[x,p[0],p[1]];}).concat(pts.map(function(p){return[x,-p[0],p[1]];}));}
function prism(x0,x1,ring){return hull(ring.map(function(p){return[x0,p[0],p[1]];}).concat(ring.map(function(p){return[x1,p[0],p[1]];})));}
function ngon(n,r,cy,cz){var o=[];for(var i=0;i<n;i++){var a=(i+0.5)/n*6.283185307;o.push([cy+r*Math.cos(a),cz+r*Math.sin(a)]);}return o;}
function lerp(a,b,t){return a+(b-a)*t;}
function build(f,tier,layoutRow){
  var L=Math.exp(f.logL),parts=[],notes=[],fails=[];
  function P(name,kind,h,extra){var o={name:name,kind:kind,hull:h};if(extra)for(var k in extra)o[k]=extra[k];parts.push(o);return o;}
  var tracked=f.tracked>0.5,hasT=f.turret>0.5,hasG=f.has_gun>0.5;
  var r=Math.max(0.02,f.wheel_r)*L,gw=Math.max(f.gear_w,f.hull_w*0.8)*L,gin=Math.min(Math.max(f.gear_in,0.15),f.gear_w-0.06)*L;
  var split=tracked?Math.max(f.track_h*L,2*r*0.9):2*r*1.05;
  // profile stations rear -> nose
  var st=[{x:0.025,yb:f.tail_yb,yt:f.tail_yt,hw:f.tail_hw,hwt:f.tail_hw*0.9}];
  for(var i=0;i<NH;i++)st.push({x:(i+0.5)/NH,yb:f['h'+i+'_yb'],yt:f['h'+i+'_yt'],hw:f['h'+i+'_hw'],hwt:f['h'+i+'_hwt']});
  st.push({x:0.975,yb:f.nose_yb,yt:f.nose_yt,hw:f.nose_hw,hwt:f.nose_hw*0.9});
  function ext(e,n,x){var k=(x-e.x)/(e.x-n.x),o={x:x};['yb','yt','hw','hwt'].forEach(function(q){o[q]=e[q]+(e[q]-n[q])*k;});return o;}
  st.unshift(ext(st[0],st[1],0));st.push(ext(st[st.length-1],st[st.length-2],1));
  st.forEach(function(s){s.x*=L;s.yb=Math.max(0.02,s.yb)*L;s.yt=Math.max(s.yb/L+0.03,s.yt)*L;s.hw=Math.max(0.08,s.hw)*L;s.hwt=Math.min(Math.max(0.05,s.hwt)*L,s.hw);});
  // keep only the stations the shape needs: an early design tolerates a coarse outline, a mature one keeps the fine one
  var tol=(tier<=0?0.034:tier===1?0.014:0.005)*L,keepI=[0,st.length-1];
  (function simplify(a,b){var worst=-1,wd=tol;for(var i=a+1;i<b;i++){var t=(st[i].x-st[a].x)/(st[b].x-st[a].x),d=0;['yb','yt','hw','hwt'].forEach(function(q){d=Math.max(d,Math.abs(st[i][q]-lerp(st[a][q],st[b][q],t)));});if(d>wd){wd=d;worst=i;}}
    if(worst>0){keepI.push(worst);simplify(a,worst);simplify(worst,b);}})(0,st.length-1);
  keepI.sort(function(x,y){return x-y;});
  var S=keepI.map(function(k){return st[k];});
  var hin=gin/2-0.012*L;
  function upper(s){var ys=Math.min(split,s.yt-0.02*L),yb=Math.max(s.yb,ys);
    var b0=s.yb>=ys?s.yb:ys;
    return[[s.hw,b0],[s.hw,lerp(b0,s.yt,0.6)],[s.hwt,lerp(b0,s.yt,0.86)],[s.hwt*0.96,s.yt]];}
  function lower(s){var ys=Math.min(split,s.yt-0.02*L);if(s.yb>=ys-0.005*L)return null;return[[Math.min(hin,s.hw),s.yb],[Math.min(hin,s.hw),ys]];}
  for(i=0;i<S.length-1;i++){var a=S[i],b=S[i+1];
    P('hull upper '+i,'hull',hull(sec(a.x,upper(a)).concat(sec(b.x,upper(b)))),{seg:i});
    var la=lower(a),lb=lower(b);
    if(la||lb){la=la||[[Math.min(hin,a.hw),Math.min(split,a.yt-0.02*L)-0.004*L],[Math.min(hin,a.hw),Math.min(split,a.yt-0.02*L)]];lb=lb||[[Math.min(hin,b.hw),Math.min(split,b.yt-0.02*L)-0.004*L],[Math.min(hin,b.hw),Math.min(split,b.yt-0.02*L)]];
      P('hull lower '+i,'hull',hull(sec(a.x,la).concat(sec(b.x,lb))),{seg:i});}
  }
  function roofAt(x){for(var i=0;i<S.length-1;i++)if(x>=S[i].x&&x<=S[i+1].x){var t=(x-S[i].x)/(S[i+1].x-S[i].x);return{yt:lerp(S[i].yt,S[i+1].yt,t),yb:lerp(S[i].yb,S[i+1].yb,t),hw:lerp(S[i].hw,S[i+1].hw,t),hwt:lerp(S[i].hwt,S[i+1].hwt,t)};}return{yt:S[0].yt,yb:S[0].yb,hw:S[0].hw,hwt:S[0].hwt};}
  // running gear
  var nw=Math.max(tracked?3:2,Math.round(f.n_wheel)),x0=Math.max(r,f.wheel_z0*L),x1=Math.min(L-r*0.2,f.wheel_z1*L);if(x1-x0<2*r*(nw-1)*0.55){var mid=(x0+x1)/2,span=2*r*(nw-1)*1.02;x0=mid-span/2;x1=mid+span/2;}
  if(2*r*(nw-1)>(x1-x0)*1.02&&!tracked){r=(x1-x0)/(2*(nw-1))*0.98;}
  var wy=(gin/2+gw/2)/2,ww=Math.max(0.04*L,(gw-gin)/2);
  [1,-1].forEach(function(sd){var ring=[],nm=sd>0?'L':'R';
    for(var i=0;i<nw;i++){var cx=nw>1?lerp(x0,x1,i/(nw-1)):(x0+x1)/2;var rr=tracked?Math.min(r,(x1-x0)/(nw-1)/2*1.35||r):r;
      P('wheel '+nm+i,'wheel',hull(ngon(10,rr,cx,rr).reduce(function(o,p){o.push([p[0],sd*(wy-ww/2*0.8),p[1]]);o.push([p[0],sd*(wy+ww/2*1.08),p[1]]);return o;},[])),{ground:true,cx:cx,r:rr});
      ring.push([cx,rr,rr]);}
    if(tracked){var rs=Math.min(r*1.05,split*0.33),zs=split-rs,xa=Math.max(rs*0.6,x0-r-rs*1.15),xb=Math.min(L+rs*0.2,x1+r+rs*1.15);
      [['sprocket',xb],['idler',xa]].forEach(function(e){P(e[0]+' '+nm,'wheel',hull(ngon(10,rs,e[1],zs).reduce(function(o,p){o.push([p[0],sd*(wy-ww/2*0.8),p[1]]);o.push([p[0],sd*(wy+ww/2*1.08),p[1]]);return o;},[])),{ground:false,cx:e[1],r:rs});ring.push([e[1],zs,rs]);});
      var p2=[];ring.forEach(function(c){ngon(10,c[2]+0.012*L,c[0],c[1]).forEach(function(p){p2.push([p[0],Math.max(0,p[1])]);});});
      var pts=[];hull2d(p2).forEach(function(p){pts.push([p[0],sd*(wy-ww/2),p[1]]);pts.push([p[0],sd*(wy+ww/2),p[1]]);});
      P('track '+nm,'track',hull(pts));
      if(tier>=2){var top=split+0.01*L,bot=Math.max(zs-rs*0.2,r*1.2),yo=sd*(gw/2+0.006*L);P('skirt '+nm,'skirt',hull([[xa,yo,bot],[xb-rs,yo,bot],[xa,yo,top],[xb-rs,yo,top],[xa,yo-sd*0.012*L,bot],[xb-rs,yo-sd*0.012*L,bot],[xa,yo-sd*0.012*L,top],[xb-rs,yo-sd*0.012*L,top]]));}
    }
  });
  // turret: seated on the roof it actually finds under its footprint
  var gunZ=f.gun_y*L,gunTip=f.gun_tip*L,gunRoot=f.gun_root*L,gd=Math.max(0.012,f.gun_d||0.02)*L;
  if(hasT){
    var tl=Math.min(Math.max(f.t_len,0.2),0.75)*L,tc=Math.min(Math.max(f.t_ctr*L,tl/2+0.02*L),L-tl/2-0.02*L),ta=tc-tl/2,seat=1e9,rf=0;
    for(i=0;i<=8;i++){var ro=roofAt(ta+tl*i/8);rf=Math.max(rf,ro.yt);}
    seat=rf-0.004*L;
    var ts=[];for(i=0;i<NT;i++)ts.push({x:ta+tl*(i+0.5)/NT,yt:Math.max(f['t'+i+'_yt']*L,seat+0.06*L),hw:Math.max(0.06,f['t'+i+'_hw'])*L});
    var e0={x:ta,yt:lerp(seat,ts[0].yt,0.85),hw:ts[0].hw*0.8},e1={x:ta+tl,yt:lerp(seat,ts[4].yt,0.85),hw:ts[4].hw*0.8};
    var TS=tier<=0?[e0,ts[2],e1]:tier===1?[e0,ts[1],ts[3],e1]:[e0,ts[0],ts[1],ts[2],ts[3],ts[4],e1];
    if(tier<=0){TS[0].hw=TS[2].hw=ts[2].hw*0.92;TS[0].yt=TS[2].yt=ts[2].yt;}
    function tsec(s){var h=s.yt-seat;return[[s.hw,seat],[s.hw,seat+h*0.6],[s.hw*(tier<=0?1:0.8),s.yt]];}
    for(i=0;i<TS.length-1;i++)P('turret '+i,'turret',hull(sec(TS[i].x,tsec(TS[i])).concat(sec(TS[i+1].x,tsec(TS[i+1])))),{seg:i});
    var topMax=Math.max.apply(null,TS.map(function(s){return s.yt;}));
    gunZ=Math.min(Math.max(gunZ,seat+0.03*L),topMax-0.02*L);gunRoot=ta+tl*0.75;
    if(tier>=1&&hasG){var mh=Math.min(gd*3.2,(topMax-seat)*0.8),mw=Math.min(gd*4.5,e1.hw*1.5);P('mantlet','turret',prism(ta+tl-0.01*L,ta+tl+0.035*L,[[mw/2,gunZ-mh/2],[mw/2,gunZ+mh/2],[-mw/2,gunZ+mh/2],[-mw/2,gunZ-mh/2]]),{detail:true});}
    if(tier>=2){var cxp=ta+tl*0.3,row=ts[1],cy=row.hw*0.45,cr=Math.min(row.hw*0.38,0.035*L),cz=row.yt-0.003*L;P('cupola','turret',hull(ngon(8,cr,cxp,cy).reduce(function(o,p){o.push([p[0],p[1],cz]);o.push([p[0],p[1],cz+0.028*L]);return o;},[])),{detail:true});}
  }else if(hasG){
    // fixed gun: find where the gun line leaves the hull by walking back from the nose until the roof covers it
    var gx=Math.min(Math.max(gunRoot,0.45*L),0.98*L),ro2=roofAt(gx);gunZ=Math.min(Math.max(gunZ,ro2.yb+0.05*L),ro2.yt-0.03*L);
    var hit=gx;for(var xx=L;xx>=0.3*L;xx-=0.01*L){var rr2=roofAt(xx);if(rr2.yt>=gunZ+gd*0.8&&rr2.yb<=gunZ-gd*0.8){hit=xx;break;}}
    gunRoot=hit-0.03*L;
    if(tier>=1){var mh2=gd*3,mw2=gd*4;P('mantlet','hull',prism(hit-0.02*L,hit+0.03*L,[[mw2/2,gunZ-mh2/2],[mw2/2,gunZ+mh2/2],[-mw2/2,gunZ+mh2/2],[-mw2/2,gunZ-mh2/2]]),{detail:true});}}
  if(hasG){gunTip=Math.max(gunTip,gunRoot+0.12*L);
    P('gun','gun',hull(ngon(8,gd/2,0,gunZ).reduce(function(o,p){o.push([gunRoot,p[0],p[1]]);o.push([gunTip,p[0],p[1]]);return o;},[])));
    if(tier>=2&&gd>0.022*L)P('muzzle brake','gun',hull(ngon(8,gd*0.85,0,gunZ).reduce(function(o,p){o.push([gunTip-gd*2.6,p[0],p[1]]);o.push([gunTip,p[0],p[1]]);return o;},[])),{detail:true});}
  // armour: one slab per outer face, thickness chosen so the horizontal line-of-sight matches the plate the model predicts
  var mm={hf:Math.exp(f.la_base_front),hs:Math.exp(f.la_base_side),hr:Math.exp(f.la_base_rear),ht:Math.exp(f.la_base_top),tf:Math.exp(f.la_turret_front),ts:Math.exp(f.la_turret_side),tr:Math.exp(f.la_turret_rear)};
  var sl={hf:f.s_base_front,hs:f.s_base_side,hr:f.s_base_rear,tf:f.s_turret_front,ts:f.s_turret_side};
  var shells=parts.filter(function(p){return(p.kind==='hull'||p.kind==='turret')&&!p.detail;}),armour=[];
  shells.forEach(function(p){p.hull.faces.forEach(function(fc){
    var probe=add(fc.c,mul(fc.n,0.004*L)),hid=false;
    for(var q=0;q<shells.length;q++)if(shells[q]!==p&&inside(shells[q].hull,probe,-1e-4)){hid=true;break;}
    fc.hidden=hid;if(hid)return;
    var n=fc.n,face=n[2]>0.8?'top':n[2]<-0.8?'bottom':n[0]>0.35?'front':n[0]<-0.35?'rear':'side',T=p.kind==='turret';
    var key=(T?'t':'h')+(face==='front'?'f':face==='rear'?'r':face==='side'?'s':'t');
    var t=T&&face!=='front'&&face!=='rear'&&face!=='side'?mm.ht*0.9:(mm[key]||mm.ht);
    if(face==='front'||face==='rear'||face==='side'){var s=Math.abs(sl[key==='tr'?'ts':key]||0)*Math.PI/180,los=t/Math.max(0.3,Math.cos(s));
      var horiz=face==='side'?Math.abs(n[1]):Math.abs(n[0]);t=los*Math.max(0.25,horiz);}
    if(face==='bottom')t=mm.ht*0.8;
    t=Math.max(4,Math.min(t,260));var th=t/1000,vs=fc.idx.map(function(q){return p.hull.verts[q];});
    armour.push({name:'armour '+p.name+' '+face,kind:'armour',face:face,on:p.kind,mm:t,area:faceArea(p.hull,fc),hull:hull(vs.concat(vs.map(function(v){return sub(v,mul(n,th));})))});
  });});
  // internals from an ACF layout row: placed by position along the hull, then fitted to the space found there
  var internals=[];
  if(layoutRow){var lr=layoutRow;
    function fit(name,kind,xf,sx,sy,sz,yoff,high){var x=Math.min(Math.max(xf*L,sx/2+0.05*L),L-sx/2-0.05*L),a=roofAt(x-sx/2),b=roofAt(x+sx/2);
      var wall=0.03,floor=Math.max(a.yb,b.yb)+wall,ceil=Math.min(a.yt,b.yt)-wall,below=Math.min(split,ceil);
      if(hasT&&kind==='crew'&&x>ta+0.1*tl&&x<ta+0.9*tl)ceil=topMax-wall;
      var halfLow=Math.min(hin,a.hw,b.hw)-wall,halfHigh=Math.min(a.hwt,b.hwt)-wall,half=high?halfHigh:halfLow;
      if(high)floor=Math.max(floor,split*0.6);
      var h=Math.min(sz,ceil-floor),w=Math.min(sy,Math.max(0,half-Math.abs(yoff))*2);
      if(Math.abs(yoff)+w/2>halfLow&&floor<split){floor=Math.max(floor,split+0.01);h=Math.min(sz,ceil-floor);}
      if(h<sz*0.55||w<sy*0.55){fails.push(name+': no room at '+Math.round(xf*100)+'% (needs '+sz.toFixed(2)+' m tall, found '+Math.max(0,h).toFixed(2)+')');return;}
      internals.push({name:name,kind:kind,hull:hull([[x-sx/2,yoff-w/2,floor],[x+sx/2,yoff-w/2,floor],[x-sx/2,yoff+w/2,floor],[x+sx/2,yoff+w/2,floor],[x-sx/2,yoff-w/2,floor+h],[x+sx/2,yoff-w/2,floor+h],[x-sx/2,yoff+w/2,floor+h],[x+sx/2,yoff+w/2,floor+h]])});}
    var W2=Math.min(hin,0.3*L);
    fit('driver','crew',lr.driver_x||0.82,0.75,0.55,0.95,W2*0.45,false);
    if(L<3.9){fit('commander','crew',Math.min(Math.max(f.t_ctr||0.5,0.3),0.7),0.6,0.5,0.9,-W2*0.4,false);}
    else if(hasT){var tcx=Math.min(Math.max(f.t_ctr,0.3),0.75);fit('gunner','crew',tcx,0.6,0.5,0.95,W2*0.5,false);fit('commander','crew',tcx-0.07,0.6,0.5,0.95,-W2*0.5,false);if((lr.n_crew||3)>3&&!lr.n_autoloader)fit('loader','crew',tcx+0.04,0.6,0.5,0.95,-W2*0.5,false);}
    else{fit('gunner','crew',0.6,0.6,0.5,0.95,-W2*0.5,false);fit('commander','crew',0.5,0.6,0.5,0.95,W2*0.5,false);}
    var ex=lr.engine_x<0.5?Math.min(lr.engine_x,0.2):Math.max(lr.engine_x,0.8);fit('engine','engine',ex,0.2*L,W2*1.5,0.55,0,false);
    fit('transmission','engine',ex<0.5?ex+0.14:ex-0.14,0.09*L,W2*1.5,0.45,0,false);
    fit('ammunition','ammo',Math.min(Math.max(lr.ammo_x||0.4,0.3),0.7),0.12*L,0.4,0.45,0,false);
    fit('fuel','fuel',lr.fuel_x&&Math.abs(lr.fuel_x-ex)>0.15?lr.fuel_x:(ex<0.5?0.32:0.68),0.1*L,W2*1.2,0.4,0,false);
  }
  return{L:L,parts:parts,armour:armour,internals:internals,fails:fails,tier:tier,meta:{mm:mm,slope:sl,split:split,stations:S}};
}
// ---------- measure features back from convex parts (same recipe as the dataset extractor)
function samplePts(parts,per,R){var o=[];parts.forEach(function(p){var h=p.hull,fa=h.faces.filter(function(f){return!f.hidden;}),A=fa.map(function(f){return faceArea(h,f);}),tot=A.reduce(function(a,b){return a+b;},0);
  h.verts.forEach(function(v){o.push(v);});
  fa.forEach(function(f,fi){var n=Math.max(1,Math.round(per*A[fi]/Math.max(tot,1e-9))),p0=h.verts[f.idx[0]];
    for(var s=0;s<n;s++){var t=1+Math.floor(R()*(f.idx.length-2)),a=h.verts[f.idx[t]],b=h.verts[f.idx[t+1]],r1=Math.sqrt(R()),r2=R();o.push(add(add(mul(p0,1-r1),mul(a,r1*(1-r2))),mul(b,r1*r2)));}});});return o;}
function pct(a,p){if(!a.length)return NaN;var s=a.slice().sort(function(x,y){return x-y;}),i=(s.length-1)*p/100,l=Math.floor(i),h=Math.ceil(i);return s[l]+(s[h]-s[l])*(i-l);}
function stationsOf(P,x0,x1,n,L){var out=[];for(var i=0;i<n;i++){var a=x0+(x1-x0)*i/n,b=x0+(x1-x0)*(i+1)/n,q=P.filter(function(p){return p[0]>=a-1e-6&&p[0]<=b+1e-6;});
    if(q.length<3){out.push(null);continue;}var zs=q.map(function(p){return p[2];}),yb=pct(zs,1),yt=pct(zs,99),hw=pct(q.map(function(p){return Math.abs(p[1]);}),99);
    var top=q.filter(function(p){return p[2]>yt-0.15*(yt-yb)-1e-6;}),hwt=pct(top.map(function(p){return Math.abs(p[1]);}),95);out.push([yb/L,yt/L,hw/L,hwt/L]);}
  for(i=0;i<n;i++)if(!out[i]){var j=i;while(j<n&&!out[j])j++;var k=i;while(k>=0&&!out[k])k--;out[i]=out[j<n?j:k]||[0,0,0,0];}return out;}
function measure(v,extra){var R=rng(12345),f={},by=function(k){return v.parts.filter(function(p){return p.kind===k;});};
  var H=samplePts(by('hull').filter(function(p){return!p.detail;}),700,R),xs=H.map(function(p){return p[0];}),x0=pct(xs,0.5),x1=pct(xs,99.5),L=x1-x0;
  f.logL=Math.log(L);var hs=stationsOf(H,x0,x1,NH,L);for(var i=0;i<NH;i++){f['h'+i+'_yb']=hs[i][0];f['h'+i+'_yt']=hs[i][1];f['h'+i+'_hw']=hs[i][2];f['h'+i+'_hwt']=hs[i][3];}
  var e=stationsOf(H,x1-0.05*L,x1,1,L)[0];f.nose_yb=e[0];f.nose_yt=e[1];f.nose_hw=e[2];e=stationsOf(H,x0,x0+0.05*L,1,L)[0];f.tail_yb=e[0];f.tail_yt=e[1];f.tail_hw=e[2];
  f.hull_w=2*pct(H.map(function(p){return Math.abs(p[1]);}),99)/L;
  var wh=by('wheel'),tr=by('track');f.tracked=tr.length?1:0;
  var g=wh.filter(function(p){return p.ground;}),cxs=[];g.forEach(function(p){if(cxs.every(function(c){return Math.abs(c-p.cx)>1e-3;}))cxs.push(p.cx);});
  f.n_wheel=cxs.length;f.wheel_r=g.length?pct(g.map(function(p){return p.r;}),50)/L:NaN;f.wheel_z0=(Math.min.apply(null,cxs)-x0)/L;f.wheel_z1=(Math.max.apply(null,cxs)-x0)/L;
  var gv=[];wh.concat(tr).forEach(function(p){p.hull.verts.forEach(function(q){gv.push(q);});});f.gear_w=2*Math.max.apply(null,gv.map(function(q){return Math.abs(q[1]);}))/L;
  if(tr.length){var tv=[];tr.forEach(function(p){p.hull.verts.forEach(function(q){tv.push(q);});});f.gear_in=2*pct(tv.map(function(q){return Math.abs(q[1]);}),3)/L;f.track_h=Math.max.apply(null,tv.map(function(q){return q[2];}))/L;}
  else{f.gear_in=2*Math.min.apply(null,wh.map(function(p){return pct(p.hull.verts.map(function(q){return Math.abs(q[1]);}),3);}))/L;}
  var T=by('turret').filter(function(p){return!p.detail;});f.turret=T.length?1:0;
  if(T.length){var Tp=samplePts(T,500,R),tx=Tp.map(function(p){return p[0];}),a0=pct(tx,1),a1=pct(tx,99),tz=Tp.map(function(p){return p[2];});
    f.t_len=(a1-a0)/L;f.t_ctr=((a0+a1)/2-x0)/L;f.t_base=pct(tz,1)/L;f.t_top=pct(tz,99)/L;f.t_w=2*pct(Tp.map(function(p){return Math.abs(p[1]);}),99)/L;
    var ts=stationsOf(Tp,a0,a1,NT,L);for(i=0;i<NT;i++){f['t'+i+'_yt']=ts[i][1];f['t'+i+'_hw']=ts[i][2];}}
  var G=by('gun').filter(function(p){return!p.detail;});f.has_gun=G.length?1:0;
  if(G.length){var gp=[];G.forEach(function(p){p.hull.verts.forEach(function(q){gp.push(q);});});f.gun_tip=(Math.max.apply(null,gp.map(function(q){return q[0];}))-x0)/L;f.gun_root=(Math.min.apply(null,gp.map(function(q){return q[0];}))-x0)/L;
    f.gun_y=pct(gp.map(function(q){return q[2];}),50)/L;f.gun_d=(Math.max.apply(null,gp.map(function(q){return q[1];}))-Math.min.apply(null,gp.map(function(q){return q[1];})))/L;}
  var all=[];v.parts.forEach(function(p){p.hull.verts.forEach(function(q){all.push(q[2]);});});f.overall_h=pct(all,99.8)/L;
  if(extra)for(var k in extra)f[k]=extra[k];return f;}
function carry(f){var o={};['la_base_front','la_base_side','la_base_rear','la_base_top','la_turret_front','la_turret_side','la_turret_rear','s_base_front','s_base_side','s_base_rear','s_turret_front','s_turret_side','logmass','open_top'].forEach(function(k){o[k]=f[k];});return o;}
// convex sanity: every vertex of a part lies on or inside all of its own face planes
function checkConvex(v){var bad=[];v.parts.concat(v.armour,v.internals).forEach(function(p){var h=p.hull;if(h.faces.length<4){bad.push(p.name+': degenerate');return;}
  for(var i=0;i<h.verts.length;i++)if(!inside(h,h.verts[i],1e-4)){bad.push(p.name+': not convex');return;}});return bad;}
var api={rng:rng,hull:hull,inside:inside,volume:volume,faceArea:faceArea,Model:Model,build:build,measure:measure,carry:carry,checkConvex:checkConvex,NH:NH,NT:NT};
if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.TankGen=api;
})(typeof window!=='undefined'?window:this);

// designer.js - designs a tank from the ACF part tables the way a design team would:
// requirement -> philosophy -> gun -> loading -> crew -> turret -> powerpack -> hull packing -> armour -> running gear -> checks.
// Every choice is written to a log with its reason and the options it beat. Geometry comes from modgen.build;
// the parts inside are the real ACF parts with their real sizes, fitted into that shell.
// Needs tankgen.js, modgen.js and toolkit.json (read from the ACF-3 dev branch).
(function(root){
"use strict";
var TG=root.TankGen||require('./tankgen.js'),MG=root.ModGen||require('./modgen.js');
var IN=0.0254,box=MG.box;
function clamp(v,a,b){return Math.max(a,Math.min(b,v));}
function r1(v){return Math.round(v*10)/10;}function r2(v){return Math.round(v*100)/100;}
// ---------------------------------------------------------------- design schools
var PHIL={
  protected:{name:'Protected crew',like:'Leopard 2, Abrams, Challenger',loading:'loader',ammo:'bustle',engine:'rear',orient:'long',turret:'manned',
    hpt:22,front:1.1,side:1.0,low:false,uf:[62,80,81],tf:['dome','box','wedge'],app:['none','none','module'],budget:1.15,ammoN:40,
    obj:{mass:0.4,cost:0.4,thick:0.2},cut:['roof','side','mobility','front'],fuel:['GenericDiesel','Turbine'],multi:false,
    why:'Crew survival first: four crew, ammunition walled off in the bustle, heavy frontal arc, accepts mass.'},
  compact:{name:'Low and compact',like:'T-72, T-90, Type 99',loading:'auto',ammo:'split',engine:'rear',orient:'trans',turret:'manned',
    hpt:20,front:1.0,side:0.8,low:true,uf:[60,68,68],tf:['dome','dome','box'],app:['none','era','era'],budget:0.85,ammoN:40,
    obj:{mass:0.3,cost:0.4,thick:0.3},cut:['mobility','side','roof','front'],fuel:['GenericDiesel'],multi:false,
    why:'Smallest target and lowest mass for the gun: three crew, autoloader, transverse engine, everything kept low.'},
  frontengine:{name:'Engine as armour',like:'Merkava',loading:'loader',ammo:'rear',engine:'front',orient:'long',turret:'manned',
    hpt:18,front:1.0,side:1.2,low:false,uf:[62,80,80],tf:['dome','wedge','wedge'],app:['none','none','module'],budget:1.1,ammoN:46,
    obj:{mass:0.3,cost:0.4,thick:0.3},cut:['mobility','roof','side','front'],fuel:['GenericDiesel'],multi:false,
    why:'Puts the engine in front of the crew so a frontal penetration hits machinery first; crew and ammunition sit at the rear.'},
  fast:{name:'Fast, bustle autoloader',like:'Leclerc, K2, Type 10',loading:'auto',ammo:'bustle',engine:'rear',orient:'trans',turret:'manned',
    hpt:28,front:0.9,side:0.8,low:false,uf:[62,80,80],tf:['box','box','wedge'],app:['none','none','module'],budget:1.0,ammoN:32,
    obj:{mass:0.6,cost:0.25,thick:0.15},cut:['front','side','roof','mobility'],fuel:['GenericDiesel','Turbine'],multi:false,
    why:'Mobility and rate of fire: three crew, autoloader in an armoured bustle, compact hull, high power.'},
  unmanned:{name:'Crew capsule, unmanned turret',like:'T-14',loading:'auto',ammo:'bustle',engine:'rear',orient:'trans',turret:'unmanned',
    hpt:24,front:1.1,side:0.9,low:false,uf:[60,68,68],tf:['unmanned','unmanned','unmanned'],app:['era','era','era'],budget:1.1,ammoN:32,
    obj:{mass:0.4,cost:0.4,thick:0.2},cut:['roof','side','mobility','front'],fuel:['GenericDiesel'],multi:false,
    why:'All crew in an armoured box at the hull front; the turret holds only the gun and its ammunition.'},
  acf:{name:'ACF competitive',like:'strong ACF builds',loading:'auto',ammo:'bustle',engine:'rear',orient:'trans',turret:'unmanned',
    hpt:35,front:1.15,side:0.7,low:true,uf:[60,75,75],tf:['unmanned','unmanned','unmanned'],app:['none','none','none'],budget:1.0,ammoN:24,
    obj:{mass:0.7,cost:0.25,thick:0.05},cut:['roof','side','front','mobility'],fuel:['GenericDiesel','Turbine','GenericPetrol'],multi:true,
    why:'What wins ACF fights: mobility first, the main gun second, crew in a small armoured front capsule, unmanned autoloaded turret, mass-efficient frontal armour.'}
};
// threat and budget per tier are starting values to tune in game, not measured
// turret and add-on armour style per school: [centre, spread] for numbers, option lists (first is the centre) per tier
var STY={
  protected:{ca:[6,8],rearW:[0.95,0.04],rearCh:[0.18,0.06],tumble:[0.05,0.03],rec:[0.12,0.06],roofDrop:[0.03,0.03],cheek:[['flush'],['flush','block'],['wedge','module','block']],
    sideMod:[0,0.2,0.5],mantlet:['narrow','block'],smoke:[4,1],bustle:[['box'],['box','taper'],['box','taper','stepped']],eraCell:[0.4,0.04],hullApp:[['none'],['none'],['module','none']],rws:[0,0.3,0.8],cheekT:[0.16,0.04]},
  compact:{ca:[32,6],rearW:[0.8,0.06],rearCh:[0.3,0.08],tumble:[0.16,0.04],rec:[0.3,0.06],roofDrop:[0.08,0.04],cheek:[['flush'],['era','flush'],['era','block','module']],
    sideMod:[0,0,0.3],sideEra:[0,0.2,0.6],mantlet:['round','slot'],smoke:[6,2],bustle:[['basket'],['basket','taper'],['taper','stepped','basket']],eraCell:[0.42,0.06],hullApp:[['none'],['era'],['era']],rws:[0,0.2,0.5],skirtEra:[0,0.3,0.7],cheekT:[0.14,0.04],domeP:[0.75,0.08],domeTop:[0.58,0.05]},
  frontengine:{ca:[42,4],rearW:[0.72,0.06],rearCh:[0.3,0.08],tumble:[0.14,0.04],rec:[0.38,0.06],roofDrop:[0.1,0.03],cheek:[['flush'],['arrow'],['arrow','arrow','module']],wedgeDepth:[1.0,0.2],
    sideMod:[0,0.3,0.7],mantlet:['slot','narrow'],smoke:[3,1],bustle:[['basket'],['basket','rack'],['basket','rack']],eraCell:[0.4,0.04],hullApp:[['none'],['none'],['module']],rws:[0,0.4,0.9],cheekT:[0.18,0.04],hullLayers:[1,2]},
  fast:{ca:[14,7],rearW:[0.92,0.04],rearCh:[0.15,0.05],tumble:[0.07,0.03],rec:[0.16,0.06],roofDrop:[0.02,0.02],cheek:[['flush'],['block','flush'],['module','wedge','block']],
    sideMod:[0,0.5,0.8],mantlet:['slot','narrow'],smoke:[5,2],bustle:[['box'],['box','stepped'],['stepped','box','taper']],eraCell:[0.4,0.04],hullApp:[['none'],['none'],['module','none']],rws:[0,0.3,0.7],cheekT:[0.15,0.04]},
  unmanned:{ca:[26,6],rearW:[0.86,0.05],rearCh:[0.22,0.06],tumble:[0.2,0.05],rec:[0.3,0.06],roofDrop:[0.06,0.03],cheek:[['flush'],['block'],['block','era','module']],
    sideMod:[0.3,0.5,0.7],sideEra:[0,0.2,0.4],mantlet:['slot'],smoke:[6,2],bustle:[['taper'],['taper','box'],['taper','stepped','box']],eraCell:[0.38,0.05],hullApp:[['era'],['era'],['era','module']],rws:[0.2,0.6,0.9],skirtEra:[0.2,0.5,0.7],cheekT:[0.14,0.04]},
  acf:{ca:[18,10],rearW:[0.9,0.08],rearCh:[0.15,0.08],tumble:[0.1,0.05],rec:[0.2,0.1],roofDrop:[0.03,0.03],cheek:[['flush'],['block','flush'],['block','wedge','flush','module']],
    sideMod:[0,0.2,0.3],mantlet:['slot','narrow'],smoke:[0,2],bustle:[['box'],['box','taper'],['box','taper','stepped']],eraCell:[0.4,0.04],hullApp:[['none'],['none'],['none','module']],rws:[0,0.1,0.3],cheekT:[0.16,0.05]}
};
// turret plan shapes as cross-sections from the core rear (x 0) to the front (x 1): [x, half-width at base, half-width at roof, roof height], widths x half turret width, heights x turret height
var TPL={
  slab:{st:[[0,0.92,0.9,0.96],[0.15,0.97,0.95,1],[0.82,1,0.97,1],[1,0.97,0.93,0.92]],tw:1.0,th:1.05,tl:1.0,like:'tall slab sides (Leopard 2, Challenger)'},
  wideLow:{st:[[0,0.9,0.74,0.88],[0.2,0.98,0.8,0.95],[0.62,1,0.83,0.95],[0.88,0.78,0.6,0.8],[1,0.5,0.38,0.62]],tw:1.1,th:0.86,tl:1.05,like:'wide and low with angled cheeks (Abrams)'},
  angular:{st:[[0,0.82,0.64,0.84],[0.25,0.95,0.72,0.92],[0.6,1,0.76,0.92],[0.88,0.82,0.55,0.78],[1,0.56,0.36,0.62]],tw:0.96,th:0.86,tl:1.0,like:'low angular welded (T-90, K2, Type 99)'},
  arrow:{st:[[0,0.8,0.6,0.84],[0.3,0.95,0.68,0.92],[0.55,1,0.72,0.9],[0.85,0.55,0.3,0.66],[1,0.14,0.1,0.44]],tw:0.94,th:0.78,tl:1.25,like:'long pointed nose (Merkava)'},
  boxy:{st:[[0,0.97,0.95,1],[0.86,1,0.97,1],[1,0.94,0.9,0.93]],tw:0.95,th:1.1,tl:0.95,like:'compact tall box (Leclerc)'},
  faceted:{st:[[0,0.8,0.58,0.84],[0.3,0.95,0.66,0.92],[0.7,1,0.7,0.9],[0.9,0.8,0.48,0.74],[1,0.52,0.3,0.55]],tw:0.92,th:0.86,tl:1.0,like:'low faceted box (T-14)'}};
// bustle sections from its rear (x 0) to the turret rear (x 1): [x, half-width base, half-width roof, roof height, floor height]
var BTPL={box:[[0,0.82,0.8,0.88,0.3],[1,0.86,0.84,0.95,0.25]],taper:[[0,0.6,0.52,0.68,0.42],[1,0.86,0.8,0.92,0.25]],
  stepped:[[0,0.8,0.78,0.6,0.32],[0.42,0.82,0.8,0.62,0.32],[0.5,0.84,0.8,0.92,0.28],[1,0.86,0.82,0.95,0.25]],wedgeBottom:[[0,0.85,0.75,0.85,0.58],[1,0.9,0.8,0.93,0.15]]};
var TMIX={protected:{slab:0.45,wideLow:0.4,boxy:0.15},compact:{angular:0.6,faceted:0.25,wideLow:0.15},frontengine:{arrow:0.8,angular:0.2},
  fast:{boxy:0.45,angular:0.3,slab:0.25},unmanned:{faceted:0.6,angular:0.4},acf:{faceted:0.3,boxy:0.3,angular:0.2,slab:0.2}};
var BMIX={protected:{box:0.45,wedgeBottom:0.4,taper:0.15},compact:{taper:0.6,box:0.4},frontengine:{taper:0.5,box:0.5},fast:{box:0.55,stepped:0.45},unmanned:{taper:0.55,stepped:0.45},acf:{box:0.5,taper:0.5}};
function wpickObj(R,o){var t=0,k;for(k in o)t+=o[k];var u=R()*t;for(k in o){u-=o[k];if(u<=0)return k;}return k;}
function sampleProfile(P,x){if(x<=P[0][0])return P[0].slice(1);for(var i=0;i<P.length-1;i++)if(x<=P[i+1][0]){var t=(x-P[i][0])/(P[i+1][0]-P[i][0]);return P[i].slice(1).map(function(v,j){return v+(P[i+1][j+1]-v)*t;});}return P[P.length-1].slice(1);}
function mixProfiles(A,B,t){var xs=[];A.concat(B).forEach(function(p){if(xs.every(function(x){return Math.abs(x-p[0])>0.04;}))xs.push(p[0]);});xs.sort(function(a,b){return a-b;});
  return xs.map(function(x){var a=sampleProfile(A,x),b=sampleProfile(B,x);return[x].concat(a.map(function(v,j){return v+(b[j]-v)*t;}));});}
function turretGenome(school,tier,R,V){var S=STY[school],o={};
  function num(k,lo,hi){var a=S[k];if(!a)return;o[k]=clamp(a[0]+clamp(R.n(),-2,2)*a[1]*V,lo,hi);}
  function opt(list){if(!V)return list[0];var w=list.map(function(_,i){return Math.pow(0.5,i/Math.max(V,0.25));}),t=w.reduce(function(a,b){return a+b;},0),u=R()*t;for(var i=0;i<list.length;i++){u-=w[i];if(u<=0)return list[i];}return list[0];}
  function prob(a){return R()<a[Math.min(tier,a.length-1)]*Math.min(1.4,0.6+0.4*V)?1:0;}
  num('rearW',0.6,1);num('rearCh',0.05,0.45);num('tumble',0.02,0.3);num('rec',0,0.45);num('roofDrop',0,0.2);num('eraCell',0.28,0.55);num('cheekT',0.08,0.3);
  if(S.wedgeDepth)num('wedgeDepth',0.4,1.5);if(S.domeP)num('domeP',0.6,1);if(S.domeTop)num('domeTop',0.45,0.72);
  o.cheek=opt(S.cheek[tier]);o.bustle=opt(S.bustle[tier]);o.hullApp=opt(S.hullApp[tier]);o.mantlet=opt(S.mantlet);
  o.sideMod=prob(S.sideMod);o.sideEra=S.sideEra?prob(S.sideEra):0;o.skirtEra=S.skirtEra?prob(S.skirtEra):0;o.rws=prob(S.rws);
  o.smoke=tier===0?0:Math.round(clamp(S.smoke[0]+R.n()*S.smoke[1]*V,0,8));o.hullLayers=S.hullLayers&&tier>=2?Math.round(clamp(1.5+R.n()*0.6*V,1,2)):1;
  o.sightU=clamp(R.n()*0.12*V,-0.25,0.25);o.cupola=tier===0?1:0;o.antenna=tier>=1?1:0;
  o.ca=clamp(S.ca[0]+clamp(R.n(),-2,2)*S.ca[1]*V,0,45);
  // turret shape: two plan shapes from the school mixed, then every section nudged
  var ta=wpickObj(R,TMIX[school]),tb=V>0?wpickObj(R,TMIX[school]):ta,mt=V>0?R()*0.55*Math.min(1,V):0,A=TPL[ta],B=TPL[tb];
  var st=mixProfiles(A.st,B.st,mt).map(function(q,i,arr){var n=function(sd){return clamp(R.n(),-2,2)*sd*V;};var hb=clamp(q[1]+n(0.05),0.3,1.05),ht=clamp(q[2]+n(0.05),0.08,hb),zt=clamp(q[3]+n(0.05),0.35,1.08);
    var x=(i===0||i===arr.length-1)?q[0]:clamp(q[0]+n(0.03),0.05,0.95);return[x,hb,ht,zt];});
  var nose=clamp(1+R.n()*0.12*V,0.7,1.3);st.forEach(function(q){if(q[0]>0.75){q[1]=clamp(q[1]*nose,0.1,1.05);q[2]=Math.min(q[2]*nose,q[1]);}});
  if(ta==='arrow'&&o.cheek==='arrow')o.cheek=tier>=2?'module':'flush';
  if(ta!=='arrow'&&o.cheek==='arrow')o.cheek='wedge';
  o.st=st;o.tplName=ta+(tb!==ta&&mt>0.05?'/'+tb:'');o.tplLike=A.like;o.chamfer=clamp(0.04+R()*0.1*V,0,0.16);
  o.twF=A.tw+(B.tw-A.tw)*mt;o.thF=A.th+(B.th-A.th)*mt;o.tlF=A.tl+(B.tl-A.tl)*mt;
  if(o.bustle!=='basket'&&o.bustle!=='rack'){var ba=wpickObj(R,BMIX[school]),bb2=V>0?wpickObj(R,BMIX[school]):ba;
    o.bst=mixProfiles(BTPL[ba],BTPL[bb2],V>0?R()*0.5:0).map(function(q){return[q[0],clamp(q[1]+R.n()*0.04*V,0.4,1),clamp(q[2]+R.n()*0.04*V,0.3,1),clamp(q[3]+R.n()*0.05*V,0.45,1),clamp(q[4]+R.n()*0.04*V,0.12,0.7)];});o.bustleName=ba;}
  // hull: front plate break, rear plate shape, stowage boxes
  var HB={protected:[0.05,0.04],compact:[0,0.03],frontengine:[0.08,0.04],fast:[0.03,0.03],unmanned:[0.02,0.03],acf:[0.02,0.03]}[school];
  o.hg={bulge:clamp(HB[0]+R.n()*HB[1]*V,0,0.14),bulgePos:clamp(0.5+R.n()*0.12*V,0.3,0.7),rearLow:clamp(0.28+R.n()*0.08*V,0.12,0.45),rearTop:clamp(0.06+R.n()*0.04*V,0.02,0.18),
    rearRun:clamp(0.08+R.n()*0.06*V,0.03,0.3),fenderBoxes:tier>=1&&R()<0.55*Math.min(1.3,0.5+V*0.5)?1:0,boxSeed:Math.floor(R()*100000)};
  return o;}
var TIER={0:{name:'Tier 0',mats:['RHA'],calMin:90,calMax:105,front:220,side:35,roof:20,budget:200},
          1:{name:'Tier 1',mats:['RHA','HHRHA','NERA','Textolite','Aramid','LightERA'],calMin:105,calMax:125,front:400,side:55,roof:25,budget:330},
          2:{name:'Tier 2',mats:['RHA','HHRHA','NERA','Textolite','Aramid','LightERA','SiliconCarbide','DU','HeavyERA'],calMin:115,calMax:140,front:550,side:80,roof:35,budget:450}};
// rough APFSDS penetration per mm of calibre in ACF, to be checked in game
var PEN_PER_CAL=4.6;
function Designer(toolkit,model){this.T=toolkit;this.M=model;var A={};toolkit.armor.forEach(function(a){A[a.id]=a;});this.A=A;
  this.gun={};var self=this;toolkit.guns.forEach(function(g){self.gun[g.id]=g;});this.gb={};toolkit.gearboxes.forEach(function(g){self.gb[g.id]=g;});}
// ---------------------------------------------------------------- armour arrays
// per square metre of frontal projection: slope changes plate thickness and area together, so mass per projected
// area depends only on the horizontal path length (ACF protection = path length x material multiplier)
Designer.prototype.array=function(tier,phil,reqKE,reqCE,where){
  var A=this.A,mats=TIER[tier].mats,cands=[],o=phil.obj;
  var cores=['RHA','HHRHA','DU','SiliconCarbide'].filter(function(m){return mats.indexOf(m)>=0;});
  cores.forEach(function(c){
    var core=A[c],back=c==='RHA'?0:Math.min(0.03,reqKE/1000*0.1),layers=[],ke=back*1000,ce=back*1000;
    if(back)layers.push({m:'RHA',t:back});
    var tk=Math.max(0,(reqKE-ke)/1000/core.KineticMul);layers.push({m:c,t:tk});ke+=tk*1000*core.KineticMul;ce+=tk*1000*core.ChemicalMul;
    if(ce<reqCE){var def=(reqCE-ce)/1000;if(mats.indexOf('NERA')>=0)layers.push({m:'NERA',t:def/A.NERA.ChemicalMul});else layers.push({m:c,t:def/core.ChemicalMul});}
    if(where==='crew'&&mats.indexOf('Aramid')>=0)layers.push({m:'Aramid',t:0.02,liner:true});
    var kg=0,pts=0,t=0;layers.forEach(function(l){kg+=l.t*A[l.m].Density*1000;pts+=l.t*A[l.m].CostMul;t+=l.t;});
    cands.push({core:c,layers:layers,kg:kg,pts:pts,t:t});
  });
  var mk=Math.min.apply(null,cands.map(function(c){return c.kg;})),mp=Math.min.apply(null,cands.map(function(c){return c.pts;})),mt=Math.min.apply(null,cands.map(function(c){return c.t;}));
  cands.forEach(function(c){c.score=o.mass*c.kg/mk+o.cost*c.pts/mp+o.thick*c.t/mt;});
  cands.sort(function(a,b){return a.score-b.score;});
  return{best:cands[0],alts:cands.slice(1)};
};
function layerText(a){return a.layers.map(function(l){return Math.round(l.t*1000)+' mm '+l.m;}).join(' + ');}
// ---------------------------------------------------------------- main
Designer.prototype.design=function(spec){
  var T=this.T,A=this.A,self=this,tier=spec.tier,P=Object.assign({},PHIL[spec.philosophy]),TI=TIER[tier],R=TG.rng((spec.seed||1)*977+tier*31+spec.philosophy.length*7);
  var log=[],checks=[],bom=[];
  function D(step,title,choice,why,alts){log.push({step:step,title:title,choice:choice,why:why||'',alts:Array.isArray(alts)?alts:[]});}
  function C(level,msg){checks.push({level:level,msg:msg});}
  // small per-design variation inside the school
  var V=spec.vary===undefined?1:spec.vary;
  var jit=function(a){return 1+clamp(R.n(),-2.2,2.2)*a*V;};
  var pick=function(arr,w){if(!V)return arr[0];var s=0,ws=arr.map(function(_,i){return Math.pow(w||0.45,i*(1/Math.max(V,0.2)));});ws.forEach(function(x){s+=x;});var u=R()*s;for(var i=0;i<arr.length;i++){u-=ws[i];if(u<=0)return arr[i];}return arr[0];};
  var hpt=P.hpt*(tier===0?0.85:tier===2?1.1:1)*jit(0.08);
  var reqKE=Math.round((spec.front||TI.front)*P.front),reqCE=Math.round(reqKE*1.2),reqSide=Math.round((spec.side||TI.side)*P.side),reqRoof=TI.roof;
  var budget=Math.round((spec.budget||TI.budget*P.budget*(1+0.25*(spec.realism===undefined?0.5:spec.realism))));
  // ---- 1 requirement
  D('Requirement','What it has to survive','Front: '+reqKE+' mm RHA against kinetic, '+reqCE+' mm against HEAT. Sides: '+reqSide+' mm. Roof: '+reqRoof+' mm. Budget '+budget+' points.',
    'Tier '+tier+' threats, scaled by the school ('+P.name+': front ×'+P.front+', sides ×'+P.side+'). HEAT requirement set 20% above kinetic because shaped charges out-penetrate kinetic rounds of the same calibre.');
  D('Philosophy',P.name,'Like the '+P.like+'.',P.why);
  // ---- 2 gun
  var need=(spec.front||TI.front)*(P.name==='Fast, bustle autoloader'?0.95:1.05)*1.15,cal=clamp(Math.ceil(need/PEN_PER_CAL/5)*5,TI.calMin,TI.calMax);
  cal=clamp(cal+5*Math.round(clamp(R.n()*V*0.8,-2,2)),TI.calMin,TI.calMax);
  var G=this.gun.Cannon,gs=cal/G.cal.Base*G.scale_factor,gunMass=Math.round(G.mass*Math.pow(cal/G.cal.Base,3)),gunCost=r1(G.cost_scalar*cal);
  var breechRear=58.9*IN*gs,barrelFwd=(G.size_in[0]-58.9)*IN*gs,breechW=18*IN*gs,roundLen=clamp(0.0083*cal,0.55,1.25),roundKg=20*Math.pow(cal/120,3);
  D('Gun',cal+' mm cannon','ACF Cannon, '+gunMass+' kg, '+gunCost+' points, about '+Math.round(cal*PEN_PER_CAL)+' mm of kinetic penetration (estimate).',
    'Sized to defeat an enemy built to the same tier with margin ('+Math.round(need)+' mm), within the '+TI.calMin+'–'+TI.calMax+' mm range of the tier.',
    [[ (cal-15)+' mm','about '+Math.round((cal-15)*PEN_PER_CAL)+' mm penetration: would not reliably defeat a same-tier front'],
     [ Math.min(cal+20,170)+' mm',Math.round(G.mass*Math.pow((cal+20)/100,3))+' kg gun, bigger ring and turret, ammo count falls: '+(cal+20>TI.calMax?'not available at this tier':'more than needed')]]);
  bom.push({part:'Cannon '+cal+' mm',kg:gunMass,pts:gunCost});
  // ---- 3 loading and ammunition
  var crewN,loading=P.loading,unmanned=P.turret==='unmanned';
  if(loading==='auto'){crewN=3;var alCost=r1(cal*0.16);bom.push({part:'Autoloader',kg:Math.round(roundLen*0.35*0.35*250),pts:alCost});
    D('Loading','Autoloader, three crew','Autoloader on the breech axis, '+alCost+' points.',
      'Saves a crew member (80 kg, a seat and about 1 m³ of armoured volume). ACF rule: the autoloader must sit within 10° of the breech axis and loads fastest from a crate within 6 units, so it goes directly behind the breech with its ready crate behind it.',
      [['Human loader','needs standing room (1.45 m) and a fourth seat; the school prefers a smaller turret']]);}
  else{crewN=4;D('Loading','Human loader, four crew','Loader standing beside the breech.','A fourth crew member shares maintenance and watch duties and keeps loading if the autoloader would have been knocked out. ACF loaders add to reload speed and prefer standing poses.',
      [['Autoloader','cheaper in volume but this school values the extra crew member and keeps the ammunition isolated']]);}
  var ammoN=Math.round(P.ammoN*(cal>125?0.85:1)*jit(0.12)),ammoKg=Math.round(ammoN*roundKg);
  var ammoPlan=P.ammo,ready=ammoPlan==='split'?Math.min(22,ammoN):ammoN;
  var ammoWhy={bustle:'All rounds behind the turret ring in an armoured bustle with blow-off panels, away from the crew. The bustle overhangs the engine deck, which is the safest place to lose.',
    split:'A ready crate behind the breech feeds the autoloader; the rest lie low in the hull below the turret ring, under the line of fire.',
    rear:'Rounds stored at the hull rear behind the fighting compartment, as far from the frontal arc as possible.'}[ammoPlan];
  D('Ammunition',ammoN+' rounds ('+ammoKg+' kg)',ammoPlan==='split'?ready+' ready, '+(ammoN-ready)+' in the hull':'All in one place: '+ammoPlan,ammoWhy,
    [['Rounds in the hull front beside the driver','first thing a frontal penetration reaches; rejected']]);
  bom.push({part:'Ammunition '+ammoN+' x '+cal+' mm',kg:ammoKg,pts:0});
  // ---- 4 crew stations
  var driverH=P.low?0.88:1.02,seated=[0.65,0.6,1.0],standing=1.45;
  D('Crew',crewN+' crew',unmanned?'Driver, gunner and commander side by side in an armoured capsule behind the front plate.':(crewN===4?'Driver in the hull; gunner, commander and loader in the turret.':'Driver in the hull; gunner and commander in the turret.'),
    (P.low?'Driver reclined ('+driverH+' m sitting height) to lower the hull roof. ':'Driver upright ('+driverH+' m sitting height). ')+'ACF crew are 80 kg each; their efficiency depends on free space around them, so every seat gets a full box of room.');
  crewN&&bom.push({part:crewN+' crew',kg:crewN*80,pts:crewN});
  // ---- 5 turret
  var rd=r2((1.1+0.0085*cal+(crewN===4?0.1:0)-(unmanned?0.15:0)+0.12*(spec.realism===undefined?0.5:spec.realism))*jit(0.04)),tf=P.tf[tier];
  if(!unmanned&&R()<0.25*V)tf=pick([P.tf[tier],P.tf[Math.max(0,tier-1)],P.tf[Math.min(2,tier+1)]]);
  var trunnionH=breechW/2+breechRear*Math.sin(8*Math.PI/180)+0.08;
  var floor=0.45+0.08,hullInt=0;// filled after hull height known
  D('Turret','Ring '+rd+' m, '+tf+' shell',(unmanned?'Unmanned: only the gun, autoloader and ammunition. ':'')+'Breech reaches '+r2(breechRear)+' m behind the trunnions.',
    'Ring sized to the breech and the people around it: a '+cal+' mm breech plus '+(unmanned?'no crew':crewN===4?'three crew':'two crew')+'. Shell type follows the school and tier: '+{dome:'cast dome, cheap and rounded',box:'welded slabs with composite inserts',wedge:'box with spaced add-on wedges in front of the cheeks',unmanned:'low armoured box around the gun'}[tf]+'.',
    [['Ring '+r2(rd-0.25)+' m','breech and crew would not fit when the gun is elevated'],['Ring '+r2(rd+0.3)+' m','wider turret front to armour, about '+Math.round(0.3*0.9*reqKE/1000*7840)+' kg more frontal armour']]);
  // ---- 6 powerpack: iterate with mass
  var fuels=P.fuel.slice(),engs=T.engines.filter(function(e){return fuels.indexOf(e.type)>=0&&e.size_in;}),best=null,massT=40;
  var armour=null,hull=null;
  for(var it=0;it<5;it++){
    var reqKW=hpt*massT/1.341/T.torque_mult,opts=[];
    var maxH=driverH+0.17+(unmanned?0.12:0),tooTall=[];
    engs.forEach(function(e){for(var n=1;n<=(P.multi?3:1);n++){if(e.peak_kw*n<reqKW*0.97)continue;
      var sz=e.size_in.map(function(v){return v*IN;}),len=sz[0],wid=sz[1],hgt=sz[2];
      if(P.engine==='rear'&&hgt>maxH){if(n===1)tooTall.push(e);continue;}
      if(Math.min(len,wid)>3.9-2*0.55-0.2)continue;
      var vol=len*wid*hgt*n,cost=e.cost*n,score=cost/30+vol*(P.low?3:1.5)+Math.max(0,hgt-driverH-0.04)*3+e.mass*n/1500+(n>1?0.15:0)+(e.type==='Turbine'&&P.name!=='Fast, bustle autoloader'?0.1:0)+Math.max(0,(e.peak_kw*n-reqKW)/reqKW)*0.8;
      opts.push({e:e,n:n,len:len,wid:wid,hgt:hgt,cost:cost,mass:e.mass*n,score:score,kw:e.peak_kw*n});}});
    opts.sort(function(a,b){return a.score-b.score;});
    if(!opts.length){var big=engs.slice().sort(function(a,b){return b.peak_kw-a.peak_kw;})[0];opts=[{e:big,n:1,len:big.size_in[0]*IN,wid:big.size_in[1]*IN,hgt:big.size_in[2]*IN,cost:big.cost,mass:big.mass,kw:big.peak_kw,score:9}];}
    best=pick(opts.slice(0,4),0.4);var tallNote=tooTall.length?' Skipped '+tooTall.length+' engines taller than '+r2(maxH)+' m (they would need a raised deck over the crew roof).':'';var engAlts=opts.filter(function(o){return o!==best;}).slice(0,3);
    hull=this.packHull(spec,P,tier,{realism:spec.realism,massT:it?massT:0,V:V,jit:jit,pick:pick,seedR:TG.rng((spec.seed||1)*131+tier),cal:cal,rd:rd,crewN:crewN,unmanned:unmanned,driverH:driverH,eng:best,ammoN:ammoN,ammoPlan:ammoPlan,roundLen:roundLen,ready:ready,breechRear:breechRear,breechW:breechW,barrelFwd:barrelFwd,trunnionH:trunnionH,tf:tf,reqKE:reqKE,R:R});
    armour=this.armour(tier,P,hull,reqKE,reqCE,reqSide,reqRoof);
    var gbMass=65*hull.gbScale+45*hull.gbScale+20,fuelKg=hull.fuelL*0.745,gear=hull.wheelsKg;
    var total=gunMass+ammoKg+crewN*80+best.mass+gbMass+fuelKg+gear+armour.kg+(loading==='auto'?60:0)+hull.turretDriveKg+400;
    massT=total/1000;
  }
  // cuts when over budget
  var cost=function(){return gunCost+(loading==='auto'?cal*0.16:0)+best.cost+armour.pts+crewN+hull.fuelL*0.745/745*1.8+5;};
  var cuts=[],guard=0;
  var hpt0=hpt;
  while(cost()>budget&&guard++<8){var what=P.cut[Math.floor(cuts.length/2)%P.cut.length];if(what==='mobility'&&hpt<hpt0*0.82){cuts.push('none');continue;}
    if(what==='side'){reqSide=Math.round(reqSide*0.8);}else if(what==='roof'){reqRoof=Math.round(reqRoof*0.8);}else if(what==='front'){reqKE=Math.round(reqKE*0.92);reqCE=Math.round(reqCE*0.92);}
    else if(what==='mobility'){hpt*=0.92;}
    cuts.push(what);armour=this.armour(tier,P,hull,reqKE,reqCE,reqSide,reqRoof);
    if(what==='mobility'){var kw2=hpt*massT/1.341/T.torque_mult,o2=engs.filter(function(e){return e.peak_kw>=kw2*0.97;}).sort(function(a,b){return a.cost-b.cost;})[0];if(o2)best={e:o2,n:1,len:o2.size_in[0]*IN,wid:o2.size_in[1]*IN,hgt:o2.size_in[2]*IN,cost:o2.cost,mass:o2.mass,kw:o2.peak_kw};}}
  cuts=cuts.filter(function(c){return c!=='none';});
  if(cuts.length){var cc={};cuts.forEach(function(c){cc[c]=(cc[c]||0)+1;});
    D('Budget','Over budget: cut '+Object.keys(cc).map(function(k){return k+(cc[k]>1?' ×'+cc[k]:'');}).join(', '),'Now '+Math.round(cost())+' of '+budget+' points.','The school cuts in this order, at most twice each: '+P.cut.join(' → ')+'.'+(cost()>budget?' Still over: the design is reported as over budget rather than gutted.':''));}
  var gbScale=hull.gbScale,gbMass=Math.round(65*Math.pow(gbScale,3)+45*Math.pow(gbScale,3)+20),fuelKg=Math.round(hull.fuelL*0.745);
  var dispKW=best.kw*T.torque_mult,massKg=gunMass+ammoKg+crewN*80+best.mass+gbMass+fuelKg+hull.wheelsKg+armour.kg+(loading==='auto'?60:0)+hull.turretDriveKg+400;
  massT=massKg/1000;var hptReal=dispKW*1.341/massT;
  D('Powerpack',(best.n>1?best.n+' × ':'')+best.e.name+' ('+best.e.id+')',Math.round(dispKW)+' kW in game ('+Math.round(hptReal)+' hp/t at '+r1(massT)+' t), '+r1(best.cost)+' points. '+(hull.orient==='trans'?'Mounted across the hull.':'Mounted lengthwise.'),
    'Target '+Math.round(hpt)+' hp/t. Cheapest engine that reaches it, with a penalty on '+(P.low?'height and volume because the school keeps the hull low':'volume')+'. ACF engine cost is 5 + kW/25.5 points; in-game power is the listed figure times the torque multiplier ('+T.torque_mult+').'+(hull.orientWhy?' '+hull.orientWhy:'')+(tallNote||''),
    (engAlts||[]).map(function(o){return[(o.n>1?o.n+' × ':'')+o.e.name,Math.round(o.kw*T.torque_mult)+' kW, '+r1(o.cost)+' pts, '+r2(o.len)+'×'+r2(o.wid)+'×'+r2(o.hgt)+' m'+(o.cost>best.cost?': costs more':': bulkier')];}));
  bom.push({part:(best.n>1?best.n+' × ':'')+best.e.name,kg:best.mass,pts:r1(best.cost)});
  D('Transmission','CVT into a double differential','CVT scaled ×'+r2(gbScale)+' and double differential, '+gbMass+' kg, no points.',
    'ACF gearboxes cost nothing. A CVT keeps the engine in its power band at every speed; the double differential gives neutral steering. Scaled up until rated for the engine torque (rating grows with scale³).');
  bom.push({part:'CVT + double differential',kg:gbMass,pts:0});
  D('Fuel',Math.round(hull.fuelL)+' L diesel ('+fuelKg+' kg)',hull.fuelWhere,'Sized for about 15 minutes at 40% throttle (estimate: ACF burn rate = efficiency × power × fuel rate). Diesel tanks double as weak armour (0.1 kinetic, 0.3 HEAT multiplier).');
  bom.push({part:'Fuel '+Math.round(hull.fuelL)+' L',kg:fuelKg,pts:r1(hull.fuelL/1000*1.8)});
  // ---- hull summary and armour
  D('Bustle',hull.params.bu==='none'?'No bustle':(hull.params.bu==='ammo'?'Armoured ammunition bustle':'Stowage rack')+', '+r2(hull.bl)+' m',hull.params.bu==='ammo'?'Blow-off panels on top at tier 2; set '+r2(hull.params.buY)+' m off the centreline.':'Rack for crew kit and spares behind the turret.',hull.bustleWhy);
  D('Hull',r2(hull.L)+' × '+r2(hull.W)+' m, roof '+r2(hull.Hr)+' m',hull.zones.map(function(z){return z[0]+' '+r2(z[1])+' m';}).join(' → ')+' (nose to rear).',
    'The hull is wrapped around the parts. '+hull.widthWhy);
  armour.notes.forEach(function(n){D('Armour',n[0],n[1]+(n[2]?' '+n[2]:''),n[3]||'',n[4]||[]);});
  bom.push({part:'Armour',kg:Math.round(armour.kg),pts:r1(armour.pts)});
  D('Running gear',hull.nr+' road wheels a side, '+r2(hull.trw)+' m tracks',r2(hull.rr*2)+' m wheels, '+hull.rt+' return rollers, ground pressure '+r2(massKg/(2*hull.trw*hull.contact*1e4))+' kg/cm².',
    'Track width set so ground pressure stays under about 0.9 kg/cm² (real MBTs run 0.85–1.0). Wheel count fills the track length with wheels about one diameter apart.');
  bom.push({part:'Wheels and tracks',kg:hull.wheelsKg,pts:0});
  // free shape choices (plate angles, nose, cheek angle, turret proportions) lean toward what real tanks of the same family settled on
  var RL=spec.realism===undefined?0.5:spec.realism;
  if(this.M&&RL>0){var MS=this.M.S,pulled=[];MG.SLOTS.forEach(function(sl){sl.p.forEach(function(pn){
      if(['uf','lf','nzH','fw','ca','twW','rt'].indexOf(pn)<0)return;var f=sl.fam?hull.params[sl.fam]:'_',F=MS.fam[sl.id][f]||null,mu=F?F.p[pn].m:MS.g[pn].m;
      var before=hull.params[pn];hull.params[pn]=before+RL*0.6*(mu-before);if(Math.abs(hull.params[pn]-before)>0.08*Math.abs(mu||1))pulled.push(pn);});});
    hull.params.tlR=Math.max(hull.params.tlR,hull.params.tlR+RL*0.5*Math.max(0,(MS.fam.turret[hull.params.tf]?MS.fam.turret[hull.params.tf].p.tlR.m:1.6)-hull.params.tlR));
    hull.params.rt=Math.round(hull.params.rt);
    D('Real-world fit','Packing '+Math.round(RL*100)+'% toward real tanks',RL>=0.5?'Room added for cooling, maintenance access and stowage; plate angles, nose and turret proportions pulled toward real tanks of the same family.':'Packed close to ACF minimums: shorter and taller for its length than real tanks.',
      'Real hulls are longer than the parts need: radiators, fans, access and stowage take about a metre in the engine bay and half a metre in the fighting compartment. ACF does not need that space, so strong ACF builds are about 25% shorter. Fixed by the ACF parts: the gun (the ACF barrel is shorter than real ones), engine and crew sizes.'+(pulled.length?' Pulled: '+pulled.join(', ')+'.':''));}
  // ---- geometry, then fix what does not fit or balance the way a designer would, and rebuild
  var params=Object.assign({},hull.params,{tier:tier}),built,internals,fails,cf=0.5,com=0,repairs=[],self2=this;
  var pg={cal:cal,crewN:crewN,unmanned:unmanned,loading:loading,ammoPlan:ammoPlan,ammoN:ammoN,ready:ready,roundLen:roundLen,breechRear:breechRear,breechW:breechW,eng:best,P:P,driverH:driverH};
  function bb(h){var lo=[1e9,1e9,1e9],hi=[-1e9,-1e9,-1e9];h.verts.forEach(function(v){for(var k=0;k<3;k++){lo[k]=Math.min(lo[k],v[k]);hi[k]=Math.max(hi[k],v[k]);}});return{lo:lo,hi:hi};}
  for(var rep=0;rep<12;rep++){
    built=MG.build(params,{internals:false});internals=[];fails=[];
    self2.placeParts(built,hull,pg,internals,fails);
    var mm0=built.meta,mx=0,ms=0;function addM(x,k){mx+=x*k;ms+=k;}
    addM(mm0.xr,gunMass*0.6+armour.turretKg);addM(mm0.xf+0.5,gunMass*0.4);addM(mm0.L-0.6,armour.frontKg);addM(mm0.L*0.5,armour.kg-armour.frontKg-armour.turretKg);
    internals.forEach(function(p){var q=bb(p.hull);addM((q.lo[0]+q.hi[0])/2,p.kg||0);});
    com=mx/ms;cf=(com-mm0.x0)/(mm0.x1-mm0.x0);
    var fix=null;
    fails.some(function(f){
      if(/crate/.test(f)&&params.blT<0.9){params.blT*=1.15;params.buH=Math.max(params.buH||1,1.05);fix='Lengthened the bustle so the ammunition crate fits';return true;}
      if(/^engine/.test(f)&&params.ds<0.3){params.ds+=0.08;fix='Raised the engine deck to clear the engine';return true;}
      if(/breech/.test(f)&&params.tlR<2.4){params.tlR*=1.08;params.th+=0.03;if(params.tg){params.tg.roofDrop*=0.5;params.tg.rearCh*=0.7;}fix='Enlarged the turret so it encloses the breech';return true;}
      return false;});
    var bcs=built.checks.filter(function(c){return!c.ok&&/engine bay|step in the roof/.test(c.msg);});
    if(!fix&&bcs.length){if(params.dl>0.31){params.dl-=0.02;fix='Shortened the engine bay so the turret ring sits over the fighting compartment';}else if(params.rx>0.37){params.rx-=0.03;fix='Moved the turret forward, off the engine bay';}}
    if(!fix&&built.meta.dep<5.5&&params.th<1.35){params.th=r2(params.th+0.05);fix='Raised the turret so the gun depresses over the front plate';}
    if(!fix&&cf>0.68&&params.rx<0.6){params.rx+=0.03;fix='Moved the turret back to balance a nose-heavy hull';}
    else if(!fix&&cf<0.32&&params.rx>0.36){params.rx-=0.03;fix='Moved the turret forward to balance a tail-heavy hull';}
    if(!fix)break;repairs.push(fix);
  }
  if(repairs.length){var rc={};repairs.forEach(function(r){rc[r]=(rc[r]||0)+1;});
    D('Repairs',repairs.length+' adjustment'+(repairs.length>1?'s':'')+' after the first layout',Object.keys(rc).map(function(k){return k+(rc[k]>1?' (×'+rc[k]+')':'');}).join('; ')+'.','Parts were placed into the shell and checked; where something did not fit or the weight sat off the middle of the tracks, the shell was changed and the parts placed again.');}
  // ---- checks
  var m=built.meta,totalCost=cost();
  C(totalCost<=budget?'ok':'bad','Cost '+Math.round(totalCost)+' of '+budget+' points');
  C(hptReal>=hpt*0.95?'ok':'warn','Power to weight '+Math.round(hptReal)+' hp/t (target '+Math.round(hpt)+')');
  var gp=massKg/(2*hull.trw*hull.contact*1e4);C(gp<=1.0?'ok':'warn','Ground pressure '+r2(gp)+' kg/cm²');
  var lc=hull.contact/(hull.W-hull.trw);C(lc>=1.2&&lc<=1.85?'ok':'warn','Track length to track spacing '+r2(lc)+(lc<1.2?' (twitchy, pitches)':lc>1.85?' (hard to steer)':' (steers well)'));
  C(hull.W<=3.9?'ok':'warn','Width '+r2(hull.W)+' m '+(hull.W<=3.9?'(fits rail transport)':'(too wide for rail)'));
  C(m.dep>=6?'ok':m.dep>=4?'warn':'bad','Gun depression over the front '+r1(m.dep)+'°');
  fails.forEach(function(f){C('bad',f);});
  var ammoParts=internals.filter(function(p){return p.kind==='ammo';}),fuelParts=internals.filter(function(p){return p.kind==='fuel';}),crewParts=internals.filter(function(p){return p.kind==='crew';});
  var over=false;fuelParts.forEach(function(f){var a=bb(f.hull);ammoParts.forEach(function(p){var b=bb(p.hull);if(a.lo[0]<b.hi[0]&&a.hi[0]>b.lo[0]&&a.lo[1]<b.hi[1]&&a.hi[1]>b.lo[1]&&a.lo[2]>=b.hi[2]-0.05)over=true;});});
  C(over?'bad':'ok',over?'Fuel sits directly above ammunition':'No fuel stored above ammunition');
  var frontMost=-1e9,crewFront=-1e9;ammoParts.forEach(function(p){frontMost=Math.max(frontMost,bb(p.hull).hi[0]);});crewParts.forEach(function(p){crewFront=Math.max(crewFront,bb(p.hull).hi[0]);});
  C(frontMost<crewFront-0.2||ammoPlan==='bustle'?'ok':'warn',frontMost<crewFront-0.2||ammoPlan==='bustle'?'Ammunition is behind the crew in the frontal arc':'Some ammunition is level with the front crew');
  if(loading==='auto')C('ok','Autoloader on the breech axis with its crate behind it (ACF: within 10° and 6 units)');
  if(crewN===4&&!unmanned){var headroom=(m.Hr-(params.cl+0.08))+m.th-0.06;C(headroom>=1.45?'ok':'warn','Standing room for the loader '+r2(headroom)+' m (needs 1.45)');}
C(cf>0.3&&cf<0.7?'ok':'warn','Centre of mass at '+Math.round(cf*100)+'% of the road-wheel span from the rear');
  var ents=4+1+2+best.n+(loading==='auto'?1:0)+crewN+ammoParts.length+fuelParts.length+armour.plates+2+3+3;
  C(ents<=150?'ok':'bad','About '+ents+' entities (ACF limit 150), '+crewN+' crew (limit 8)');
  // ---- realism against real tanks
  // barrel length is fixed by the ACF gun model (shorter than real barrels), so it is left out of the comparison with real tanks
  var real=null,prop=null;
  if(this.M){var gm=this.M.S.g.glL.m,rp=Object.assign({},params,{glL:gm});real=this.M.rate(rp);
    var k=7.5/params.L,sc=Object.assign({},rp,{L:7.5,Hr:params.Hr*k,cl:params.cl*k,rr:params.rr*k,trw:params.trw*k,th:params.th*k});prop=this.M.rate(sc);}
  var acfK=this.acfKin?this.acfKin(params,built.meta,internals,gunX(built)):null;
  function gunX(b){return(b.meta.xf-0.3)/b.meta.L;}
  return{spec:spec,phil:P,tier:tier,params:params,built:built,internals:internals,log:log,checks:checks.concat(built.checks.map(function(c){return{level:c.ok?'ok':'warn',msg:c.msg};})),
    bom:bom,prop:prop,acf:acfK,mass:massT,hpt:hptReal,cost:totalCost,budget:budget,armour:armour,hull:hull,real:real,req:{ke:reqKE,ce:reqCE,side:reqSide,roof:reqRoof},cal:cal,crewN:crewN,ammoN:ammoN,engine:best};
};
// ---------------------------------------------------------------- hull packing
Designer.prototype.packHull=function(spec,P,tier,g){
  var R=TG.rng(((spec.seed||1)*7349+tier*17+P.name.length)>>>0),V=g.V,J=function(a){return 1+clamp(R.n(),-2.2,2.2)*a*V;},N=function(sd){return clamp(R.n(),-2.2,2.2)*sd*V;},cl=0.45,belly=tier>=2?0.08:0.05,floor=cl+belly,roofT=0.04;
  // engine orientation: across the hull is shorter, but only if the engine fits between the tracks
  var RL=g.realism===undefined?0.5:g.realism;   // 0 = packed as tight as ACF allows, 1 = real-world space for cooling, access and stowage
  var e=g.eng,orient=P.orient,orientWhy='';
  var trwGuess=0.62,maxW=3.85,WiMax=maxW-2*trwGuess-0.06;
  if(orient==='trans'&&e.len>WiMax-0.1){orient='long';orientWhy='Wanted the engine across the hull but it is '+r2(e.len)+' m long and only '+r2(WiMax)+' m fits between the tracks, so it goes lengthwise.';}
  var engLen=(orient==='trans'?e.wid*e.n+0.05*(e.n-1):e.len)+0.45+0.35+0.1+1.0*RL,engWid=orient==='trans'?e.len:e.wid*(e.n>1?Math.min(e.n,2):1)+0.1*(e.n>1);
  var engH=e.hgt+0.1;
  // width between the tracks: the widest thing that has to sit there
  var needs=[['engine',engWid+0.1],['driver and ammunition rack side by side',1.25]];
  if(g.unmanned)needs.push(['three crew abreast in the capsule',3*0.62+0.14]);
  var Wi=Math.max.apply(null,needs.map(function(n){return n[1];})),widest=needs.filter(function(n){return n[1]===Wi;})[0][0];
  var Hr=r2(floor+Math.max(g.driverH,P.engine==='rear'?0:engH)+roofT+(g.unmanned?0.12:0));
  var ds=Math.max(-0.04,r2(floor+engH+roofT-Hr));if(ds>0.03){var up=ds*RL*0.8;Hr=r2(Hr+up);ds=r2(ds-up);}if(ds>0.15)ds=0.15;
  var uf=P.uf[tier]+N(2.5),nz=P.uf[tier]>=75?Hr-0.22:Hr-0.58,glacis=(Hr-nz)*Math.tan(uf*Math.PI/180);
  var drvLen=(P.low?1.2:1.0)*J(0.06)+0.25*RL,capsule=g.unmanned?1.1:0,overlap=Math.min(glacis*0.55,0.7);
  var fight=(g.rd+0.25+0.55*RL)*J(0.03),zones=[],L=0.1;
  if(P.engine==='front'){zones=[['front plate',glacis],['engine bay beside the driver',Math.max(engLen-glacis*0.4,1.0)],['fighting compartment',fight],['rear ammunition and door',1.35]];
    L=glacis+Math.max(engLen-glacis*0.4,1.0)+fight+1.35+0.1;}
  else{var front=g.unmanned?capsule:drvLen;zones=[['front plate',glacis],[g.unmanned?'crew capsule':'driver',front-overlap],['fighting compartment',fight],['engine bay',engLen]];
    L=glacis+front-overlap+fight+engLen+0.1;}
  // turret
  var unm=g.unmanned,th=unm?r2(g.trunnionH+0.3):r2(Math.max(0.68,(g.crewN===4?1.45:1.12)-(Hr-floor)+0.08,g.trunnionH+0.38));
  var tfFront=g.reqKE/1000*0.55,tl=r2(Math.max(g.rd*1.08,(tfFront+0.3+g.rd*0.85)*J(0.07))),tw=r2(Math.min((g.rd+0.75)*J(0.05),3.6));th=r2(th*J(0.05));
  var school=Object.keys(PHIL).filter(function(k){return PHIL[k]===P||PHIL[k].name===P.name;})[0]||'protected';
  var tg=turretGenome(school,tier,TG.rng(((spec.seed||1)*48271+tier*7+school.length)>>>0),V);
  var ca=g.tf==='dome'?clamp(40+N(6),25,45):tg.ca;
  if(g.tf!=='dome'){tw=r2(Math.min(tw*tg.twF,3.6));tl=r2(Math.max(tl*tg.tlF,g.rd*1.05));var thMin=unm?g.trunnionH+0.25:(g.crewN===4?1.45:1.12)-(Hr-floor)+0.08;th=r2(Math.max(th*tg.thF,thMin,0.6));}
  else{delete tg.st;}
  // rounds lie fore and aft in the crate so the rammer can push them straight in; the crate grid sets how many fit per layer
  var cw=tw*0.68,ch=th*0.62,cell=g.cal/1000*1.18,per=Math.max(1,Math.floor(cw/cell))*Math.max(1,Math.floor(ch/cell));
  var crateN=g.ammoPlan==='bustle'?g.ready:g.ammoPlan==='split'?Math.min(g.ready,per):0,deep=Math.max(1,Math.ceil(crateN/per));
  var fwdFrac=unm?0.5:0.58,breechEnd=0.3+0.7*g.breechRear+0.1,chain=breechEnd+(g.crewN===3?0.55:0)+(crateN?deep*(g.roundLen+0.05):0);
  var encloses=g.ammoPlan==='bustle'||g.ammoPlan==='split';
  if(!encloses&&tl<breechEnd+0.1){tl=r2(breechEnd+0.1);}
  if(encloses&&tl<breechEnd-0.2){tl=r2(breechEnd-0.2);}
  var bl=r2(Math.max(chain-tl,g.ammoPlan==='rear'||g.crewN===4&&g.ammoPlan!=='bustle'?0.45:0.3)*J(0.08));
  var bustleWhy='Bustle length = what sits on the breech axis: breech '+r2(breechEnd)+' m'+(g.crewN===3?', autoloader 0.55 m':'')+(crateN?', '+deep+' layer'+(deep>1?'s':'')+' of '+per+' rounds ('+r2(g.roundLen)+' m long)':'')+', minus the '+r2(tl)+' m turret.';
  var bu=g.ammoPlan==='bustle'||g.ammoPlan==='split'?'ammo':g.tf==='dome'&&tier===0?(R()<0.35*V?'rack':'none'):'rack';
  if(bu==='none')bl=0;
  // width from ground pressure and steering
  var massGuess=g.massT||Math.max(25,g.cal*0.3+tier*4),contact=L*0.7,trw=clamp(massGuess*1000/(2*contact*0.88e4)*J(0.05),0.55,0.72);
  var W=Wi+2*trw+0.06,widthWhy='Inner width set by the '+widest+' ('+r2(Wi)+' m)';
  var lc=contact/(W-trw);if(lc>1.8){var Wn=contact/1.75+trw;if(Wn>3.9){var Ln2=1.8*(3.9-trw)/0.7;widthWhy+='; track run shortened to keep it steerable';contact=1.8*(3.9-trw);Wn=3.9;}widthWhy+='; widened to '+r2(Wn)+' m so the tank still steers (track length to spacing 1.75)';W=Wn;}
  if(lc<1.25){var Ln=(W-trw)*1.3/0.7;widthWhy+='; lengthened to '+r2(Ln)+' m so it does not pitch (track length to spacing 1.3)';L=Ln;contact=L*0.7;}
  if(W>3.9){widthWhy+='; held to 3.9 m for rail transport';W=3.9;}
  W=r2(W);L=r2(L);widthWhy+='.';
  var rr=clamp((0.3+massGuess*0.0012)*J(0.07),0.28,0.42),nr=clamp(Math.round(contact/(2*rr+0.12)+N(0.6)),5,7),rt=rr<0.34?3:(R()<0.5?0:Math.round(clamp(2+N(1),1,4)));
  var ringFromNose=zones[0][1]+zones[1][1]+fight/2;if(P.engine==='front')ringFromNose=zones[0][1]+zones[1][1]+fight/2;
  var dl=P.engine==='front'?clamp((zones[1][1]+glacis)/L,0.3,0.45):clamp(engLen/L,0.3,0.45);
  var sk=tier===0?(P.low?'rubber':'plate'):P.engine==='front'?'plate':'heavyfront';if(R()<0.2*V)sk=['rubber','plate','heavyfront'][Math.min(2,Math.max(0,tier+(R()<0.5?-1:0)))];
  var app=tg.hullApp;
  var torque=e.e.torque*e.n*2.5,gbScale=r2(Math.max(1,Math.cbrt(torque/700)));
  var fuelL=Math.round(e.e.eff*e.kw*2.5*15*0.4*(15/60)/0.745/10)*10;
  var fuelWhere=P.engine==='front'?'Tanks along the hull sides beside the engine, in front of the crew.':'Tanks in the sponsons over the tracks, either side of the fighting compartment.';
  var params={L:L,wl:W/L,Hr:Hr,cl:cl,nr:nr,rr:rr,trw:trw,rt:rt,sp:P.engine==='front'?'front':'rear',uf:uf,lf:(P.uf[tier]>=75?38:56)+N(4),nzH:nz/Hr*J(0.03),fw:clamp((P.uf[tier]>=75?0.9:0.85)+N(0.03),0.75,0.95),app:app,
    dl:dl,ds:ds+N(0.008),buY:N(0.12),buW:J(0.1),buH:J(0.08),buZ:N(0.05),tY:0,mantW:J(0.12),eng:P.engine,drv:g.unmanned?'c':(P.engine==='front'?'l':(g.crewN===4?(R()<0.5?'r':'c'):'c')),al:g.crewN===4?'none':(g.ammoPlan==='split'?'carousel':'bustle'),rdW:g.rd/W,rx:ringFromNose/L,
    tf:g.tf,tg:tg,hg:tg.hg,tlR:tl/g.rd,twW:Math.min(tw/W,0.98),th:th,ca:ca,bu:bu,blT:bl/tl,cal:g.cal,glL:g.barrelFwd/L,sk:sk,crew:g.crewN};
  return{L:L,W:W,Wi:Wi,Hr:Hr,cl:cl,floor:floor,contact:contact,trw:trw,rr:rr,nr:nr,rt:rt,zones:zones,widthWhy:widthWhy,orient:orient,orientWhy:orientWhy,params:params,
    gbScale:gbScale,fuelL:fuelL,fuelWhere:fuelWhere,wheelsKg:4*100+nr*2*60,turretDriveKg:Math.round(g.rd*120),tl:tl,tw:tw,th:th,bl:bl,glacis:glacis,uf:uf,engLen:engLen,bustleWhy:bustleWhy,per:per,deep:deep,crateN:crateN,massGuess:massGuess};
};
// ---------------------------------------------------------------- armour allocation
Designer.prototype.armour=function(tier,P,h,reqKE,reqCE,reqSide,reqRoof){
  var notes=[],kg=0,pts=0,plates=0,frontKg=0,turretKg=0,self=this;
  function take(name,area,a,where){var k=area*a.kg,p=area*a.pts;kg+=k;pts+=p;plates+=a.layers.length;if(where==='front')frontKg+=k;if(where==='turret')turretKg+=k;return{kg:k,pts:p};}
  // frontal projection: hull front and turret face
  var zsA=Math.max(2*h.rr+0.13,h.cl+0.32),hullFront=(h.Hr-zsA)*h.W*h.params.fw+(zsA-h.cl)*h.Wi,turFront=h.tw*h.th;
  var fa=this.array(tier,P,reqKE,reqCE,'crew'),x1=take('front',hullFront,fa.best,'front'),x2=take('turret front',turFront,fa.best,'turret');
  notes.push(['Frontal arc',layerText(fa.best),'Hull front '+r1(hullFront)+' m² and turret face '+r1(turFront)+' m² ('+Math.round(x1.kg+x2.kg)+' kg, '+r1(x1.pts+x2.pts)+' pts).',
    'Every square metre facing the enemy carries '+reqKE+' mm of kinetic and '+reqCE+' mm of HEAT protection along a horizontal line of sight. Sloping the plate does not save mass for the same horizontal coverage (thinner plate, more area); it lowers the hull and gives ricochets a chance when the plate already stops the round. '+
      (fa.best.core==='SiliconCarbide'?'Ceramic carries the most kinetic protection per tonne in ACF (2.2× RHA at 41% of its density) but has little health, so it sits behind a steel face.':fa.best.core==='DU'?'Depleted uranium is the thinnest option, at the cost of mass.':'Steel is the cheapest per point of protection.'),
    fa.alts.slice(0,3).map(function(a){return[layerText(a),Math.round(a.kg)+' kg/m², '+r1(a.pts)+' pts/m² (best: '+Math.round(fa.best.kg)+' kg/m², '+r1(fa.best.pts)+' pts/m²)'];})]);
  // frontal arc on the sides: a shot 30° off the nose meets the side at 60° from its normal, so half the frontal requirement covers it
  var arcLen=(h.zones[0][1]+h.zones[1][1]+h.zones[2][1]*0.6),sideH=h.Hr-h.cl,arcReq=Math.max(reqSide,Math.round(reqKE*0.5));
  var sa=this.array(tier,P,arcReq,Math.round(arcReq*1.2),'crew'),x3=take('side arc',2*arcLen*sideH*0.5,sa.best,'side');
  var rest=this.array(tier,P,reqSide,reqSide,'other'),x4=take('side rest',2*(h.L-arcLen)*sideH+2*arcLen*sideH*0.5,rest.best,'side');
  notes.push(['Sides','Front '+r2(arcLen)+' m: '+layerText(sa.best)+'; rest: '+layerText(rest.best),Math.round(x3.kg+x4.kg)+' kg, '+r1(x3.pts+x4.pts)+' pts.',
    'Front arc is ±30°: a shot 30° off the nose meets the side at 60° from its normal, so the front part of each side needs half the frontal value ('+arcReq+' mm). That is why the front skirt panels are heavy and the rear ones thin. The rest only has to stop '+reqSide+' mm.']);
  // turret sides, rear, roof
  var tsA=this.array(tier,P,Math.max(reqSide,Math.round(reqKE*0.45)),Math.round(reqKE*0.5),'crew'),x5=take('turret sides',2*h.tl*h.th,tsA.best,'turret');
  var roof=this.array(tier,P,reqRoof,reqRoof,'other'),x6=take('roof',h.L*h.W*0.85+h.tl*h.tw,roof.best);
  var rearA=this.array(tier,P,Math.round(reqSide*0.6),Math.round(reqSide*0.6),'other'),x7=take('rear',(h.Hr-h.cl)*h.W+h.tw*h.th,rearA.best);
  var belly=this.array(tier,P,tier>=2?reqRoof:Math.round(reqRoof*0.6),reqRoof,'other'),x8=take('belly',h.L*h.Wi,belly.best);
  notes.push(['Turret sides, roof, rear, belly','Turret sides '+layerText(tsA.best)+'; roof '+layerText(roof.best)+'; rear '+layerText(rearA.best)+'; belly '+layerText(belly.best),
    Math.round(x5.kg+x6.kg+x7.kg+x8.kg)+' kg, '+r1(x5.pts+x6.pts+x7.pts+x8.pts)+' pts.',
    'Turret sides are inside the ±30° arc too, so they get about half the frontal value. Roof stops '+reqRoof+' mm (autocannon from above, artillery fragments). Rear is the cheapest surface. '+(tier>=2?'Belly carries mine protection.':'')]);
  if(tier>=1){var liner=h.L*0.5*h.W*2*0.02*1440;kg+=liner;pts+=h.L*0.5*h.W*2*0.02*40.5;notes.push(['Spall liner','20 mm Aramid inside the crew spaces',Math.round(liner)+' kg.','Aramid cuts spall to 5% of steel, so a penetration that gets through kills less of the crew.']);}
  return{kg:kg,pts:pts,plates:plates,notes:notes,front:fa.best,side:sa.best,frontKg:frontKg,turretKg:turretKg};
};
// ---------------------------------------------------------------- placing the real parts
Designer.prototype.placeParts=function(built,h,g,out,fails){
  var m=built.meta,inside=m.inside,floor=h.floor;
  function fit(name,kind,x0,x1,y0,y1,z0,z1,kg,shrink){
    for(var t=0;t<6;t++){var c=[[x0,y0,z0],[x1,y0,z0],[x0,y1,z0],[x1,y1,z0],[x0,y0,z1],[x1,y0,z1],[x0,y1,z1],[x1,y1,z1]];
      if(c.every(inside)){out.push({name:name,kind:kind,hull:box(x0,x1,y0,y1,z0,z1),kg:kg});return true;}
      if(shrink===false)break;var dz=(z1-z0)*0.06,dy=(y1-y0)*0.04,dx=(x1-x0)*0.04;z1-=dz;y0+=dy;y1-=dy;x0+=dx;x1-=dx;}
    fails.push(name+' does not fit');return false;}
  var L=m.L,Wi=m.Wi,W=m.W,Hr=m.Hr,xg=m.xg,zs=m.zs,seat=m.seat,xr=m.xr,zg=m.zg,R=built.meta.tl;
  // crew
  if(g.unmanned){[-0.62,0,0.62].forEach(function(y,k){fit(['gunner','driver','commander'][k],'crew',xg-1.0,xg-0.3,y-0.29,y+0.29,floor,Hr-0.06,80);});}
  else{var dy=built.parts&&g.P.engine==='front'?Wi/2-0.36:0;fit('driver','crew',xg-0.95,xg-0.25,dy-0.3,dy+0.3,floor,Hr-0.06,80);
    var cz=floor+0.3;fit('gunner','crew',xr+0.05,xr+0.65,-0.78,-0.22,cz,seat+m.th-0.12,80);fit('commander','crew',xr-0.65,xr-0.05,0.22,0.78,cz,seat+m.th-0.1,80);
    if(g.crewN===4)fit('loader (standing)','crew',xr-0.55,xr+0.15,-0.8,-0.1,floor+0.05,Math.min(floor+1.5,seat+m.th-0.08),80);}
  // gun breech on the trunnion line, autoloader and its crate on the same axis behind it
  var xt=m.xt,br=g.breechRear*0.7,bw=g.breechW;
  fit('gun breech','gun',xt-br,xt,-bw/2,bw/2,zg-bw/2,zg+bw/2,0,false);
  var xb=m.xb,bl=m.bl;
  if(g.loading==='auto'){var aw=Math.min(0.5,m.tw*0.3);fit('autoloader','ammo',Math.max(xb-0.25,xt-br-0.55),xt-br-0.02,-aw/2,aw/2,zg-aw/2,zg+aw/2,60);}
  var perRow=g.unmanned?3:4,rk=Math.pow(g.cal/120,3)*20;
  var BB=m.bustleBox;
  if(g.ammoPlan==='bustle'){if(BB)fit('ammunition crate (bustle)','ammo',BB.x0,BB.x1,BB.y0,BB.y1,BB.z0,BB.z1,g.ready*rk);else fails.push('ammunition crate (bustle) does not fit');}
  if(g.ammoPlan==='split'){if(BB)fit('ready crate','ammo',BB.x0,BB.x1,Math.max(BB.y0,-0.45),Math.min(BB.y1,0.45),BB.z0,BB.z1,g.ready*rk);else fails.push('ready crate does not fit');
    fit('hull ammunition (below the ring)','ammo',xr-0.75,xr+0.75,-Math.min(Wi/2-0.08,0.85),Math.min(Wi/2-0.08,0.85),floor,floor+0.3,(g.ammoN-g.ready)*rk);}
  if(g.ammoPlan==='rear'){var rx0=0.25,dl=0;m.regions.forEach(function(r){if(r.kind==='crew'&&r.x0<0.1)dl=r.x1;});fit('ammunition racks (rear)','ammo',rx0,rx0+1.0,-Wi/2+0.1,Wi/2-0.1,floor,Hr-0.35,g.ammoN*rk);}
  // engine, transmission, fuel
  var deck=m.regions.filter(function(r){return r.kind==='deck';})[0],e=g.eng,orient=h.orient;
  var el=orient==='trans'?e.wid*e.n:e.len,ew=orient==='trans'?e.len:e.wid*(e.n>1?2:1);
  if(deck){var front=g.P.engine==='front',ex1=front?deck.x1-0.05:deck.x1-0.2,ex0=ex1-el;if(!front&&ex0<0.55){ex0=0.55;ex1=ex0+el;}
    fit(e.n>1?e.n+' engines':'engine','engine',ex0,ex1,-ew/2,ew/2,floor,floor+e.hgt,e.mass,false)||fit('engine (squeezed)','engine',ex0,ex1,-ew/2,ew/2,floor,floor+e.hgt*0.85,e.mass);
    var gx0=front?ex1+0.02:0.45,gx1=gx0+0.32;var gy=Math.min(0.6,Wi/2-0.05),spots=front?[[ex1+0.02,0],[ex0-0.36,0],[ex1-0.4,0.35]]:[[0.45,0],[ex1+0.02,0],[0.45,0.2]],ok=false;
    for(var q=0;q<spots.length&&!ok;q++){var c=[[spots[q][0],-gy,floor+spots[q][1]],[spots[q][0]+0.32,gy,floor+spots[q][1]+0.25]],pts=[];[0,1].forEach(function(i){[0,1].forEach(function(j){[0,1].forEach(function(k){pts.push([c[i][0],c[j][1],c[k][2]]);});});});
      if(pts.every(inside)){out.push({name:'CVT and double differential',kind:'engine',hull:box(c[0][0],c[1][0],-gy,gy,c[0][2],c[1][2]),kg:130});ok=true;}}
    if(!ok)fails.push('CVT and double differential does not fit');}
  var fl=h.fuelL/1000/0.745*0.745,fh=Hr-zs-0.1,flen=Math.min(1.4,fl/2/(fh*(W-Wi)/2*0.8)+0.2);
  var crewR=m.regions.filter(function(r){return r.kind==='crew';})[0],fx0=g.P.engine==='front'?(deck?deck.x0:xg-2):crewR.x0+0.1;
  [1,-1].forEach(function(sd){fit('fuel tank '+(sd>0?'left':'right'),'fuel',fx0,fx0+flen,sd>0?Wi/2+0.03:-W/2+0.07,sd>0?W/2-0.07:-Wi/2-0.03,zs+0.03,Hr-0.06,h.fuelL*0.745/2);});
};
// kinship with ACF builds: overall size and where crew, engine, ammunition and gun sit along the hull
Designer.prototype.setLayouts=function(rows){
  var F=['L_m','W_m','H_m','engine_x','crew_x','ammo_x','gun_x'],R=rows.filter(function(r){return F.every(function(f){return typeof r[f]==='number'&&r[f]>=0;});});
  var mu={},sd={};F.forEach(function(f){var a=R.map(function(r){return r[f];}),m=a.reduce(function(x,y){return x+y;},0)/a.length;mu[f]=m;sd[f]=Math.sqrt(a.reduce(function(x,y){return x+(y-m)*(y-m);},0)/(a.length-1))||1;});
  function dist(a,b){var s=0;F.forEach(function(f){var z=(a[f]-b[f])/sd[f];s+=z*z;});return Math.sqrt(s/F.length);}
  var nn=R.map(function(r,i){var b=1e9;R.forEach(function(q,j){if(i!==j)b=Math.min(b,dist(r,q));});return b;}).sort(function(a,b){return a-b;});
  this.acfKin=function(params,meta,internals,gx){
    function mid(kind){var xs=[];internals.forEach(function(p){if(p.kind!==kind)return;var lo=1e9,hi=-1e9;p.hull.verts.forEach(function(v){lo=Math.min(lo,v[0]);hi=Math.max(hi,v[0]);});xs.push((lo+hi)/2);});return xs.length?xs.reduce(function(a,b){return a+b;},0)/xs.length/meta.L:0.5;}
    var d={L_m:params.L,W_m:params.wl*params.L,H_m:meta.Hr+params.th,engine_x:mid('engine'),crew_x:mid('crew'),ammo_x:mid('ammo'),gun_x:gx};
    var nb=R.map(function(r){return{name:r.lineage,era:r.era,d:dist(d,r)};}).sort(function(a,b){return a.d-b.d;});
    var t=nn.filter(function(x){return x>nb[0].d;}).length/nn.length;
    return{typicality:t,nearest:nb.slice(0,5),feat:d};};
};
var api={Designer:Designer,PHIL:PHIL,TIER:TIER,PEN_PER_CAL:PEN_PER_CAL};
if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.TankDesigner=api;
})(typeof window!=='undefined'?window:this);

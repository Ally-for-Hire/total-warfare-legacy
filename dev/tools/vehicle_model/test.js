const TG=require('../site/tankgen.js'),fs=require('fs');
const M=JSON.parse(fs.readFileSync('/home/claude/vg/data/model.json')),LAY=JSON.parse(fs.readFileSync('/home/claude/vg/data/acf_layouts.json')).filter(r=>r.era==='volumetric'&&r.n_crew>=2);
const model=new TG.Model(M);
// 1. round trip: rebuild every real vehicle from its features at tier 2, measure it again, compare
let errs=[],rt=[];
M.real.forEach((r,i)=>{const f=model.toF(r.z);const v=TG.build(f,2,LAY[i%LAY.length]);const g=TG.measure(v,TG.carry(f));const z=model.toZ(g,M.cats.indexOf(r.cat));rt.push(model.dist(z,r.z));const b=TG.checkConvex(v);if(b.length)errs.push(r.id+': '+b.slice(0,2).join('; '));});
{const E={};M.real.forEach((r,i)=>{const f=model.toF(r.z);const v=TG.build(f,2,null);const g=TG.measure(v,TG.carry(f));const z=model.toZ(g,M.cats.indexOf(r.cat));z.forEach((x,j)=>{E[M.F[j]]=(E[M.F[j]]||[]);E[M.F[j]].push(x-r.z[j]);});});
const rows=Object.keys(E).map(k=>{const a=E[k],m=a.reduce((x,y)=>x+y,0)/a.length,rm=Math.sqrt(a.reduce((x,y)=>x+y*y,0)/a.length);return[k,m,rm];}).sort((a,b)=>b[2]-a[2]);console.log(rows.slice(0,22).map(r=>r[0]+' bias '+r[1].toFixed(2)+' rms '+r[2].toFixed(2)).join('\n'));}
rt.sort((a,b)=>a-b);console.log('round trip dist (build->measure) median %s p90 %s  | real NN median %s',rt[Math.floor(rt.length/2)].toFixed(3),rt[Math.floor(rt.length*0.9)].toFixed(3),M.nn_pct[2].toFixed(3));
console.log('convex failures on rebuilt real vehicles:',errs.length,errs.slice(0,5));
// 2. generated vehicles per category and tier
let rows=[];
M.cats.forEach(cat=>{[0,1,2].forEach(tier=>{let typ=[],kin=[],nov=[],cnt=[],fails=0,bad=0,typB=[],kinB=[];
  for(let s=1;s<=12;s++){const f=model.sample(cat,tier,s);const v=TG.build(f,tier,LAY[(s*7+tier)%LAY.length]);
    const a=model.rate(f,cat);typ.push(a.typicality);kin.push(a.kin);nov.push(a.novelty);
    const g=TG.measure(v,TG.carry(f));const b=model.rate(g,cat);typB.push(b.typicality);kinB.push(b.kin);
    cnt.push(v.parts.length);fails+=v.fails.length;bad+=TG.checkConvex(v).length;}
  const med=a=>a.slice().sort((x,y)=>x-y)[Math.floor(a.length/2)];
  rows.push([cat,tier,med(typ).toFixed(2),med(kin),med(nov).toFixed(2),med(typB).toFixed(2),med(kinB),med(cnt),fails,bad].join('\t'));});});
console.log('cat\ttier\ttyp(model)\tkin\tnovelty\ttyp(built)\tkin(built)\tparts\tfit-fails\tnonconvex');console.log(rows.join('\n'));
// 3. controls: a wonky vehicle must score low
const base=model.toF(M.real.find(r=>r.id==='gerpanther').z);
const wonky=Object.assign({},base);wonky.t_len=0.9;wonky.gun_tip=2.6;wonky.hull_w=0.95;for(let i=0;i<8;i++){wonky['h'+i+'_yt']=0.25+0.5*(i%2);wonky['h'+i+'_hw']=0.47;}
const ra=model.rate(base,'heavy_tank'),rb=model.rate(wonky,'heavy_tank');
console.log('control Panther: typicality %s kin %s | wonky: typicality %s kin %s',ra.typicality.toFixed(2),ra.kin,rb.typicality.toFixed(2),rb.kin);

const TG=require('./tankgen.js'),MG=require('./modgen.js'),DZ=require('./designer.js'),fs=require('fs');
const kit=JSON.parse(fs.readFileSync(__dirname+'/toolkit.json'));
const model=new MG.Model(require('./modern.js'));
const D=new DZ.Designer(kit,model);
let rows=[];
for(const ph of Object.keys(DZ.PHIL))for(const tier of [0,1,2]){let agg={n:0,fails:0,bad:0,warn:0,typ:[],mass:[],hpt:[],cost:[],L:[],W:[],cal:[],nonconvex:0};
  for(let seed=1;seed<=8;seed++){const d=D.design({philosophy:ph,tier,seed,vary:1});agg.n++;
    d.checks.forEach(c=>{if(c.level==='bad')agg.bad++;if(c.level==='warn')agg.warn++;});
    agg.typ.push(d.real.total);agg.mass.push(d.mass);agg.hpt.push(d.hpt);agg.cost.push(d.cost/d.budget);agg.L.push(d.hull.L);agg.W.push(d.hull.W);agg.cal.push(d.cal);
    d.built.parts.concat(d.internals).forEach(p=>{if(p.hull.faces.length<4)agg.nonconvex++;});
    if(seed===1&&tier===2&&process.argv[2]==='v'){console.log('\n==',ph);d.log.forEach(l=>console.log(' -',l.step,'|',l.title,'|',l.choice));d.checks.filter(c=>c.level!=='ok').forEach(c=>console.log('  !',c.level,c.msg));}
  }
  const med=a=>a.slice().sort((x,y)=>x-y)[Math.floor(a.length/2)],rng=a=>Math.min(...a).toFixed(1)+'-'+Math.max(...a).toFixed(1);
  rows.push([ph,tier,med(agg.typ).toFixed(2),rng(agg.mass),med(agg.hpt).toFixed(0),med(agg.cost).toFixed(2),rng(agg.L),rng(agg.W),rng(agg.cal),agg.bad,agg.warn,agg.nonconvex].join('\t'));}
console.log('phil\ttier\ttypical\tmass t\thp/t\tcost/budget\tL\tW\tcal\tbad\twarn\tnonconvex');console.log(rows.join('\n'));

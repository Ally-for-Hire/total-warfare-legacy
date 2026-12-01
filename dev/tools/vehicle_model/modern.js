// Modern main battle tanks as modules. Approximate values from public specifications and photographs,
// written by hand (no licensed low-poly modern set was found). Treat every number as an estimate.
// Units: metres, degrees, tonnes, mm. Hull frame: x forward, y left, z up.
// L hull length; W width over tracks without add-on skirts; Hr hull roof height; cl ground clearance; m combat mass
// al autoloader: none | carousel (under turret floor) | bustle      drv driver seat: l | c | r      eng engine: rear | front
// uf / lf upper / lower front plate angle from vertical; nz nose height; fw nose width / W; app add-on front: none | era | module
// tf turret shell: dome (cast) | box (welded slab) | wedge (spaced arrowhead) | unmanned
// rd ring diameter; rx ring centre from hull nose / L; tl turret length without bustle; tw turret width; th turret height over roof;
// ca cheek plan angle (0 = square front); bu bustle: none | rack | ammo; bl bustle length; cal calibre; glen barrel length
// dl engine deck length / L; ds deck height minus crew roof; nr road wheels a side; rr road wheel radius; sp sprocket: rear | front
// rt return rollers a side; trw track width; sk skirts: none | rubber | plate | heavyfront
(function(root){
var K='id n yr L W Hr cl m al drv eng uf lf nz fw app tf rd rx tl tw th ca bu bl cal glen dl ds nr rr sp rt trw sk'.split(' ');
var T=[
['t55','T-55',1958,6.2,3.27,1.6,.43,36,'none','l','rear',60,55,.9,.85,'none','dome',1.82,.38,2.4,2.3,.75,35,'none',0,100,5.35,.38,-.04,5,.41,'rear',0,.58,'none'],
['t62','T-62',1961,6.63,3.3,1.6,.43,40,'none','l','rear',60,55,.9,.85,'none','dome',2.25,.40,2.6,2.5,.78,35,'none',0,115,6.3,.37,-.04,5,.41,'rear',0,.58,'none'],
['m60a1','M60A1',1962,6.95,3.63,1.95,.46,48,'none','c','rear',65,50,1.0,.8,'none','dome',2.16,.42,3.4,2.9,.95,40,'rack',.6,105,5.5,.36,0,6,.33,'rear',3,.71,'none'],
['centurion','Centurion Mk10',1959,7.82,3.39,1.75,.51,51,'none','r','rear',57,45,1.0,.85,'none','dome',1.88,.42,3.0,2.8,.95,25,'rack',.5,105,5.6,.40,0,6,.35,'rear',3,.61,'plate'],
['leo1','Leopard 1',1965,7.09,3.25,1.6,.44,40,'none','r','rear',60,50,.95,.85,'none','dome',2.0,.45,3.0,2.6,.85,30,'rack',.5,105,5.6,.40,0,7,.35,'rear',4,.55,'rubber'],
['amx30','AMX-30',1966,6.59,3.1,1.5,.45,36,'none','l','rear',65,50,.9,.85,'none','dome',1.9,.42,2.9,2.5,.78,35,'rack',.5,105,5.9,.40,0,5,.40,'rear',5,.57,'none'],
['chieftain','Chieftain',1966,7.52,3.5,1.5,.51,55,'none','c','rear',72,50,.95,.8,'none','dome',2.16,.40,3.9,3.0,.95,35,'rack',.5,120,6.6,.40,.05,6,.36,'rear',4,.61,'plate'],
['type74','Type 74',1975,6.85,3.18,1.45,.4,38,'none','r','rear',63,50,.9,.85,'none','dome',2.0,.45,3.2,2.6,.85,35,'rack',.5,105,5.6,.40,0,5,.37,'rear',0,.55,'none'],
['t64b','T-64B',1976,6.54,3.42,1.4,.5,39,'carousel','c','rear',68,55,.88,.85,'none','dome',2.16,.42,2.6,2.4,.75,40,'none',0,125,6.0,.38,0,6,.28,'rear',4,.58,'rubber'],
['t72a','T-72A',1979,6.86,3.59,1.48,.47,41.5,'carousel','c','rear',68,58,.9,.85,'none','dome',2.16,.43,2.7,2.5,.75,40,'none',0,125,6.0,.37,0,6,.375,'rear',3,.58,'rubber'],
['t72b','T-72B',1985,6.86,3.59,1.48,.47,44.5,'carousel','c','rear',68,58,.9,.85,'era','dome',2.16,.43,2.8,2.5,.75,40,'none',0,125,6.0,.37,0,6,.375,'rear',3,.58,'rubber'],
['t80b','T-80B',1978,7.0,3.58,1.42,.45,42.5,'carousel','c','rear',68,58,.9,.85,'none','dome',2.16,.42,2.7,2.5,.75,40,'none',0,125,6.0,.40,0,6,.335,'rear',5,.58,'rubber'],
['t80u','T-80U',1985,7.0,3.58,1.42,.45,46,'carousel','c','rear',68,58,.9,.85,'era','dome',2.16,.42,2.9,2.5,.75,40,'none',0,125,6.0,.40,0,6,.335,'rear',5,.58,'heavyfront'],
['m1','M1',1980,7.92,3.66,1.5,.48,54,'none','c','rear',82,35,1.28,.9,'none','box',2.16,.47,3.6,3.5,.9,15,'ammo',1.5,105,5.5,.40,.05,7,.32,'rear',2,.635,'heavyfront'],
['m1a1','M1A1',1985,7.92,3.66,1.5,.48,57,'none','c','rear',82,35,1.28,.9,'none','box',2.16,.47,3.6,3.5,.9,15,'ammo',1.5,120,5.3,.40,.05,7,.32,'rear',2,.635,'heavyfront'],
['leo2a4','Leopard 2A4',1985,7.72,3.7,1.55,.49,55,'none','r','rear',81,35,1.25,.9,'none','box',2.2,.46,3.5,3.3,.95,0,'ammo',1.2,120,5.3,.40,.03,7,.35,'rear',4,.635,'heavyfront'],
['ch1','Challenger 1',1983,8.33,3.52,1.55,.5,62,'none','c','rear',72,55,1.0,.85,'none','box',2.16,.42,4.0,3.4,.95,25,'rack',.6,120,6.6,.40,.05,6,.36,'rear',4,.65,'plate'],
['merk3','Merkava Mk3',1989,7.6,3.72,1.5,.53,65,'none','l','front',80,40,1.2,.85,'none','wedge',2.0,.60,4.5,3.2,.8,35,'rack',.8,120,5.3,.35,0,6,.4,'front',5,.64,'plate'],
['leclerc','Leclerc',1992,6.88,3.71,1.5,.5,56.5,'bustle','l','rear',80,40,1.2,.85,'none','box',2.2,.44,3.6,3.4,.85,10,'ammo',1.6,120,6.2,.40,0,6,.34,'rear',4,.64,'heavyfront'],
['type90','Type 90',1990,7.5,3.4,1.5,.45,50,'bustle','l','rear',80,40,1.2,.85,'none','box',2.1,.44,3.3,3.2,.85,5,'ammo',1.5,120,5.3,.40,0,6,.34,'rear',3,.6,'plate'],
['k1','K1',1987,7.48,3.6,1.45,.46,51,'none','l','rear',78,40,1.15,.85,'none','box',2.1,.45,3.6,3.3,.8,15,'rack',.7,105,5.6,.40,0,6,.35,'rear',2,.64,'heavyfront'],
['ariete','Ariete',1995,7.59,3.61,1.5,.44,54,'none','r','rear',78,40,1.2,.85,'none','box',2.2,.45,3.6,3.3,.9,20,'ammo',1.3,120,5.3,.40,0,7,.34,'rear',4,.64,'heavyfront'],
['ch2','Challenger 2',1998,8.33,3.52,1.55,.5,62.5,'none','c','rear',72,55,1.0,.85,'none','box',2.16,.42,4.0,3.5,.95,20,'rack',.8,120,6.6,.40,.05,6,.36,'rear',4,.65,'plate'],
['t90a','T-90A',2004,6.86,3.78,1.48,.47,46.5,'carousel','c','rear',68,58,.9,.85,'era','box',2.16,.43,2.9,2.7,.75,35,'rack',.5,125,6.0,.37,0,6,.375,'rear',3,.58,'heavyfront'],
['t90m','T-90M',2020,6.86,3.78,1.48,.47,48,'carousel','c','rear',68,58,.9,.85,'era','box',2.16,.43,3.0,2.7,.75,30,'ammo',.8,125,6.0,.37,0,6,.375,'rear',3,.58,'heavyfront'],
['t72b3','T-72B3',2013,6.86,3.59,1.48,.47,46,'carousel','c','rear',68,58,.9,.85,'era','dome',2.16,.43,2.8,2.5,.75,40,'none',0,125,6.0,.37,0,6,.375,'rear',3,.58,'heavyfront'],
['oplotm','Oplot-M',2009,7.08,3.78,1.45,.47,51,'carousel','c','rear',68,58,.9,.85,'era','box',2.16,.42,3.0,2.8,.78,30,'ammo',.9,125,6.0,.40,0,6,.335,'rear',5,.58,'heavyfront'],
['m1a2v3','M1A2 SEPv3',2017,7.93,3.66,1.5,.48,66,'none','c','rear',82,35,1.28,.9,'none','box',2.16,.47,3.7,3.6,.95,15,'ammo',1.6,120,5.3,.40,.05,7,.32,'rear',2,.635,'heavyfront'],
['leo2a6','Leopard 2A6',2001,7.72,3.75,1.55,.49,60,'none','r','rear',81,35,1.25,.9,'none','wedge',2.2,.46,3.5,3.3,.95,35,'ammo',1.2,120,6.6,.40,.03,7,.35,'rear',4,.635,'heavyfront'],
['leo2a7','Leopard 2A7',2014,7.72,3.75,1.55,.49,64,'none','r','rear',81,35,1.25,.9,'module','wedge',2.2,.46,3.5,3.3,.95,35,'ammo',1.2,120,6.6,.40,.03,7,.35,'rear',4,.635,'heavyfront'],
['merk4','Merkava Mk4',2004,7.6,3.72,1.5,.53,65,'none','l','front',80,40,1.2,.85,'module','wedge',2.0,.60,5.0,3.3,.8,40,'rack',.8,120,5.3,.35,0,6,.4,'front',5,.64,'plate'],
['arjun','Arjun',2004,7.72,3.86,1.6,.45,58.5,'none','r','rear',75,40,1.15,.85,'none','box',2.2,.45,3.8,3.6,.95,10,'rack',.6,120,6.6,.40,0,7,.35,'rear',4,.65,'heavyfront'],
['k2','K2',2014,7.5,3.6,1.45,.46,55,'bustle','l','rear',80,40,1.2,.85,'none','wedge',2.15,.45,3.6,3.4,.85,30,'ammo',1.6,120,6.6,.40,0,6,.35,'rear',3,.64,'heavyfront'],
['type99a','Type 99A',2011,7.6,3.5,1.45,.48,55,'carousel','c','rear',68,58,.9,.85,'era','wedge',2.16,.43,3.2,3.2,.8,35,'rack',.7,125,6.0,.40,0,6,.35,'rear',3,.6,'heavyfront'],
['type10','Type 10',2012,7.5,3.24,1.4,.45,44,'bustle','l','rear',78,40,1.15,.85,'module','box',2.0,.45,3.4,3.0,.8,20,'ammo',1.5,120,5.3,.40,0,5,.37,'rear',3,.6,'heavyfront'],
['altay','Altay',2023,7.3,3.9,1.55,.48,65,'none','r','rear',80,40,1.25,.9,'module','box',2.2,.46,3.6,3.5,.95,25,'ammo',1.4,120,6.6,.40,.03,6,.36,'rear',3,.64,'heavyfront'],
['t14','T-14',2015,8.7,3.5,1.65,.45,55,'carousel','c','rear',68,55,1.0,.85,'era','unmanned',2.2,.50,3.2,2.6,.9,30,'ammo',.8,125,6.4,.35,0,7,.35,'rear',0,.62,'heavyfront']
];
var out=T.map(function(r){var o={};K.forEach(function(k,i){o[k]=r[i];});o.tier=o.yr<1975?0:o.yr<2000?1:2;o.crew=o.al==='none'?4:3;return o;});
if(typeof module!=='undefined'&&module.exports)module.exports=out;else root.MODERN_TANKS=out;
})(typeof window!=='undefined'?window:this);

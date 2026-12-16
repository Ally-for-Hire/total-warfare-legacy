// Writes dev/tests/designer_fixture.lua: what the reference designer (dev/tools/vehicle_model/designer.js) chooses for fixed briefs.
// The Lua port (lua/tw/sv_designer.lua) must reproduce these numbers. Nothing is recomputed here: values the result object
// does not expose are read from the arguments and results of Designer.prototype.packHull and .armour, wrapped for the length
// of one design() call. The unrounded power target is not reachable that way; only its rounded value is recorded, from the
// designer's own "Power to weight" check message, and only where no cut changed it or after the final cut of a budget row.
// Run from the addon root:  node dev/tools/designer_fixture.js
const fs = require("fs");
const path = require("path");
const dir = path.join(process.cwd(), "dev", "tools", "vehicle_model");
const MG = require(path.join(dir, "modgen.js"));
const DZ = require(path.join(dir, "designer.js"));
const kit = JSON.parse(fs.readFileSync(path.join(dir, "toolkit.json")));
const designer = new DZ.Designer(kit, new MG.Model(require(path.join(dir, "modern.js"))));
const IN = 0.0254, PASSES = 5, FIRST_PASS_TONNES = 40;

function run(brief) {
  const proto = DZ.Designer.prototype, origPack = proto.packHull, origArmour = proto.armour;
  const packs = [], armours = [];
  proto.packHull = function (spec, P, tier, o) {
    const hull = origPack.apply(this, arguments);
    packs.push({ o, hull });
    return hull;
  };
  proto.armour = function (tier, P, hull, reqKE, reqCE, reqSide, reqRoof) {
    armours.push({ ke: reqKE, ce: reqCE, side: reqSide, roof: reqRoof });
    return origArmour.apply(this, arguments);
  };
  let result;
  try {
    result = designer.design({ philosophy: brief.school, tier: brief.level, seed: brief.seed, vary: brief.vary, realism: brief.room,
      budget: brief.budget });
  } finally { proto.packHull = origPack; proto.armour = origArmour; }
  if (packs.length !== PASSES) throw new Error("expected " + PASSES + " powerpack passes, got " + packs.length);
  const first = packs[0].o, bom = (prefix) => result.bom.find((b) => b.part.indexOf(prefix) === 0);
  const gun = bom("Cannon"), loader = bom("Autoloader"), ammo = bom("Ammunition");
  const passes = packs.map(({ o, hull }, i) => ({ tonnes: i === 0 ? FIRST_PASS_TONNES : o.massT, id: o.eng.e.id, count: o.eng.n,
    litres: hull.fuelL }));
  const message = result.checks.map((c) => /^Power to weight \d+ hp\/t \(target (\d+)\)$/.exec(c.msg)).find(Boolean);
  const cutPasses = armours.length - PASSES;
  const expect = {
    need: { ke: armours[0].ke, ce: armours[0].ce, side: armours[0].side, roof: armours[0].roof },
    budget: result.budget,
    gun: { caliber: first.cal, mass: gun.kg, cost: gun.pts },
    round: { length: first.roundLen / IN },
    loading: result.phil.loading, crew: first.crewN, unmanned: first.unmanned,
    ammo: { count: first.ammoN, plan: first.ammoPlan, ready: first.ready, mass: ammo.kg },
    driver: first.driverH / IN,
  };
  if (loader) expect.loader = { mass: loader.kg, cost: loader.pts };
  if (cutPasses === 0) expect.powerRounded = Number(message[1]);
  const row = { brief, expect, passes };
  if (brief.budget !== undefined) row.final = { ke: result.req.ke, ce: result.req.ce, side: result.req.side, roof: result.req.roof, powerRounded: Number(message[1]) };
  return row;
}

const num = (v) => (Object.is(v, -0) ? "0" : String(v));
const lua = (v) => {
  if (Array.isArray(v)) return "{" + v.map(lua).join(", ") + "}";
  if (v !== null && typeof v === "object") return "{ " + Object.keys(v).filter((k) => v[k] !== undefined).map((k) => `${k} = ${lua(v[k])}`).join(", ") + " }";
  return typeof v === "string" ? JSON.stringify(v) : String(typeof v === "number" ? num(v) : v);
};

const rows = [], schools = Object.keys(DZ.PHIL);
for (const school of schools) for (const level of [0, 1, 2]) for (const room of [0, 0.5]) rows.push(run({ school, level, seed: 1, vary: 0, room }));
for (const school of schools) for (const level of [0, 1, 2]) rows.push(run({ school, level, seed: 1, vary: 0, room: 0, budget: 1 }));

const out = ["-- Generated. Do not edit by hand: what dev/tools/vehicle_model/designer.js chooses for fixed briefs (vary 0), by dev/tools/designer_fixture.js.",
  "-- Lengths in inches (the script divides the prototype's metres by 0.0254), masses in kg. passes: the five powerpack passes.",
  "-- final (budget rows): the requirement after every cut and the rounded power target.", "return {"];
for (const row of rows) out.push("\t" + lua(row) + ",");
out.push("}", "");
fs.writeFileSync("dev/tests/designer_fixture.lua", out.join("\n"));
console.log("wrote dev/tests/designer_fixture.lua, rows:", rows.length);

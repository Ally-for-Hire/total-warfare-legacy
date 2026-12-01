// Writes dev/tests/style_fixture.lua: the seven design schools' control points, computed from the reference prototype
// (dev/prototypes/tank_style_generator.html: STY and shapeFor, tiers 0-3). The Lua port (lua/tw/dev/sv_style.lua) must reproduce these numbers.
// Run from the addon root:  node dev/tools/style_fixture.js
const fs = require("fs");
const html = fs.readFileSync("dev/prototypes/tank_style_generator.html", "utf8");
const grab = (from, to) => { const a = html.indexOf(from), b = html.indexOf(to, a); if (a < 0 || b < 0) throw new Error("anchor " + from); return html.slice(a, b); };
const src = grab("const STY={", "const NUMK") + grab("function shapeFor(", "function build()");
const { STY, shapeFor } = new Function(src + "; return { STY, shapeFor };")();
const num = (v) => (Object.is(v, -0) ? "0" : String(v));
const arr = (a) => "{" + a.map((x) => (Array.isArray(x) ? arr(x) : typeof x === "object" && x !== null ? obj(x) : num(x))).join(", ") + "}";
const obj = (o) => "{" + Object.keys(o).map((k) => `${k} = ${Array.isArray(o[k]) ? arr(o[k]) : typeof o[k] === "object" ? obj(o[k]) : num(o[k])}`).join(", ") + "}";
const out = ["-- Generated. Do not edit by hand: the seven schools' control points at tiers 0-3.", "return {"];
for (const key of Object.keys(STY)) {
  out.push(`\t${key} = {`);
  for (let tier = 0; tier <= 3; tier++) {
    const S = shapeFor(STY[key], tier);
    out.push(`\t\t[${tier}] = { hull = ${arr(S.hull)}, tur = ${arr(S.tur)}, barrel = ${num(S.barrel)}, Hy = ${num(S.Hy)}, roofZ = ${num(S.roofZ)}, noseY = ${num(S.noseY)}, mant = ${num(S.mant)}, wedges = ${S.wedges.length}, T = ${obj(S.T)} },`);
  }
  out.push("\t},");
}
out.push("}", "");
fs.writeFileSync("dev/tests/style_fixture.lua", out.join("\n"));
console.log("wrote dev/tests/style_fixture.lua, schools:", Object.keys(STY).length);

-- Writes lua/tw/sv_rounds_table.lua: for each gun and calibre, the penetration of every kinetic round ACF allows it,
-- at the propellant share and core size that penetrate most. The numbers are ACF's own code (dev/tools/acf_rounds.lua).
--   luajit dev/tools/rounds.lua [ACF-3/lua]   (run from the addon root; rerun after an ACF-3 update)
local root = arg[1] or "../ACF-3/lua"
local Convert, _, types = dofile("dev/tools/acf_rounds.lua")(root)

local AMMO = { "AP", "APCR", "APDS", "APFSDS" } -- the chemical rounds' penetration is not read from here (unverified)
local SCALE_FIELD = { APCR = "CoreScale", APDS = "CoreScale", APFSDS = "RodScale" }
local GUNS = { -- calibres in mm to sample, inside ACF's limits
	Cannon = { 20, 170, 5 }, Autocannon = { 20, 60, 5 }, RotaryAutocannon = { 20, 40, 5 }, Machinegun = { 5, 20, 2.5 },
}
local EXTRA = { Machinegun = { 7.62, 12.7, 14.5 }, RotaryAutocannon = { 23 }, Autocannon = { 23 } }

local function Calibres(weapon)
	local limits, range, list = types["ACF.Guns." .. weapon].CaliberLimits, GUNS[weapon], {}
	local function Add(c) if c >= limits.Min and c <= limits.Max then list[#list + 1] = c end end
	for c = range[1], range[2], range[3] do Add(c) end
	for _, c in ipairs(EXTRA[weapon] or {}) do Add(c) end
	table.sort(list)
	return list
end

local function Best(weapon, caliber, ammo)
	local gun = types["ACF.Guns." .. weapon]
	local length = gun.Round.MaxLength * caliber / gun.CaliberLimits.Base
	local best
	for step = 0, 20 do
		for scale = 0, SCALE_FIELD[ammo] and 4 or 0 do
			local fields = { RoundLength = length, PropellantScale = step / 20, NeckingScale = 1 }
			if SCALE_FIELD[ammo] then fields[SCALE_FIELD[ammo]] = scale / 4 end
			local r = Convert(weapon, caliber, ammo, fields)
			if r and r.pen and r.pen == r.pen and (not best or r.pen > best.pen + 0.5) then
				best = { pen = r.pen, vel = r.vel, prop = step / 20, scale = SCALE_FIELD[ammo] and scale / 4 or nil }
			end
		end
	end
	return best
end

local out = { "-- Output of dev/tools/rounds.lua from the installed ACF-3's own round code. Do not edit.",
	"-- TW.RoundTable[weapon][ammo] = { { caliber mm, penetration mm RHA at the muzzle, m/s, PropellantScale, core or rod scale }, ... }",
	"TW = TW or {}", "TW.RoundTable = {" }
local weapons = {}
for weapon in pairs(GUNS) do weapons[#weapons + 1] = weapon end
table.sort(weapons)
for _, weapon in ipairs(weapons) do
	out[#out + 1] = "\t" .. weapon .. " = {"
	for _, ammo in ipairs(AMMO) do
		local rows = {}
		for _, caliber in ipairs(Calibres(weapon)) do
			local b = Best(weapon, caliber, ammo)
			if b then
				rows[#rows + 1] = string.format("{ %s, %d, %d, %.2f%s }", caliber, math.floor(b.pen), math.floor(b.vel), b.prop,
					b.scale and string.format(", %.2f", b.scale) or "")
			end
		end
		if #rows > 0 then out[#out + 1] = "\t\t" .. ammo .. " = { " .. table.concat(rows, ", ") .. " }," end
	end
	out[#out + 1] = "\t},"
end
out[#out + 1] = "}"
local file = assert(io.open("lua/tw/sv_rounds_table.lua", "wb"))
file:write(table.concat(out, "\n"), "\n")
file:close()
print("wrote lua/tw/sv_rounds_table.lua")

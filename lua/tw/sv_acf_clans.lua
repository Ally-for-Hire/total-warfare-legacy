-- The ACF clans: with ACF installed two more factions appear, OPFOR and BLUFOR, mostly mechanized, each fielding some of
-- the public vehicle packs ACF-3 ships, exactly as their builders made them. Their doctrine is "arsenal": read from the
-- vehicles they field (sh_doctrine.lua D.FromTypes). A faction file with the same id replaces either one.
--   OPFOR   the Norinco Ground pack: many light, fast vehicles
--   BLUFOR  the heavy tanks: Bathroom Pass, Pack-a-Punch, Y-2 Series
-- Troops: our soldier engine wears any model, so each clan fields Counter-Strike: Source player models (shipped with
-- GMod): OPFOR the terrorists, BLUFOR the counter-terrorists, a medic each and no HL2 specialists.
TW = TW or {}
local F = TW.FactionData
local function Pack(entry) return { Provider = "acf", Entry = entry, Role = "armor" } end
local function Rgb(r, g, b) return Color and Color(r, g, b) or { r = r, g = g, b = b, a = 255 } end

TW.ACFClans = {
	{ Id = "opfor", Name = "OPFOR", Look = "combine", Build = "opfor", Color = Rgb(200, 55, 45), Voice = "overwatch", Doctrine = "arsenal", Requires = "acf",
		Troops = { Models = { "models/player/leet.mdl", "models/player/guerilla.mdl", "models/player/phoenix.mdl", "models/player/arctic.mdl" },
			Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_shotgun" }, Cover = { "models/props_c17/concrete_barrier001a.mdl" },
			Special = { [3] = { Name = "medic", Model = "models/player/phoenix.mdl", Medic = true } } },
		Roster = { { Provider = "soldier", Entry = "combine", Role = "line" }, Pack("norinco_ground") } },
	{ Id = "blufor", Name = "BLUFOR", Look = "rebels", Build = "blufor", Color = Rgb(40, 85, 205), Voice = "radio", Doctrine = "arsenal", Requires = "acf",
		Troops = { Models = { "models/player/urban.mdl", "models/player/gasmask.mdl", "models/player/riot.mdl", "models/player/swat.mdl" },
			Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_rpg" }, Cover = { "models/props_wasteland/barricade001a.mdl", "models/props_c17/concrete_barrier001a.mdl" },
			Special = { [3] = { Name = "medic", Model = "models/player/urban.mdl", Medic = true } } },
		Roster = { { Provider = "soldier", Entry = "rebels", Role = "line" }, Pack("bathroom_pass"), Pack("pack-a-punch"), Pack("y-2_series") } },
}

for _, clan in ipairs(TW.ACFClans) do
	if not F.Get(clan.Id) then F.Register(clan) end
end

-- The Half-Life 2 sides drive some of the same public vehicles, by pack or by name.
for id, entries in pairs({
	combine = { "y-2_series", "bathroom_pass", "IFV-10030", "AA-35", "SPG-170" },
	resistance = { "quad_ak47_toyot", "WTV-12", "WFV-25", "LT-85", "T-85M", "didikruppididldoboombarolla LT2" },
	civil_protection = { "WPV-12", "WFV-25", "WCV-105", "AA15", "SPG-152" },
}) do
	local roster = F.Get(id).Roster
	if #roster == 1 then for _, entry in ipairs(entries) do roster[#roster + 1] = Pack(entry) end end -- once, however often this file reloads
end

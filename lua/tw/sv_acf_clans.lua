-- The ACF clans (TOTAL_WARFARE.md stroke F): with ACF installed two more factions appear,
-- OPFOR and BLUFOR, mostly mechanized. Each fields its own generated vehicles (Works, sv_foundry.lua), in styles that
-- tell them apart; their doctrine is "arsenal": read from the vehicles they field (sh_doctrine.lua D.FromTypes). They
-- once fielded the bundled dupe packs (Old below). A faction file with the same id replaces either one.
--   OPFOR   many light tracked IFVs and carriers, front-engined and low, steppe camouflage
--   BLUFOR  heavy slab-sided battle tanks and a howitzer, desert camouflage
-- Troops: our soldier engine wears any model, so each clan fields Counter-Strike: Source player models (shipped with
-- GMod): OPFOR the terrorists, BLUFOR the counter-terrorists, a medic each and no HL2 specialists.
-- The bundled Afloorida Fazel pack (makeshift and amphibious oddities) is left for players to hand out.
TW = TW or {}
local F = TW.FactionData
local function Rgb(r, g, b) return Color and Color(r, g, b) or { r = r, g = g, b = b, a = 255 } end

TW.ACFClans = {
	{ Id = "opfor", Name = "OPFOR", Look = "combine", Build = "opfor", Color = Rgb(200, 55, 45), Voice = "overwatch", Doctrine = "arsenal", Requires = "acf",
		Troops = { Models = { "models/player/leet.mdl", "models/player/guerilla.mdl", "models/player/phoenix.mdl", "models/player/arctic.mdl" },
			Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_shotgun" }, Cover = { "models/props_c17/concrete_barrier001a.mdl" },
			Special = { [3] = { Name = "medic", Model = "models/player/phoenix.mdl", Medic = true } } },
		Works = { Schools = { "front", "arrow" }, Bias = "mobility", Tier = 2, Classes = { "ifv", "apc", "tank", "aa", "spg", "supply" }, Livery = "steppe" },
		Old = { "norinco_ground" },
		Roster = { { Provider = "soldier", Entry = "combine", Role = "line" } } },
	{ Id = "blufor", Name = "BLUFOR", Look = "rebels", Build = "blufor", Color = Rgb(40, 85, 205), Voice = "radio", Doctrine = "arsenal", Requires = "acf",
		Troops = { Models = { "models/player/urban.mdl", "models/player/gasmask.mdl", "models/player/riot.mdl", "models/player/swat.mdl" },
			Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_rpg" }, Cover = { "models/props_wasteland/barricade001a.mdl", "models/props_c17/concrete_barrier001a.mdl" },
			Special = { [3] = { Name = "medic", Model = "models/player/urban.mdl", Medic = true } } },
		Works = { Schools = { "slab", "heavy" }, Bias = "protection", Tier = 3, Classes = { "tank", "ifv", "spg", "supply" }, Livery = "desert" },
		Old = { "bathroom_pass", "pack-a-punch", "y-2_series" },
		Roster = { { Provider = "soldier", Entry = "rebels", Role = "line" } } },
}

for _, clan in ipairs(TW.ACFClans) do
	if not F.Get(clan.Id) then F.Register(clan) end
end

--- Whether a base's roster (a set of library ids, as a saved war keeps it) is only the bundled packs Faction used to
--- field: it should field the faction's vehicles again. A roster with anything else in it was a player's own pick.
function TW.ACFClans.Stale(faction, roster)
	local old
	for _, clan in ipairs(TW.ACFClans) do if faction and clan.Id == faction.Id then old = clan.Old end end
	if not old or next(roster) == nil then return false end
	for id in pairs(roster) do
		local known = false
		for _, pack in ipairs(old) do known = known or id:find("acf:" .. pack .. "/", 1, true) == 1 end
		if not known then return false end
	end
	return true
end

-- The commander asks before it buys from a base's saved roster (TW_StaleRoster): true drops it for the faction's own.
if hook and hook.Add then
	hook.Add("TW_StaleRoster", "TW_ACFClans", function(base, roster)
		if TW.FactionData and TW.ACFClans.Stale(TW.FactionData.OfBase(base), roster) then return true end
	end)
end

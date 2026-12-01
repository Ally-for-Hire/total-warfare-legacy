-- The ACF clans (TOTAL_WARFARE.md stroke F): with ACF installed two more factions appear,
-- OPFOR and BLUFOR, mostly mechanized and armed from opposite bundled dupe packs so their styles differ. Each pack is
-- named in an acf roster row (the acf provider matches a row's Entry against each vehicle's pack folder or pack name,
-- sv_acf_provider.lua), so a dupe added to a pack later joins that clan's arsenal. Their doctrine is "arsenal": read
-- from the vehicles they field (sh_doctrine.lua D.FromTypes). A faction file with the same id replaces either one.
--   OPFOR   Norinco Ground: many cheap tracked and wheeled IFVs, light tanks, transports, AA and SPGs (a blitz)
--   BLUFOR  Bathroom Pass, Pack-a-Punch, Y-2 Series: few heavy main battle tanks and a heavy SPG (standard)
-- Troops: our soldier engine wears any model, so each clan fields Counter-Strike: Source player models (shipped with
-- GMod): OPFOR the terrorists, BLUFOR the counter-terrorists, a medic each and no HL2 specialists.
-- The bundled Afloorida Fazel pack (makeshift and amphibious oddities) is left for players to hand out.
TW = TW or {}
local F = TW.FactionData
local function Rgb(r, g, b) return Color and Color(r, g, b) or { r = r, g = g, b = b, a = 255 } end

TW.ACFClans = {
	{ Id = "opfor", Name = "OPFOR", Look = "combine", Color = Rgb(200, 55, 45), Voice = "overwatch", Doctrine = "arsenal", Requires = "acf",
		Troops = { Models = { "models/player/leet.mdl", "models/player/guerilla.mdl", "models/player/phoenix.mdl", "models/player/arctic.mdl" },
			Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_shotgun" }, Cover = { "models/props_c17/concrete_barrier001a.mdl" },
			Special = { [3] = { Name = "medic", Model = "models/player/phoenix.mdl", Medic = true } } },
		Roster = { { Provider = "soldier", Entry = "combine", Role = "line" }, { Provider = "acf", Entry = "norinco_ground", Role = "armor" } } },
	{ Id = "blufor", Name = "BLUFOR", Look = "rebels", Color = Rgb(40, 85, 205), Voice = "radio", Doctrine = "arsenal", Requires = "acf",
		Troops = { Models = { "models/player/urban.mdl", "models/player/gasmask.mdl", "models/player/riot.mdl", "models/player/swat.mdl" },
			Weapons = { "weapon_ar2", "weapon_smg1", "weapon_smg1", "weapon_rpg" }, Cover = { "models/props_wasteland/barricade001a.mdl", "models/props_c17/concrete_barrier001a.mdl" },
			Special = { [3] = { Name = "medic", Model = "models/player/urban.mdl", Medic = true } } },
		Roster = { { Provider = "soldier", Entry = "rebels", Role = "line" }, { Provider = "acf", Entry = "bathroom_pass", Role = "armor" },
			{ Provider = "acf", Entry = "pack-a-punch", Role = "armor" }, { Provider = "acf", Entry = "y-2_series", Role = "armor" } } },
}

for _, clan in ipairs(TW.ACFClans) do
	if not F.Get(clan.Id) then F.Register(clan) end
end

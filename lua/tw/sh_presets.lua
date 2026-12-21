-- War presets: one choice that sets up a whole war. A preset is data, not code: the sides it places (faction, name,
-- colour, purse, income, alliance), whether it opens as an event battle, and the settings it turns on. The menu lists
-- them (cl_menu_war.lua); the server starts one (sv_presets.lua) through TW.War.Start, which places the bases.
--   { Id, Name, Tag (one line), Text (a short paragraph), Battle (optional), Sides = { side, ... },
--     Settings = { [convar name without tw_] = value }, Next (optional: { [index of the side that won] = preset id }, the
--     war the menu offers once this one is won, sv_siege.lua) }
--   side = { Faction (TW.FactionData id), Name (optional), Color (optional {r,g,b} 0-255), Points (starting purse),
--            Income (income multiplier), Alliance (optional: sides sharing a number do not fight each other),
--            Edge (optional: lands at the edge of the map, sv_war_place.lua), Hidden (optional: its camp is unknown to
--            its enemies until they come near, sv_camp.lua), Thieves (optional: its squads steal enemy vehicles,
--            sv_steal.lua), Escalate (optional: hits back harder as it loses ground, sv_camp.lua) }
TW = TW or {}
local P = TW.Presets or {}
TW.Presets = P

P.SIDES_MAX = 4
P.POINTS_MAX = 500 -- a base's purse cap (sv_war.lua War.BATTLE_CHEST)
P.INCOME_MAX = 10 -- tw_base ApplyConfig bound

-- The living world a story needs: settlements, greetings, the Rival, the wounded.
local LIVING = { living_world = 80, reason = 1, rival = 1, drama = 1 }
local function With(extra)
	local out = {}
	for k, v in pairs(LIVING) do out[k] = v end
	for k, v in pairs(extra or {}) do out[k] = v end
	return out
end

P.List = {
	{ Id = "invasion", Name = "Invasion", Tag = "The Combine land. The rebels were here first.",
		Text = "The rebels hold the map and live in it. A Combine force lands at the map's edge with more of everything and spreads out. Fight beside the rebels, learn what kills you, and take the invader's base: when it falls, the Combine leave.",
		Sides = {
			{ Faction = "resistance", Points = 220, Income = 1.0 },
			{ Faction = "combine", Points = 500, Income = 1.6, Edge = true },
		},
		Settings = With(), Next = { "rebellion", "occupation" } },
	{ Id = "rebellion", Name = "Rebellion", Tag = "The war is won. Now the winners turn on each other.",
		Text = "Rebel against rebel. A splinter camp hides somewhere on the map until someone stumbles on it, and fights the way the rebels taught it to: raids, ambushes and vehicles stolen while their crews stand still.",
		Sides = {
			{ Faction = "resistance", Points = 320, Income = 1.0 },
			{ Faction = "resistance", Name = "The Splinter", Color = { 170, 60, 60 }, Points = 200, Income = 1.2, Hidden = true, Thieves = true },
		},
		Settings = With(), Next = { "invasion", "invasion" } },
	{ Id = "occupation", Name = "Occupation", Tag = "They own the map. You start with a handful.",
		Text = "The Combine are dug in everywhere with a full treasury. A small rebel cell starts poor. Every piece of ground it takes makes the occupier hit back harder, in three steps.",
		Sides = {
			{ Faction = "combine", Points = 500, Income = 1.4, Escalate = true },
			{ Faction = "resistance", Points = 90, Income = 0.8 },
		},
		Settings = With(), Next = { "uprising", "rebellion" } },
	{ Id = "uprising", Name = "Uprising", Tag = "Civil Protection and Overwatch against the people.",
		Text = "Civil Protection and the Combine hold together as one side. The rebels rise against both at once.",
		Sides = {
			{ Faction = "combine", Points = 400, Income = 1.2, Alliance = 1 },
			{ Faction = "civil_protection", Points = 250, Income = 1.0, Alliance = 1 },
			{ Faction = "resistance", Points = 400, Income = 1.5, Alliance = 2 },
		},
		Settings = With() },
	{ Id = "battle", Name = "Pitched Battle", Tag = "Two armies, all in, right now.",
		Text = "Rebels and Combine deploy everything at once and meet in the middle. No build-up, no story: the fight.",
		Battle = true,
		Sides = {
			{ Faction = "resistance", Points = 500, Income = 1.0 },
			{ Faction = "combine", Points = 500, Income = 1.0 },
		},
		Settings = { rival = 1 } },
	{ Id = "outbreak", Name = "Outbreak", Tag = "Everyone the dead kill gets back up.",
		Text = "A zombie horde rises between the rebels and the Combine. Every soldier it kills joins it. Both armies have to decide who the real enemy is.",
		Sides = {
			{ Faction = "zombies", Points = 300, Income = 1.0 },
			{ Faction = "resistance", Points = 300, Income = 1.0 },
			{ Faction = "combine", Points = 300, Income = 1.0 },
		},
		Settings = With() },
	{ Id = "hive", Name = "Antlion Hive", Tag = "The ground itself attacks.",
		Text = "The antlions wake under the map. The rebels have to hold out with what they can build.",
		Sides = {
			{ Faction = "antlions", Points = 400, Income = 1.3 },
			{ Faction = "resistance", Points = 300, Income = 1.0 },
		},
		Settings = With() },
}

P.ById = {}
for _, preset in ipairs(P.List) do P.ById[preset.Id] = preset end

--- The preset with this id, or nil. Ids come from players: only exact known ids match.
function P.Find(id)
	if type(id) ~= "string" or #id > 24 then return nil end
	return P.ById[id]
end

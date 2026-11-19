-- Shared configuration: convars, roles, difficulty tables, net message names.

local SHARED_FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED, FCVAR_NOTIFY)

PB.Convars = PB.Convars or {}
local function Var(Name, Default, Help, Min, Max)
	local CV = CreateConVar("pb_" .. Name, tostring(Default), SHARED_FLAGS, Help, Min, Max)
	PB.Convars[Name] = CV
	return CV
end

PB.CV = {
	Enabled        = Var("enabled", 1, "Master switch for PB NPC bases (0 pauses all AI and production).", 0, 1),
	MaxUnits       = Var("max_units", 24, "Global cap on live PB vehicles across every base.", 0, 128),
	SpawnInterval  = Var("spawn_interval", 6, "Minimum seconds between any two vehicle pastes (spreads paste hitches).", 1, 120),
	Exclusion      = Var("spawn_exclusion", 2500, "Default radius (units) around a base that is never a capture zone and is a safe zone.", 500, 20000),
	ZoneCount      = Var("zone_count", 7, "Auto-generated capture zones per map.", 0, 26),
	ZoneRadius     = Var("zone_radius", 650, "Default capture radius of a zone.", 150, 4000),
	CaptureTime    = Var("capture_time", 25, "Seconds for one vehicle to fully capture a neutral zone.", 3, 600),
	EngageRange    = Var("engage_range", 9000, "Max range (units) at which PB vehicles engage targets.", 1000, 60000),
	PlayersHostile = Var("players_hostile", 1, "1 = players that have not joined a faction are valid targets.", 0, 1),
	SafeZone       = Var("safe_zone", 1, "1 = vehicles inside their own base exclusion radius cannot be damaged and do not fire.", 0, 1),
	BudgetMs       = Var("budget_ms", 2.0, "Server milliseconds per tick the PB scheduler may spend (excluding pastes).", 0.25, 20),
	WreckTime      = Var("wreck_time", 25, "Seconds a destroyed vehicle wreck stays before cleanup.", 0, 600),
	MinPlayers     = Var("min_players", 1, "Bases only produce vehicles while at least this many players are connected.", 0, 64),
	AdminOnly      = Var("menu_admin_only", 1, "1 = only admins may change bases/vehicles/zones from the PB Menu.", 0, 1),
	Debug          = Var("debug", 0, "Draw PB paths/targets with debugoverlay (listen/singleplayer).", 0, 1),
	BypassPlayer   = Var("bypass_player_check", 1, "1 = PB vehicles may fire without a seated player (ACF crew rules still apply).", 0, 1),
}

-- Vehicle roles. Weights are used by the commander to pick the right tool for a job.
PB.Roles = {
	light     = { Label = "Light / Scout",       Speed = 1.0, Punch = 0.3, Armor = 0.2 },
	medium    = { Label = "Medium / MBT",        Speed = 0.6, Punch = 0.7, Armor = 0.6 },
	heavy     = { Label = "Heavy / Breakthrough", Speed = 0.3, Punch = 0.9, Armor = 1.0 },
	destroyer = { Label = "Tank Destroyer",      Speed = 0.5, Punch = 1.0, Armor = 0.5 },
	support   = { Label = "Support / IFV",       Speed = 0.7, Punch = 0.4, Armor = 0.4 },
}
PB.RoleOrder = { "light", "medium", "heavy", "destroyer", "support" }

-- Difficulty tiers. Aim error is in degrees of cone at full unsettled error.
PB.Difficulty = {
	[1] = { Name = "Recruit", AimError = 3.0, Settle = 4.0, Reaction = 1.6, Lead = 0.5, Income = 0.75, Angling = false, Flank = false, Weakspot = false, Retreat = 0.0 },
	[2] = { Name = "Regular", AimError = 1.6, Settle = 3.0, Reaction = 1.0, Lead = 0.8, Income = 1.00, Angling = false, Flank = true,  Weakspot = false, Retreat = 0.25 },
	[3] = { Name = "Veteran", AimError = 0.8, Settle = 2.0, Reaction = 0.6, Lead = 1.0, Income = 1.15, Angling = true,  Flank = true,  Weakspot = true,  Retreat = 0.30 },
	[4] = { Name = "Ace",     AimError = 0.35, Settle = 1.2, Reaction = 0.3, Lead = 1.0, Income = 1.35, Angling = true,  Flank = true,  Weakspot = true,  Retreat = 0.35 },
}

PB.Net = {
	Cmd   = "pb_cmd",    -- client -> server menu commands
	State = "pb_state",  -- server -> client menu snapshot
	Units = "pb_units",  -- server -> client compact unit markers for the HUD
	Note  = "pb_note",   -- server -> client notifications
}

PB.ZoneNames = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett",
	"Kilo", "Lima", "Mike", "November", "Oscar", "Papa", "Quebec", "Romeo", "Sierra", "Tango", "Uniform",
	"Victor", "Whiskey", "X-ray", "Yankee", "Zulu" }

function PB.CanEdit(Ply)
	if game.SinglePlayer() then return true end
	if not IsValid(Ply) then return true end -- server console
	if not PB.CV.AdminOnly:GetBool() then return true end
	if CAMI and CAMI.PlayerHasAccess then
		local Has = CAMI.PlayerHasAccess(Ply, "PB Menu Edit", nil)
		if Has ~= nil then return Has end
	end
	return Ply:IsAdmin()
end

if CAMI and CAMI.RegisterPrivilege then
	CAMI.RegisterPrivilege({ Name = "PB Menu Edit", MinAccess = "admin", Description = "Edit PB NPC bases, vehicles and zones" })
end

if SERVER then
	for _, Name in pairs(PB.Net) do util.AddNetworkString(Name) end
end

-- Missile warm-up (STATE 249): live ws74 gm_construct, the first guided launch cost 82 ms in one tick (span at.missile):
-- its models, sound and entity class were first used mid-fight. The infantry warm-up now pays them at map start.
return function(check, root)
	local function Read(p) local f = io.open(root .. p, "rb") local s = f:read("*a") f:close() return s end
	local m, w = Read("lua/tw/sv_infantry_missile.lua"), Read("lua/tw/sv_infantry_warmup.lua")
	check(m:find("function Inf.MissileModels()", 1, true) ~= nil, "missile warm: the missile file lists its models")
	check(m:find("Inf.LAUNCH_SOUND", 1, true) ~= nil, "missile warm: the launch sound is named once")
	check(w:find("Inf.MissileModels()", 1, true) ~= nil, "missile warm: the warm-up precaches missile models")
	check(w:find("util.PrecacheSound(Inf.LAUNCH_SOUND)", 1, true) ~= nil, "missile warm: the warm-up precaches the launch sound")
	check(w:find('ents.Create("tw_missile")', 1, true) ~= nil, "missile warm: the warm-up spawns one missile body")
	-- The first impact tuned the warhead: up to 8 rounds x 5 standoffs of ACF CreateSpec (WarheadOf), mid-fight.
	check(w:find("Inf.ATWarheadOf(kind)", 1, true) ~= nil, "missile warm: the warm-up tunes each warhead")
	-- Empire maps have no info_player_* (live ws62/ws73 emp_blackmountain: NoSpawnPoint, so nothing was warmed and the
	-- first squad cost ~200 ms at war start): any in-world info_* point serves, and warheads need no position at all.
	check(w:find('ents.FindByClass("info_*")', 1, true) ~= nil and w:find("util.IsInWorld", 1, true) ~= nil,
		"missile warm: with no player start, any in-world info point serves")
	local tune, nosp = w:find("Inf.ATWarheadOf(kind)", 1, true), w:find("stats.NoSpawnPoint = true", 1, true)
	check(tune ~= nil and nosp ~= nil and tune < nosp, "missile warm: warheads are tuned before the spawn point is needed")
end

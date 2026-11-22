-- Missile warm-up (STATE 249): live ws74 gm_construct, the first guided launch cost 82 ms in one tick (span at.missile):
-- its models, sound and entity class were first used mid-fight. The infantry warm-up now pays them at map start.
return function(check, root)
	local function Read(p) local f = io.open(root .. p, "rb") local s = f:read("*a") f:close() return s end
	local m, w = Read("lua/pb/sv_infantry_missile.lua"), Read("lua/pb/sv_infantry_warmup.lua")
	check(m:find("function Inf.MissileModels()", 1, true) ~= nil, "missile warm: the missile file lists its models")
	check(m:find("Inf.LAUNCH_SOUND", 1, true) ~= nil, "missile warm: the launch sound is named once")
	check(w:find("Inf.MissileModels()", 1, true) ~= nil, "missile warm: the warm-up precaches missile models")
	check(w:find("util.PrecacheSound(Inf.LAUNCH_SOUND)", 1, true) ~= nil, "missile warm: the warm-up precaches the launch sound")
	check(w:find('ents.Create("pb_missile")', 1, true) ~= nil, "missile warm: the warm-up spawns one missile body")
	-- The first impact tuned the warhead: up to 8 rounds x 5 standoffs of ACF CreateSpec (WarheadOf), mid-fight.
	check(w:find("Inf.ATWarheadOf(kind)", 1, true) ~= nil, "missile warm: the warm-up tunes each warhead")
end

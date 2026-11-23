-- Veteran crews (sv_unit.lua Unit:FollowBase): an AI vehicle's kills lift it above its base's difficulty, one tier at
-- 2 kills and two at 5, never past Ace; its side hears of the promotion once per tier.
return function(check, root)
	local uValue = PB.Units
	check(uValue.Veterancy(0) == 0 and uValue.Veterancy(2) == 1 and uValue.Veterancy(5) == 2 and uValue.Veterancy(40) == 2, "veteran: tiers come with kills")
	local tier = 2
	local base = { Valid = true, GetDifficulty = function() return tier end, GetFactionName = function() return "W" end }
	local u = setmetatable({ Base = base, Kills = 0 }, { __index = uValue.Meta })
	u:FollowBase()
	check(u.Diff == PB.Difficulty[2], "veteran: a fresh crew fights at its base's difficulty")
	u.Kills = 2
	u:FollowBase()
	check(u.Diff == PB.Difficulty[3] and u.VetLevel == 1, "veteran: two kills make a better crew")
	tier, u.Kills = 3, 9
	u:FollowBase()
	check(u.Diff == PB.Difficulty[4], "veteran: never past Ace")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/pb/sv_net.lua"):find("Mk.Vet[n] = u.VetLevel", 1, true) and Src("lua/pb/cl_hud.lua"):find("local vet = net.ReadUInt(2)", 1, true),
		"veteran: the HUD marks veteran crews")
end

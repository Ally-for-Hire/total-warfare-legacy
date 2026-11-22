-- Peeking (sv_unit_sense.lua Unit:PeekStep): a holding vehicle whose muzzle is blocked by cover its eye sees past creeps
-- forward until the gun clears. A creep of one hull length (Footprint) that did not clear it ends the peek, and no new
-- peek starts from that spot; a clear line or no target ends it at once. No peek timer, no cooldown.
return function(check, root)
	local meta = PB.Units.Meta
	check(meta.PeekStep ~= nil, "peek: Unit:PeekStep exists")
	if not meta.PeekStep then return end
	local u = setmetatable({ InHold = true, Pos = Vector(0, 0, 0), Footprint = 150 }, { __index = meta })
	u:PeekStep(true)
	check(u.PeekFrom ~= nil, "peek: a blocked muzzle starts a creep")
	u.Pos = Vector(100, 0, 0)
	u:PeekStep(true)
	check(u.PeekFrom ~= nil, "peek: still blocked within a hull length, it keeps creeping")
	u:PeekStep(false)
	check(u.PeekFrom == nil, "peek: a clear line ends the creep at once")
	u.Pos = Vector(0, 0, 0)
	u:PeekStep(true)
	u.Pos = Vector(200, 0, 0)
	u:PeekStep(true)
	check(u.PeekFrom == nil, "peek: a hull length of creep that did not clear the gun ends the peek")
	u.Pos = Vector(20, 0, 0)
	u:PeekStep(true)
	check(u.PeekFrom == nil, "peek: no new peek from the spot where one failed")
	u.Pos = Vector(1000, 0, 0)
	u:PeekStep(true)
	check(u.PeekFrom ~= nil, "peek: a new spot may peek again")
	u.InHold = false
	u:PeekStep(true)
	check(u.PeekFrom == nil, "peek: only while holding")
	for _, f in ipairs({ "sv_unit_sense.lua", "sv_unit_drive.lua", "sv_unit_dormancy.lua" }) do
		local src = io.open(root .. "lua/pb/" .. f):read("*a")
		check(not src:find("PeekUntil", 1, true) and not src:find("LastPeek", 1, true), "peek: " .. f .. " has no peek timer")
	end
end

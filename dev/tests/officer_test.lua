-- Officers (sv_infantry.lua): each squad's first soldier leads it; killing the officer breaks the squad, which falls
-- back to its base and takes no other order for BROKEN_FOR s.
return function(check, root)
	PB.Infantry = PB.Infantry or {}
	dofile(root .. "lua/pb/sv_infantry.lua")
	local inf = PB.Infantry
	local base = { Valid = true, GetPos = function() return Vector(10, 20, 0) end }
	local squad = { Base = base, Members = { {} } }
	inf.Break(squad, 100)
	check(squad.Order and squad.Order.Type == "retreat" and squad.Order.Pos.x == 10 and squad.BrokenUntil == 100 + inf.BROKEN_FOR, "officer: a squad that loses its officer falls back to its base")
	inf.SetOrder(squad, { Type = "capture", Pos = Vector(0, 0, 0) }, 110)
	check(squad.Order.Type == "retreat", "officer: a broken squad takes no other order")
	inf.SetOrder(squad, { Type = "capture", Pos = Vector(0, 0, 0) }, 100 + inf.BROKEN_FOR + 1)
	check(squad.Order.Type == "capture", "officer: it rallies after a while")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	check(Src("lua/pb/sv_infantry.lua"):find("squad.Officer = squad.Members[1]", 1, true) and Src("lua/pb/sv_campaign.lua"):find("C.OFFICER_BOUNTY", 1, true),
		"officer: every squad has one, and killing it pays more")
end

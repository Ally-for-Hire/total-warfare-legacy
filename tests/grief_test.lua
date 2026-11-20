-- Griefing props (sv_grief.lua): player-owned props in a base's spawn area are reported with their owners; PB's own
-- entities and ownerless props are not; the admin fix removes exactly the reported props.
return function(check, root)
	local savedSched, savedWar = PB.Sched, PB.IsWarEntity
	PB.Sched = setmetatable({ Every = function() end }, { __index = savedSched })
	PB.IsWarEntity = function(e) return e.War == true end
	dofile(root .. "lua/pb/sv_grief.lua")
	PB.Sched = savedSched
	local g = PB.Grief

	local function Ply(nick) return { Valid = true, IsPlayer = function() return true end, Nick = function() return nick end } end
	local ann, bob = Ply("Ann"), Ply("Bob")
	local function Prop(owner, war)
		local e = { Valid = true, War = war }
		e.CPPIGetOwner = function() return owner end
		e.Remove = function(s) s.Valid = false end
		return e
	end
	local base = { Valid = true, GetFactionName = function() return "Red" end, EntIndex = function() return 7 end }
	local a1, a2, b1, tank, loose = Prop(ann), Prop(ann), Prop(bob), Prop(ann, true), { Valid = true }
	local r = g.Scan(base, { a1, a2, b1, tank, loose })
	check(r and r.N == 3 and #r.Owners == 2 and r.Owners[1] == "Ann", "grief: three player props from two owners; PB's vehicle part and an ownerless prop not counted")
	check(g.Scan(base, { tank, loose }) == nil, "grief: nothing of players' there, nothing reported")

	g.ByBase = { [base] = r }
	local p = g.Problems()
	check(#p == 1 and p[1].Fix == "grief_clear" and p[1].Admin and p[1].Text:find("3 player props inside Red", 1, true) and p[1].Text:find("Ann, Bob", 1, true),
		"grief: one admin-fixable problem naming the base, the count and the owners")
	local late = Prop(bob)
	check(g.Clear() == 3 and not a1.Valid and not b1.Valid and tank.Valid and late.Valid and next(g.ByBase) == nil,
		"grief: the fix removes exactly the reported props, never PB's own or anything placed since")
	check(#g.Problems() == 0, "grief: once cleared, the problem is gone")

	PB.IsWarEntity = savedWar
end

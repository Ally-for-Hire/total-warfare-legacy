-- Griefing props (sv_grief.lua): player-owned props in a base's spawn area are reported with their owners; PB's own
-- entities and ownerless props are not; the admin fix removes exactly the reported props.
return function(Check, Root)
	local SavedSched, SavedWar = PB.Sched, PB.IsWarEntity
	PB.Sched = setmetatable({ Every = function() end }, { __index = SavedSched })
	PB.IsWarEntity = function(E) return E.War == true end
	dofile(Root .. "lua/pb/sv_grief.lua")
	PB.Sched = SavedSched
	local G = PB.Grief

	local function Ply(Nick) return { Valid = true, IsPlayer = function() return true end, Nick = function() return Nick end } end
	local Ann, Bob = Ply("Ann"), Ply("Bob")
	local function Prop(Owner, War)
		local E = { Valid = true, War = War }
		E.CPPIGetOwner = function() return Owner end
		E.Remove = function(S) S.Valid = false end
		return E
	end
	local Base = { Valid = true, GetFactionName = function() return "Red" end, EntIndex = function() return 7 end }
	local A1, A2, B1, Tank, Loose = Prop(Ann), Prop(Ann), Prop(Bob), Prop(Ann, true), { Valid = true }
	local R = G.Scan(Base, { A1, A2, B1, Tank, Loose })
	Check(R and R.N == 3 and #R.Owners == 2 and R.Owners[1] == "Ann", "grief: three player props from two owners; PB's vehicle part and an ownerless prop not counted")
	Check(G.Scan(Base, { Tank, Loose }) == nil, "grief: nothing of players' there, nothing reported")

	G.ByBase = { [Base] = R }
	local P = G.Problems()
	Check(#P == 1 and P[1].Fix == "grief_clear" and P[1].Admin and P[1].Text:find("3 player props inside Red", 1, true) and P[1].Text:find("Ann, Bob", 1, true),
		"grief: one admin-fixable problem naming the base, the count and the owners")
	local Late = Prop(Bob)
	Check(G.Clear() == 3 and not A1.Valid and not B1.Valid and Tank.Valid and Late.Valid and next(G.ByBase) == nil,
		"grief: the fix removes exactly the reported props, never PB's own or anything placed since")
	Check(#G.Problems() == 0, "grief: once cleared, the problem is gone")

	PB.IsWarEntity = SavedWar
end

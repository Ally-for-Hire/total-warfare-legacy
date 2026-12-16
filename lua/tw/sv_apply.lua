-- The world does, level 4 (dev/FOUNDATIONS.md): the level-3 decisions (sv_rules.lua, R.Now) applied to the game. Each
-- pillar is applied where the game already does that job, so nothing here is a second system:
--   Players  tw_soldier.lua Watched: a soldier animates and shows tracers only while it is a Body (R.IsBody)
--   Bodies   tw_soldier.lua OnTakeDamage: every hit goes through R.Hit
--   Install  sv_infantry.lua SpawnSoldier: a creature or special body only if every machine has it (R.Fielded)
--   Cost     sv_infantry.lua Inf.NPCCap: the soldier cap is the rule's cap
--   Minds, Map, Forces  A.Search below, from Inf.AssignSpare: a squad the war gives nothing to do
--   History  A.Tick below: each new mark is scarred into the world once (TW.Memory's scars: saved, laid again)
TW = TW or {}
TW.Apply = TW.Apply or { Orders = {}, Scarred = 0 }
local A, R = TW.Apply, TW.Rules

A.MOVE2 = 500 * 500 -- a new order only when the goal moved this far

--- A squad the war has nothing for: sent where its side last knew an enemy, or to its purpose's post (R.Order).
function A.Search(squad)
	local d, base, m = R.Now, squad.Base, TW.Know and TW.Know.Map
	if not (d and m and IsValid(base) and base.GetFactionName) then return end
	local side = base:GetFactionName()
	local purpose = d.Purposes[side]
	if not purpose then return end
	local bx, by, bz = base:GetPos():Unpack()
	local home, post = { X = bx, Y = by, Z = bz }, nil
	local want, target = R.POST[purpose], d.Targets[side]
	if want and d.Uses then -- the post is counted from where the enemy was last known (level 6)
		local threat = target and TW.Know.CellAt and TW.Know.CellAt(target.X, target.Y, target.Z)
		local c = R.Post(d.Uses, m.Vis, m.X, m.Y, m.Z, m.N, want, bx, by, bz, threat)
		if c then post = { X = m.X[c], Y = m.Y[c], Z = m.Z[c] } end
	end
	local o = R.Order(purpose, home, target, post)
	if not o then return end
	local pos = Vector(o.X, o.Y, o.Z)
	local order = squad.Order
	if order and order.Rule == o.Why and order.Pos:DistToSqr(pos) < A.MOVE2 then return end
	TW.Infantry.SetOrder(squad, { Type = "sweep", Pos = pos, Rule = o.Why })
	A.Orders[o.Why] = (A.Orders[o.Why] or 0) + 1
end

-- History: marks already in the chronicle when this server started came from earlier sessions; only places that get
-- their first death from now on are scarred, once each, so a restart never scars a place twice.
A.SCARS_PER_TICK = 8
function A.Tick()
	local d, mem = R.Now, TW.Memory
	if not (d and d.Marks and mem and mem.Scar) then return end
	if d.Marks[1] and not d.Marks[1].Key then return end -- a decision made before marks had keys (a reload): wait a second
	if not A.Stamped then
		A.Stamped = {}
		for _, mark in ipairs(d.Marks) do A.Stamped[mark.Key] = true end
		return
	end
	local n = 0
	for _, mark in ipairs(d.Marks) do
		if not A.Stamped[mark.Key] and n < A.SCARS_PER_TICK then
			A.Stamped[mark.Key], n = true, n + 1
			mem.Scar(Vector(mark.X, mark.Y, mark.Z), "blood", mark.N)
			A.Scarred = A.Scarred + 1
		end
	end
end

timer.Create("TW_Apply", 1, 0, A.Tick)

return A

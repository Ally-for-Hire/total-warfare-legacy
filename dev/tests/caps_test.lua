-- Capabilities (sv_caps.lua) and the spawnmenu provider: found by looking at the entity, never by knowing the mod; a unit
-- that spawns always fields at some rung.
return function(check, root)
	local saved = { P = TW.Providers, Caps = TW.Caps, list = list, ents = ents, IsValid = IsValid, SetSchedule = SCHED_FORCED_GO_RUN, HT = D_HT }
	IsValid = function(e) return e ~= nil and e.Valid ~= false end
	SCHED_FORCED_GO_RUN, D_HT = 71, 1
	dofile(root .. "lua/tw/sv_providers.lua")
	TW.Caps = nil
	dofile(root .. "lua/tw/sv_caps.lua")
	local caps = TW.Caps

	local function Npc(extra)
		local e = { Valid = true, Rel = {}, IsNPC = function() return true end, Health = function() return 5 end, GetMaxHealth = function() return 5 end,
			SetLastPosition = function(self, p) self.Last = p end, SetSchedule = function(self, s) self.Sched = s end,
			AddEntityRelationship = function(self, other, disp) self.Rel[other] = disp end }
		for k, v in pairs(extra or {}) do e[k] = v end
		return e
	end
	local stock = Npc()
	local c = caps.Of(stock)
	check(c.Spawned and c.Moves and c.Hostile and c.Health and caps.Rung(c) == "full", "caps: a stock-style NPC has every rung")
	local nextbot = { Valid = true, IsNPC = function() return false end, Health = function() return 1 end, GetMaxHealth = function() return 1 end, GoTo = function(self, p) self.Went = p end }
	c = caps.Of(nextbot)
	check(c.Moves and not c.Hostile and caps.Rung(c) == "present", "caps: a nextbot that offers GoTo moves but its relationships cannot be set (it stands as a presence)")
	local bare = { Valid = true }
	c = caps.Of(bare)
	check(c.Spawned and not c.Moves and not c.Hostile and not c.Health and caps.Rung(c) == "present", "caps: an entity with nothing is still fielded, as a presence that holds ground")
	check(caps.Of(nil).Spawned == false and caps.Rung(caps.Of(nil)) == "none", "caps: nothing spawned means no rung")

	check(caps.MoveTo(stock, "P") and stock.Last == "P" and stock.Sched == 71, "caps: a stock NPC is sent by last position and a forced-go schedule")
	check(caps.MoveTo(nextbot, "Q") and nextbot.Went == "Q" and not caps.MoveTo(bare, "R"), "caps: GoTo is used when offered, and an entity that cannot move is not pretended to")
	local other = Npc()
	check(caps.SetHostile(stock, other) and stock.Rel[other] == 1 and other.Rel[stock] == 1 and not caps.SetHostile(bare, { Valid = true }), "caps: hostility is set both ways where the unit allows it")
	check(caps.Report(caps.Of(stock)) == "spawns yes, moves yes, hostile yes, health yes" and caps.Report(caps.Of(bare)):find("moves no", 1, true) ~= nil, "caps: the compatibility report reads plainly")

	TW.Providers, TW.Caps, list, ents, IsValid, SCHED_FORCED_GO_RUN, D_HT = saved.P, saved.Caps, saved.list, saved.ents, saved.IsValid, saved.SetSchedule, saved.HT
end

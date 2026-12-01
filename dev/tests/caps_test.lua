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

	-- the spawnmenu provider
	local rows = { zed = { Class = "npc_zed", Name = "Zed", KeyValues = { a = 1 }, Weapons = { "w1" } }, junk = { Name = "no class" } }
	list = { Get = function(name) return name == "NPC" and rows or {} end }
	local made = {}
	ents = { Create = function(class)
		if class == "npc_missing" then return nil end
		local e = Npc({ Class = class, KV = {}, SetPos = function(self, p) self.Pos = p end, SetKeyValue = function(self, k, v) self.KV[k] = v end,
			Spawn = function() end, Activate = function() end, Remove = function(self) self.Valid = false end })
		made[#made + 1] = e
		return e
	end }
	TW.Providers = nil
	dofile(root .. "lua/tw/sv_providers.lua")
	dofile(root .. "lua/tw/sv_spawnmenu_provider.lua")
	local p = TW.Providers.Get("spawnmenu")
	check(p.Available() and p.Has("zed") and not p.Has("nope") and #p.Catalog() == 1 and p.Catalog()[1].Label == "Zed", "spawnmenu: the NPC list is the catalog (rows with no class are skipped)")
	local unit = p.Spawn("zed", "POS")
	check(unit and unit.Class == "npc_zed" and unit.Pos == "POS" and unit.KV.a == "1" and unit.KV.additionalequipment == "w1", "spawnmenu: a row's class, keyvalues and weapon are applied")
	local probed, text = p.Probe("zed", "POS")
	check(probed and probed.Hostile and text:find("hostile yes", 1, true) ~= nil and made[#made].Valid == false, "spawnmenu: a probe reports the capabilities and removes the probe unit")
	rows.junk = nil
	rows.ghost = { Class = "npc_missing", Name = "Ghost" }
	check(p.Probe("ghost", "POS") == nil and p.Spawn("nope", "POS") == nil, "spawnmenu: an entry that does not spawn is reported as such, not fielded")

	TW.Providers, TW.Caps, list, ents, IsValid, SCHED_FORCED_GO_RUN, D_HT = saved.P, saved.Caps, saved.list, saved.ents, saved.IsValid, saved.SetSchedule, saved.HT
end

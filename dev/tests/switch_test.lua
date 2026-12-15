-- tw_enabled 0 (sv_switch.lua): everything TW spawned goes, records survive, nothing is laid or saved until it is 1 again.
return function(check, root)
	local saved = { ents = ents, cvars = cvars, timer = timer, IsValid = IsValid, ActiveBases = TW.ActiveBases, CV = TW.CV, Memory = TW.Memory, Persist = TW.Persist, Fort = TW.Fort, Switch = TW.Switch }
	local on, all, callback, now = true, {}, nil, {}
	local function Ent(class, tags)
		local e = { Class = class, Gone = false }
		for k, v in pairs(tags or {}) do e[k] = v end
		function e:Remove() self.Gone = true end
		all[#all + 1] = e
		return e
	end
	IsValid = function(e) return e ~= nil and not e.Gone end
	ents = {
		FindByClass = function(class) local out = {} for _, e in ipairs(all) do if e.Class == class and not e.Gone then out[#out + 1] = e end end return out end,
		GetAll = function() local out = {} for _, e in ipairs(all) do if not e.Gone then out[#out + 1] = e end end return out end,
	}
	cvars = { AddChangeCallback = function(_, fn) callback = fn end }
	timer = { Simple = function(_, fn) fn() end }
	TW.CV = { Enabled = { GetBool = function() return on end } }
	local base = Ent("tw_base")
	TW.ActiveBases = function() return { base } end
	local fortCleared = 0
	TW.Fort = { Clear = function() fortCleared = fortCleared + 1 end }
	local kept = { Ent = Ent("prop", { TW_Hulk = true }), Rec = { M = "a" } }
	local own = { Ent = Ent("prop", { TW_Hulk = true }), Vehicle = true }
	local mark = { Ent = Ent("prop", { TW_Mark = true }), Rec = { M = "b" } }
	local laid = 0
	TW.Memory = { Hulks = { kept, own }, Marks = { mark }, Ruins = {}, Loaded = true, Send = function() end, Restore = function() laid = laid + 1 end }
	local loaded = 0
	TW.Persist = { Load = function() loaded = loaded + 1 end }
	local soldier, stray = Ent("tw_soldier"), Ent("tw_structure")
	local other = Ent("prop_physics")
	TW.Switch = nil
	dofile(root .. "lua/tw/sv_switch.lua")
	on = false
	callback("tw_enabled", "1", "0")
	check(base.Gone and soldier.Gone and stray.Gone and fortCleared == 1, "switch: off removes the bases, soldiers, structures and covers")
	check(kept.Ent == nil and kept.Rec and own.Ent.Gone and mark.Ent == nil and TW.Memory.Hulks[1] == kept and #TW.Memory.Hulks == 1,
		"switch: off removes wrecks, hulks and marks, keeps the records of those that have one, drops a wreck without one")
	check(not other.Gone and TW.Memory.Suspended, "switch: off touches nothing that is not TW's, and removals are not damage")
	on = true
	callback("tw_enabled", "0", "1")
	check(loaded == 1 and laid == 1 and not TW.Memory.Suspended, "switch: on reads the saves again (bases " .. loaded .. ", battlefield " .. laid .. ")")
	ents, cvars, timer, IsValid, TW.ActiveBases, TW.CV, TW.Memory, TW.Persist, TW.Fort, TW.Switch = saved.ents, saved.cvars, saved.timer, saved.IsValid, saved.ActiveBases, saved.CV, saved.Memory, saved.Persist, saved.Fort, saved.Switch
end

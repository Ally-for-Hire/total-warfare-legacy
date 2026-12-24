-- Patch registry (lua/tw/sv_patches.lua): one install per slot, restore only while ours, refresh-safe chaining, and a
-- call-scoped swap that restores on error and nests.
return function(check, root)
	local patch = TW.Patches
	local slot = { F = function(x) return "orig " .. tostring(x) end }
	local acfOrig = slot.F
	local made = 0
	local function Spec()
		return { Name = "test_slot", Get = function() return slot.F end, Set = function(f) slot.F = f end,
			Make = function(orig) made = made + 1 return function(x) return "wrapped " .. orig(x) end end }
	end
	patch.Register(Spec())
	check(patch.Install("test_slot") == true and slot.F(1) == "wrapped orig 1", "patches: install wraps the original")
	check(patch.Install("test_slot") == true and made == 1 and slot.F(1) == "wrapped orig 1", "patches: installing twice does not wrap twice")
	check(patch.Installed("test_slot"), "patches: Installed sees our replacement in the slot")

	-- A TW Lua refresh registers the entry again while the old replacement is installed: the new replacement wraps the
	-- addon's original, not the old wrapper.
	patch.Register(Spec())
	check(patch.Install("test_slot") == true and slot.F(2) == "wrapped orig 2", "patches: a TW refresh rewraps the original, not our old wrapper")

	-- An addon refresh puts its own function back: the watch installs again over the new original.
	local newer = function(x) return "new " .. tostring(x) end
	slot.F = newer
	patch.Verify()
	check(slot.F(3) == "new 3", "patches: Verify leaves entries without Watch alone")
	local e = patch.ByName.test_slot
	e.Watch = true
	patch.Verify()
	check(slot.F(3) == "wrapped new 3", "patches: Verify reinstalls a watched entry over the addon's new function")

	-- Third-party notices ship inside the Lua (addon.json leaves every .md out of the package): the modified copy of an
	-- ACF-3 function carries ACF-3's MIT notice, and the files that follow AdvDupe2's paste and file format credit it.
	do
		local function Src(p) local h = io.open(root .. p, "rb") local s = h:read("*a") h:close() return s end
		local g = Src("lua/tw/sv_acf_guards.lua")
		check(g:find("Copyright (c) 2019 Stooberton", 1, true) ~= nil and g:find("Permission is hereby granted, free of charge", 1, true) ~= nil
			and g:find("The above copyright notice and this permission notice shall be included", 1, true) ~= nil and g:find('THE SOFTWARE IS PROVIDED "AS IS"', 1, true) ~= nil,
			"notices: the ACF-3 copy carries ACF-3's MIT notice")
		local okAll = true
		for _, f in ipairs({ "lua/tw/sv_paste.lua", "lua/tw/sv_dupecodec.lua", "lua/tw/sv_paste_constraints.lua" }) do
			local s = Src(f)
			-- Apache 2.0 section 4: name the licence, say the file was changed, and point at the shipped copy
			if not (s:find("Credit: AdvDupe2", 1, true) and s:find("Apache License, Version 2.0", 1, true) and s:find("changed", 1, true) and s:find("lua/tw/licenses.lua", 1, true)) then okAll = false end
		end
		check(okAll, "notices: the paster and decoder credit AdvDupe2, name its licence and say they were changed")
		-- TW's own licence (MIT) and every third-party licence text ship with the code.
		local lic, shipped = Src("LICENSE"), Src("lua/tw/licenses.lua")
		check(lic:find("^MIT License") ~= nil and lic:find("Permission is hereby granted, free of charge", 1, true) ~= nil and shipped:find(lic:match("Copyright [^\r\n]+"), 1, true) ~= nil,
			"licence: TW is MIT licensed, and both copies name the same holder")
		check(shipped:find("MIT License", 1, true) ~= nil and shipped:find("Copyright (c) 2019 Stooberton", 1, true) ~= nil and shipped:find("Version 2.0, January 2004", 1, true) ~= nil
			and shipped:find("END OF TERMS AND CONDITIONS", 1, true) ~= nil and shipped:find("9. Accepting Warranty or Additional Liability", 1, true) ~= nil,
			"licence: TW's, ACF-3's and the Apache 2.0 text ship inside the Lua")
		local code = false
		for line in shipped:gmatch("[^\r\n]+") do if not line:find("^%-%-") then code = true end end
		check(not code, "licence: that file is comments only (it runs nothing)")
	end

	-- tw_compat_patches 0: every outside patch comes off (originals back) and none goes on until it is 1 again.
	do
		local savedCV, on = TW.CV.CompatPatches, false
		TW.CV.CompatPatches = { GetBool = function() return on end }
		patch.Verify()
		check(slot.F == newer and not patch.Installed("test_slot"), "patches: switched off, the watch puts the addon's own function back")
		local ok, why = patch.Install("test_slot")
		check(ok == false and tostring(why):find("tw_compat_patches", 1, true) ~= nil, "patches: switched off, an install is refused and says why")
		on = true
		patch.Verify()
		check(slot.F(3) == "wrapped new 3", "patches: switched on again, the watch reinstalls")
		TW.CV.CompatPatches = savedCV
		check(TW.CV.CompatPatches ~= nil, "patches: the switch is a registered setting (tw_compat_patches)")
	end

	-- Someone else wrapped over ours: restoring must not throw their wrapper away.
	local theirs = function(x) return "theirs " .. tostring(x) end
	slot.F = theirs
	check(patch.Restore("test_slot") == false and slot.F == theirs, "patches: restore leaves a slot someone else replaced since")
	patch.Install("test_slot")
	check(patch.Restore("test_slot") == true and slot.F == theirs and not patch.Installed("test_slot"), "patches: restore puts the original back while ours")

	-- Check refuses an original it does not know.
	local s2 = Spec()
	s2.Name, s2.Check = "test_checked", function(o) if o == acfOrig then return true end return false, "changed" end
	patch.Register(s2)
	local ok, why = patch.Install("test_checked")
	check(ok == false and why == "changed" and slot.F == theirs, "patches: Check refuses an unknown original and changes nothing")
	slot.F = nil
	ok, why = patch.Install("test_slot")
	check(ok == false and why ~= nil, "patches: a missing slot is reported, not wrapped")
	patch.Register(Spec())
	slot.F = acfOrig
	patch.Install("test_slot")
	patch.RestoreAll()
	check(slot.F == acfOrig, "patches: RestoreAll puts every original back")

	-- An older TW replacement the registry never saw (a load before it existed): Stale names its original.
	local oldGuard = function(x) return "old guard " .. tostring(x) end
	local s3 = Spec()
	s3.Name, s3.Check = "test_checked", function(o) if o == acfOrig then return true end return false, "changed" end
	s3.Stale = function(cur) if cur == oldGuard then return acfOrig end end
	patch.Register(s3)
	slot.F = oldGuard
	check(patch.Install("test_checked") == true and slot.F(4) == "wrapped orig 4", "patches: an older TW replacement is unwrapped to its original")
	patch.Restore("test_checked")
	check(slot.F == acfOrig, "patches: restoring after a stale replacement puts the real original back")

	-- With: scoped value, restored on return and on error, nested swaps restore in order.
	local t = { V = "a" }
	local r1, r2 = patch.With(t, "V", "b", function(x) return t.V, x end, 7)
	check(r1 == "b" and r2 == 7 and t.V == "a", "patches: With sets the value for the call and returns its results")
	local raised = pcall(patch.With, t, "V", "c", function() error("boom") end)
	check(not raised and t.V == "a", "patches: With restores the value when the call throws")
	patch.With(t, "V", "outer", function()
		patch.With(t, "V", "inner", function() end)
		check(t.V == "outer", "patches: a nested With restores the outer value")
	end)
	check(t.V == "a", "patches: the outer With restores the first value")
	patch.ByName.test_slot, patch.ByName.test_checked = nil, nil
	for i = #patch.Order, 1, -1 do
		if patch.Order[i] == "test_slot" or patch.Order[i] == "test_checked" then table.remove(patch.Order, i) end
	end
end

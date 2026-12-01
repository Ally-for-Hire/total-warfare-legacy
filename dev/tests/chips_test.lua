-- Chip stripping (lua/tw/sv_chips.lua): chips leave the dupe with their constraints and wires; known outputs become
-- bindings TW drives from the unit's drive intent; unknown ones are dropped and reported.
return function(check, root)
	dofile(root .. "lua/tw/sv_chips.lua")
	local c = TW.Chips
	local dupe = { Entities = {
		[1] = { Class = "acf_engine", EntityMods = { WireDupeInfo = { Wires = { Throttle = { Src = 3, SrcId = "Throttle" }, Active = { Src = 2, SrcId = "On" } } } } },
		[2] = { Class = "acf_controller" },
		[3] = { Class = "gmod_wire_expression2", _original = "@name Customs\n@inputs Pod:wirelink F\n" },
		[4] = { Class = "starfall_processor", code = "" },
		[5] = { Class = "acf_turret", EntityMods = { WireDupeInfo = { Wires = { Bearing = { Src = 6, SrcId = "Bearing" }, Extra = { Src = 4, SrcId = "Out" } } } } },
		[6] = { Class = "gmod_wire_expression2", _original = "@name ADADADADAD\226\128\168@inputs A D" },
		[7] = { Class = "gmod_wire_expression2", _original = "@name Hydrawlic (CDUMod)\n" },
		[8] = { Class = "gmod_wire_hydraulic", EntityMods = { WireDupeInfo = { Wires = { Length = { Src = 7, SrcId = "H1" } } } } },
	}, Constraints = { { Type = "Weld", Entity = { { Index = 1 }, { Index = 3 } } }, { Type = "Weld", Entity = { { Index = 1 }, { Index = 2 } } } } }
	local b, r = c.Strip(dupe)
	check(dupe.Entities[7] ~= nil and r.Kept[1] == "Hydrawlic (CDUMod)" and dupe.Entities[8].EntityMods.WireDupeInfo.Wires.Length ~= nil,
		"chips: a chip that only drives suspension is kept with its wires")
	check(r.Removed == 3 and dupe.Entities[3] == nil and dupe.Entities[4] == nil and dupe.Entities[6] == nil, "chips: all three chips leave the dupe (" .. r.Removed .. ")")
	check(#dupe.Constraints == 1, "chips: constraints touching a chip are dropped, others kept")
	local w1 = dupe.Entities[1].EntityMods.WireDupeInfo.Wires
	check(w1.Throttle == nil and w1.Active ~= nil, "chips: wires from chips are removed, wires from other parts kept")
	check(r.Bound == 2 and #r.Dropped == 1 and r.Dropped[1]:find("Extra", 1, true), "chips: known outputs bound, unknown dropped and reported")
	local find = {}
	for _, x in ipairs(b) do find[x.Input] = x end
	check(find.Throttle.AIO == true and find.Throttle.Fn == nil, "chips: Customs throttle is handed to the AIO drivetrain")
	check(find.Bearing.Fn({ TurnLeft = true }) == 45 and find.Bearing.Fn({ TurnRight = true }) == -45, "chips: steering bearing follows A/D")
	check(c.Known.TVMC.Gear == "aio" and c.Known.TVMC.Throttle == "aio", "chips: TVMC transmission is the AIO's job")
	local b2, r2 = c.Strip({ Entities = { [1] = { Class = "acf_engine" } } })
	check(#b2 == 0 and r2.Removed == 0, "chips: a chip-free dupe is untouched")
	-- A Wire link from a part the dupe does not contain (ACF's ur_inal and wcv105 ship one) is dropped, chips or not.
	local wires = { Filter = { Src = 104, SrcId = "Entities" }, Fuel = { Src = 2, SrcId = "Out" } }
	local _, r3 = c.Strip({ Entities = { [1] = { Class = "acf_controller", EntityMods = { WireDupeInfo = { Wires = wires } } }, [2] = { Class = "gmod_wire_value" } } })
	check(r3.Dangling == 1 and wires.Filter == nil and wires.Fuel ~= nil, "chips: a link from a missing part is dropped, a link from a present one kept")
	-- Drive writes only on change.
	local writes = 0
	local ent = { TriggerInput = function() writes = writes + 1 end }
	local ctrl = {}
	c.ByCtrl[ctrl] = { { Ent = ent, Input = "Bearing", Fn = find.Bearing.Fn } }
	local savedValid = IsValid
	IsValid = function(x) return x ~= nil end
	local u = { Ctrl = ctrl, Alive = true, Actions = { TurnLeft = true } }
	c.Drive(u) c.Drive(u) u.Actions = {} c.Drive(u)
	IsValid = savedValid
	check(writes == 2, "chips: an input is written only when its value changes (" .. writes .. " writes)")
end

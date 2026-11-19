-- Chip stripping (lua/pb/sv_chips.lua): chips leave the dupe with their constraints and wires; known outputs become
-- bindings PB drives from the unit's drive intent; unknown ones are dropped and reported.
return function(Check, Root)
	dofile(Root .. "lua/pb/sv_chips.lua")
	local C = PB.Chips
	local Dupe = { Entities = {
		[1] = { Class = "acf_engine", EntityMods = { WireDupeInfo = { Wires = { Throttle = { Src = 3, SrcId = "Throttle" }, Active = { Src = 2, SrcId = "On" } } } } },
		[2] = { Class = "acf_controller" },
		[3] = { Class = "gmod_wire_expression2", _original = "@name Customs\n@inputs Pod:wirelink F\n" },
		[4] = { Class = "starfall_processor", code = "" },
		[5] = { Class = "acf_turret", EntityMods = { WireDupeInfo = { Wires = { Bearing = { Src = 6, SrcId = "Bearing" }, Extra = { Src = 4, SrcId = "Out" } } } } },
		[6] = { Class = "gmod_wire_expression2", _original = "@name ADADADADAD\226\128\168@inputs A D" },
		[7] = { Class = "gmod_wire_expression2", _original = "@name Hydrawlic (CDUMod)\n" },
		[8] = { Class = "gmod_wire_hydraulic", EntityMods = { WireDupeInfo = { Wires = { Length = { Src = 7, SrcId = "H1" } } } } },
	}, Constraints = { { Type = "Weld", Entity = { { Index = 1 }, { Index = 3 } } }, { Type = "Weld", Entity = { { Index = 1 }, { Index = 2 } } } } }
	local B, R = C.Strip(Dupe)
	Check(Dupe.Entities[7] ~= nil and R.Kept[1] == "Hydrawlic (CDUMod)" and Dupe.Entities[8].EntityMods.WireDupeInfo.Wires.Length ~= nil,
		"chips: a chip that only drives suspension is kept with its wires")
	Check(R.Removed == 3 and Dupe.Entities[3] == nil and Dupe.Entities[4] == nil and Dupe.Entities[6] == nil, "chips: all three chips leave the dupe (" .. R.Removed .. ")")
	Check(#Dupe.Constraints == 1, "chips: constraints touching a chip are dropped, others kept")
	local W1 = Dupe.Entities[1].EntityMods.WireDupeInfo.Wires
	Check(W1.Throttle == nil and W1.Active ~= nil, "chips: wires from chips are removed, wires from other parts kept")
	Check(R.Bound == 2 and #R.Dropped == 1 and R.Dropped[1]:find("Extra", 1, true), "chips: known outputs bound, unknown dropped and reported")
	local Find = {}
	for _, X in ipairs(B) do Find[X.Input] = X end
	Check(Find.Throttle.AIO == true and Find.Throttle.Fn == nil, "chips: Customs throttle is handed to the AIO drivetrain")
	Check(Find.Bearing.Fn({ TurnLeft = true }) == 45 and Find.Bearing.Fn({ TurnRight = true }) == -45, "chips: steering bearing follows A/D")
	Check(C.Known.TVMC.Gear == "aio" and C.Known.TVMC.Throttle == "aio", "chips: TVMC transmission is the AIO's job")
	local B2, R2 = C.Strip({ Entities = { [1] = { Class = "acf_engine" } } })
	Check(#B2 == 0 and R2.Removed == 0, "chips: a chip-free dupe is untouched")
	-- Drive writes only on change.
	local Writes = 0
	local Ent = { TriggerInput = function() Writes = Writes + 1 end }
	local Ctrl = {}
	C.ByCtrl[Ctrl] = { { Ent = Ent, Input = "Bearing", Fn = Find.Bearing.Fn } }
	local SavedValid = IsValid
	IsValid = function(X) return X ~= nil end
	local U = { Ctrl = Ctrl, Alive = true, Actions = { TurnLeft = true } }
	C.Drive(U) C.Drive(U) U.Actions = {} C.Drive(U)
	IsValid = SavedValid
	Check(Writes == 2, "chips: an input is written only when its value changes (" .. Writes .. " writes)")
end

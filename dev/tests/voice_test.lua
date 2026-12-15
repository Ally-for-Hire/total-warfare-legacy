-- The one voice (sv_voice.lua): Tell records what Memory keeps, says each line once until it changes, and a kind with no
-- line is recorded and not said.
return function(check, root)
	local saved = { Memory = TW.Memory, Notify = TW.Notify, NotifySide = TW.NotifySide }
	local savedCurTime = CurTime
	dofile(root .. "lua/tw/sv_voice.lua")
	local v = TW.Voice

	local recorded, said, sideSaid, clock = {}, {}, {}, 100
	CurTime = function() return clock end
	TW.Memory = {
		KindIdx = { stand = 10 }, Events = { storm = true },
		Record = function(kind, pos, facts) recorded[#recorded + 1] = { Kind = kind, Unit = facts.Unit } return true end,
	}
	TW.Notify = function(text, color, adminOnly) said[#said + 1] = { Text = text, Color = color, Admin = adminOnly } end
	TW.NotifySide = function(side, text) sideSaid[#sideSaid + 1] = text end
	local red = { GetFactionName = function() return "Red Army" end, GetColorObj = function() return "red" end, EntIndex = function() return 7 end }
	local pos = { x = 1, y = 2, z = 3 }

	local text, color, to = v.Line("offensive", { Side = red })
	check(text == "Red Army launches a general offensive." and color == "red" and to == "all", "voice: a line names its side, wears its colour, goes to everyone")
	check(v.Line("no_such_kind", { Side = red }) == nil, "voice: a kind with no line has no words")

	check(TW.Tell("offensive", { Side = red, Pos = pos }) ~= nil and #said == 1, "voice: Tell says a line")
	check(TW.Tell("offensive", { Side = red, Pos = pos }) == nil and #said == 1, "voice: the same line for the same side is held")
	check(TW.Tell("offensive_end", { Side = red }) ~= nil and #said == 2, "voice: a changed happening is told at once")
	clock = clock + v.HOLD + 1
	check(TW.Tell("offensive", { Side = red, Pos = pos }) ~= nil and #said == 3, "voice: a held line is told again once the hold is over")
	local blue = { GetFactionName = function() return "Blue" end, EntIndex = function() return 8 end }
	check(TW.Tell("offensive", { Side = blue }) ~= nil and #said == 4, "voice: another side's line is not held by the first")

	recorded = {}
	check(TW.Tell("storm", { Pos = pos }) == nil and #said == 4, "voice: a kind with no line says nothing")
	check(#recorded == 1 and recorded[1].Kind == "event" and recorded[1].Unit == "storm", "voice: a world event is recorded as an event naming it")
	TW.Tell("stand", { Pos = pos })
	check(#recorded == 2 and recorded[2].Kind == "stand", "voice: a chronicle kind is recorded as itself")
	TW.Tell("offensive", { Side = blue, Pos = pos })
	check(#recorded == 2, "voice: a kind the chronicle does not keep is not recorded")
	check(TW.Tell("never_heard", {}) == nil and TW.Tell(nil, nil) == nil, "voice: unknown and empty tellings are harmless")

	v.Lines.test_side = { To = "side", Say = function() return "to the side" end }
	TW.Tell("test_side", { Side = red })
	check(#sideSaid == 1 and sideSaid[1] == "to the side", "voice: a side line reaches only that side")
	v.Lines.test_side = nil

	-- a discrete happening (a line marked Each) is said every time it happens, never held
	local before = #said
	TW.Tell("drop_claimed", { Side = red, Supply = 250 })
	TW.Tell("drop_claimed", { Side = red, Supply = 250 })
	check(#said == before + 2 and said[#said].Text == "Red Army claimed the supply drop: +250 supply.", "voice: two crates claimed alike are both said")
	check(v.Line("drop_claimed", { Side = red, Who = "Pat", Supply = 250 }) == "Pat (Red Army) claimed the supply drop: +250 supply.", "voice: a crate a player claimed names the player and the side")
	check(v.Line("drop_landed", { Supply = 250 }) == "Supply cache on the front: the first side to reach it gets 250 supply.", "voice: a crate with no region names the front")
	local salvage, _, salvageTo = v.Line("salvaged", { Side = red, Wreck = "T-72", Supply = 40 })
	check(salvage == "Your infantry salvaged the T-72 wreck: +40 supply." and salvageTo == "side", "voice: a salvage is told to its side, by its infantry when no player did it")

	check(v.Line("doctrine_evolved", { Doctrine = "hunter", Deaths = 6, Facing = "Top", Share = 0.5, Material = "RHA", Ammo = true })
		== "Hunter engineers thickened the roof armour after losing 6 vehicles, 50% of the hits from the roof, and refaced the roof in plain steel, and changed which rounds load first.",
		"voice: a directed evolution names the facing, the losses, the share, the new face and the ammo")
	check(v.Line("doctrine_evolved", { Doctrine = "raider", Deaths = 4 }) == "Raider engineers reworked their designs after losing 4 vehicles.", "voice: an undirected evolution is a rework")
	check(v.Line("doctrine_evolved", { Doctrine = "raider", Deaths = 4, Ammo = true }) == "Raider engineers reworked their designs after losing 4 vehicles, and changed which rounds load first.",
		"voice: a rework that swapped ammo says so")

	check(v.Line("nest_built", { Side = red, What = "mortar pit" }) == "Red Army digs in a mortar pit at a forward post.", "voice: a nest dug in names its side and what it is")
	check(v.Line("gun_emplaced", { Side = red, What = "AT gun" }) == "Red Army emplaces a AT gun at a forward post.", "voice: a gun emplaced at a post keeps its words")

	-- every kind a source tells by name has its words in the voice (a missing line would be recorded and never said)
	local unvoiced, kinds, files = {}, 0, 0
	local list = io.popen('dir /b "' .. (root .. "lua/tw"):gsub("/", "\\") .. '\\*.lua" 2>nul')
	for name in list:lines() do
		local handle = io.open(root .. "lua/tw/" .. name, "rb")
		if handle then
			files = files + 1
			for before, kind in handle:read("*a"):gmatch("(.)Tell%(%s*\"([%w_]+)\"") do
				if before ~= ":" then -- a general's own self:Tell is its banter (sv_general_think.lua), not the voice
					kinds = kinds + 1
					if not v.Lines[kind] then unvoiced[#unvoiced + 1] = name .. ":" .. kind end
				end
			end
			handle:close()
		end
	end
	list:close()
	check(files > 20 and kinds >= 2 and #unvoiced == 0, "voice: every kind told by name has a line (" .. table.concat(unvoiced, ", ") .. ")")

	v.Held, v.HeldN = {}, 0 -- the voice stays loaded for the tests after this one
	TW.Memory, TW.Notify, TW.NotifySide = saved.Memory, saved.Notify, saved.NotifySide
	CurTime = savedCurTime
end

-- Chip stripping. TW does not run a bundled vehicle's E2/Starfall chips, except suspension chips (every wire they drive
-- goes into a suspension part), which keep working. At decode, TW.Chips.Strip removes the other chips, their constraints
-- and the Wire links they fed. A link it understands becomes either an AIO job (the controller links the gearbox and
-- then throttles, shifts and steers through it itself) or, where the AIO has no equivalent, a binding TW drives from
-- the unit's drive intent (Unit.Actions, the same W/A/S/D the AIO gets). Other links are dropped and logged.
-- What each known chip did, from its source: dev/docs/CHIPS.md.

TW = TW or {}
TW.Chips = TW.Chips or {}
local Chips = TW.Chips

Chips.Classes = TW.Packs.CHIPS
Chips.ByCtrl = setmetatable({}, { __mode = "k" }) -- controller entity -> resolved bindings of its vehicle
-- A chip is kept when every wire it drives goes into one of these.
Chips.Suspension = { gmod_wire_hydraulic = true, gmod_wire_winch = true, gmod_wire_elastic = true, gmod_wire_muscle = true }
local AIO = "aio" -- marker: this output is the AIO drivetrain's job (link the controller to the gearbox)

local function Moving(actions) return actions.MoveForward or actions.MoveBack or actions.TurnLeft or actions.TurnRight end
local function Const(value) return function() return value end end

-- Known chips by @name: output -> value function (Actions, Speed km/h, target entity).
Chips.Known = {
	-- y-266_g: throttle 100 while any drive key is held (AIO drivetrain does this); FLIR toggle (cosmetic, off).
	["Customs"] = { Throttle = AIO, FLIR = Const(0) },
	-- boomba_porjee_lt1 transmission controller: throttle, reverse, shifting and transfer-case steering, all of which the
	-- AIO drivetrain does once it is linked to the gearbox.
	["TVMC"] = { Throttle = AIO, Gear = AIO, Clutch = AIO, BrakeLatch = AIO },
	-- boomba_porjee_lt1 steering mounts: the AIO has no turret-bearing steering, so TW drives these.
	["WSWSWSWS"] = { Bearing = function(actions) return actions.MoveForward and 45 or actions.MoveBack and -45 or 0 end },
	["ADADADADAD"] = { Bearing = function(actions) return actions.TurnLeft and 45 or actions.TurnRight and -45 or 0 end },
}

local function ChipName(entData)
	local code = entData._original or entData.code or ""
	if not isstring(code) then return "?" end
	-- Stored E2 sources may separate lines with bytes other than \n, so the name ends at the first non-printable byte.
	local name = code:match("@name[ \t]+([\32-\126]+)")
	if name then return (name:gsub("%s+$", "")) end
	return entData.Class == "starfall_processor" and "starfall" or "unnamed"
end

--- Drops Wire links whose source entity is not in the dupe (in place). Some shipped dupes carry one (ACF's ur_inal:
--- acf_controller.Filter from entity 104; wcv105: primitive_shape.Fade from 154), and Wire prints "Could not find the
--- output entity" for each on every paste. Returns how many were dropped.
function Chips.DropDangling(dupe)
	local dropped = 0
	for _, entData in pairs(dupe.Entities) do
		local info = type(entData) == "table" and type(entData.EntityMods) == "table" and entData.EntityMods.WireDupeInfo
		local wires = type(info) == "table" and info.Wires
		if type(wires) == "table" then
			for inputName, wire in pairs(wires) do
				local from = type(wire) == "table" and wire.Src
				if from ~= nil and dupe.Entities[tonumber(from) or from] == nil and dupe.Entities[tostring(from)] == nil then
					wires[inputName] = nil
					dropped = dropped + 1
				end
			end
		end
	end
	return dropped
end

--- Removes chips from a decoded dupe (in place). Returns bindings { Ent = index, Input, Chip, Out, Fn } and a report
--- { Removed = n, Bound = n, Dropped = { "chip.Out -> class.Input", ... } }.
function Chips.Strip(dupe)
	local report, bindings = { Removed = 0, Bound = 0, Dropped = {}, Names = {} }, {}
	if type(dupe) ~= "table" or type(dupe.Entities) ~= "table" then return bindings, report end
	report.Dangling = Chips.DropDangling(dupe)
	local goneChips, chipFeeds = {}, {}
	for id, entData in pairs(dupe.Entities) do
		if type(entData) == "table" and Chips.Classes[entData.Class] then goneChips[tonumber(id) or id] = ChipName(entData) end
	end
	-- What each chip drives: a chip whose every output link goes into a suspension part stays.
	for _, entData in pairs(dupe.Entities) do
		local info = type(entData) == "table" and type(entData.EntityMods) == "table" and entData.EntityMods.WireDupeInfo
		for _, wire in pairs(type(info) == "table" and type(info.Wires) == "table" and info.Wires or {}) do
			local from = type(wire) == "table" and (tonumber(wire.Src) or wire.Src)
			if from and goneChips[from] then
				chipFeeds[from] = chipFeeds[from] or { Susp = true }
				if not Chips.Suspension[entData.Class] then chipFeeds[from].Susp = false end
			end
		end
	end
	report.Kept = {}
	for chipId, feed in pairs(chipFeeds) do
		if feed.Susp then report.Kept[#report.Kept + 1] = goneChips[chipId] goneChips[chipId] = nil end
	end
	for chipId in pairs(goneChips) do
		dupe.Entities[chipId], dupe.Entities[tostring(chipId)] = nil, nil
		report.Removed = report.Removed + 1
		report.Names[#report.Names + 1] = goneChips[chipId]
	end
	if report.Removed == 0 then return bindings, report end
	local kept = {}
	for _, constr in pairs(dupe.Constraints or {}) do
		local touches = false
		for _, conEnt in pairs(type(constr) == "table" and type(constr.Entity) == "table" and constr.Entity or {}) do
			if type(conEnt) == "table" and goneChips[tonumber(conEnt.Index) or conEnt.Index] then touches = true end
		end
		if not touches then kept[#kept + 1] = constr end
	end
	dupe.Constraints = kept
	for id, entData in pairs(dupe.Entities) do
		local info = type(entData) == "table" and type(entData.EntityMods) == "table" and entData.EntityMods.WireDupeInfo
		local wires = type(info) == "table" and info.Wires
		if type(wires) == "table" then
			for inputValue, wire in pairs(wires) do
				local from = type(wire) == "table" and goneChips[tonumber(wire.Src) or wire.Src]
				if from then
					wires[inputValue] = nil
					local fn = Chips.Known[from] and Chips.Known[from][wire.SrcId]
					if fn then
						bindings[#bindings + 1] = { Ent = tonumber(id) or id, Class = entData.Class, Input = inputValue, Chip = from, Out = wire.SrcId,
							Fn = fn ~= AIO and fn or nil, AIO = fn == AIO or nil }
						report.Bound = report.Bound + 1
					else
						report.Dropped[#report.Dropped + 1] = from .. "." .. tostring(wire.SrcId) .. " -> " .. tostring(entData.Class) .. "." .. tostring(inputValue)
					end
				end
			end
		end
	end
	return bindings, report
end

--- Turns bindings into live ones for one pasted vehicle (Created: dupe index -> entity) and registers them on its controllers.
function Chips.Attach(bindings, created, ctrls)
	if not (bindings and bindings[1] and created) then return nil end
	local live, gearbox = {}, nil
	for _, binding in ipairs(bindings) do
		local ent = created[binding.Ent] or created[tostring(binding.Ent)]
		if binding.AIO and IsValid(ent) then
			if ent:GetClass() == "acf_gearbox" then gearbox = gearbox or ent
			elseif istable(ent.Gearboxes) then gearbox = gearbox or next(ent.Gearboxes) end
		elseif IsValid(ent) and ent.TriggerInput and binding.Fn then live[#live + 1] = { Ent = ent, Input = binding.Input, Fn = binding.Fn } end
	end
	-- The AIO drives the drivetrain once it has the main gearbox; only link when the controller has none.
	for _, ctrl in ipairs(ctrls or {}) do
		if IsValid(ctrl) and IsValid(gearbox) and not IsValid(TW.ACFLink(ctrl, "Gearbox")) and ctrl.Link then
			local ok, linked, reason = pcall(ctrl.Link, ctrl, gearbox)
			if not (ok and linked) then TW.Print("[TW] chips: AIO could not take the gearbox: " .. tostring(ok and reason or linked)) end
		end
	end
	if not live[1] then return nil end
	for _, ctrl in ipairs(ctrls or {}) do if IsValid(ctrl) then Chips.ByCtrl[ctrl] = live end end
	return live
end

local Idle = {}

--- Drives one unit's bindings; writes an input only when its value changes.
function Chips.Drive(unit)
	local live = unit.Ctrl and Chips.ByCtrl[unit.Ctrl]
	if not live then return end
	local actions = (unit.Alive and unit.Actions) or Idle
	local speed = unit.Vel and unit.Vel:Length() * TW.Units.K.KMH or 0
	for _, binding in ipairs(live) do
		if IsValid(binding.Ent) then
			local ok, value = pcall(binding.Fn, actions, speed, binding.Ent)
			if ok and value ~= nil and value ~= binding.Last then
				binding.Last = value
				pcall(binding.Ent.TriggerInput, binding.Ent, binding.Input, value)
			end
		end
	end
end

timer.Create("TW_ChipBindings", 0.1, 0, function()
	if not TW.CV.Enabled:GetBool() then return end
	if not next(Chips.ByCtrl) then return end
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		Chips.Drive(unit)
	end
end)

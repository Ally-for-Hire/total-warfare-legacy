-- Chip stripping. PB does not run a bundled vehicle's E2/Starfall chips, except suspension chips (every wire they drive
-- goes into a suspension part), which keep working. At decode, PB.Chips.Strip removes the other chips, their constraints
-- and the Wire links they fed. A link it understands becomes either an AIO job (the controller links the gearbox and
-- then throttles, shifts and steers through it itself) or, where the AIO has no equivalent, a binding PB drives from
-- the unit's drive intent (Unit.Actions, the same W/A/S/D the AIO gets). Other links are dropped and logged.
-- What each known chip did, from its source: dev/docs/CHIPS.md.

PB = PB or {}
PB.Chips = PB.Chips or {}
local Chips = PB.Chips

Chips.Classes = { gmod_wire_expression2 = true, starfall_processor = true }
Chips.ByCtrl = setmetatable({}, { __mode = "k" }) -- controller entity -> resolved bindings of its vehicle
-- A chip is kept when every wire it drives goes into one of these.
Chips.Suspension = { gmod_wire_hydraulic = true, gmod_wire_winch = true, gmod_wire_elastic = true, gmod_wire_muscle = true }
local AIO = "aio" -- marker: this output is the AIO drivetrain's job (link the controller to the gearbox)

local function Moving(a) return a.MoveForward or a.MoveBack or a.TurnLeft or a.TurnRight end
local function Const(v) return function() return v end end

-- Known chips by @name: output -> value function (Actions, Speed km/h, target entity).
Chips.Known = {
	-- y-266_g: throttle 100 while any drive key is held (AIO drivetrain does this); FLIR toggle (cosmetic, off).
	["Customs"] = { Throttle = AIO, FLIR = Const(0) },
	-- boomba_porjee_lt1 transmission controller: throttle, reverse, shifting and transfer-case steering, all of which the
	-- AIO drivetrain does once it is linked to the gearbox.
	["TVMC"] = { Throttle = AIO, Gear = AIO, Clutch = AIO, BrakeLatch = AIO },
	-- boomba_porjee_lt1 steering mounts: the AIO has no turret-bearing steering, so PB drives these.
	["WSWSWSWS"] = { Bearing = function(a) return a.MoveForward and 45 or a.MoveBack and -45 or 0 end },
	["ADADADADAD"] = { Bearing = function(a) return a.TurnLeft and 45 or a.TurnRight and -45 or 0 end },
}

local function ChipName(src)
	local code = src._original or src.code or ""
	if not isstring(code) then return "?" end
	-- Stored E2 sources may separate lines with bytes other than \n, so the name ends at the first non-printable byte.
	local name = code:match("@name[ \t]+([\32-\126]+)")
	if name then return (name:gsub("%s+$", "")) end
	return src.Class == "starfall_processor" and "starfall" or "unnamed"
end

--- Removes chips from a decoded dupe (in place). Returns bindings { Ent = index, Input, Chip, Out, Fn } and a report
--- { Removed = n, Bound = n, Dropped = { "chip.Out -> class.Input", ... } }.
function Chips.Strip(dupe)
	local report, bindings = { Removed = 0, Bound = 0, Dropped = {}, Names = {} }, {}
	if type(dupe) ~= "table" or type(dupe.Entities) ~= "table" then return bindings, report end
	local gone, feeds = {}, {}
	for k, src in pairs(dupe.Entities) do
		if type(src) == "table" and Chips.Classes[src.Class] then gone[tonumber(k) or k] = ChipName(src) end
	end
	-- What each chip drives: a chip whose every output link goes into a suspension part stays.
	for _, src in pairs(dupe.Entities) do
		local info = type(src) == "table" and type(src.EntityMods) == "table" and src.EntityMods.WireDupeInfo
		for _, w in pairs(type(info) == "table" and type(info.Wires) == "table" and info.Wires or {}) do
			local from = type(w) == "table" and (tonumber(w.Src) or w.Src)
			if from and gone[from] then
				feeds[from] = feeds[from] or { Susp = true }
				if not Chips.Suspension[src.Class] then feeds[from].Susp = false end
			end
		end
	end
	report.Kept = {}
	for k, f in pairs(feeds) do
		if f.Susp then report.Kept[#report.Kept + 1] = gone[k] gone[k] = nil end
	end
	for k in pairs(gone) do
		dupe.Entities[k], dupe.Entities[tostring(k)] = nil, nil
		report.Removed = report.Removed + 1
		report.Names[#report.Names + 1] = gone[k]
	end
	if report.Removed == 0 then return bindings, report end
	local kept = {}
	for _, c in pairs(dupe.Constraints or {}) do
		local touches = false
		for _, ce in pairs(type(c) == "table" and type(c.Entity) == "table" and c.Entity or {}) do
			if type(ce) == "table" and gone[tonumber(ce.Index) or ce.Index] then touches = true end
		end
		if not touches then kept[#kept + 1] = c end
	end
	dupe.Constraints = kept
	for k, src in pairs(dupe.Entities) do
		local info = type(src) == "table" and type(src.EntityMods) == "table" and src.EntityMods.WireDupeInfo
		local wires = type(info) == "table" and info.Wires
		if type(wires) == "table" then
			for inputValue, w in pairs(wires) do
				local from = type(w) == "table" and gone[tonumber(w.Src) or w.Src]
				if from then
					wires[inputValue] = nil
					local fn = Chips.Known[from] and Chips.Known[from][w.SrcId]
					if fn then
						bindings[#bindings + 1] = { Ent = tonumber(k) or k, Class = src.Class, Input = inputValue, Chip = from, Out = w.SrcId,
							Fn = fn ~= AIO and fn or nil, AIO = fn == AIO or nil }
						report.Bound = report.Bound + 1
					else
						report.Dropped[#report.Dropped + 1] = from .. "." .. tostring(w.SrcId) .. " -> " .. tostring(src.Class) .. "." .. tostring(inputValue)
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
	for _, b in ipairs(bindings) do
		local ent = created[b.Ent] or created[tostring(b.Ent)]
		if b.AIO and IsValid(ent) then
			if ent:GetClass() == "acf_gearbox" then gearbox = gearbox or ent
			elseif istable(ent.Gearboxes) then gearbox = gearbox or next(ent.Gearboxes) end
		elseif IsValid(ent) and ent.TriggerInput and b.Fn then live[#live + 1] = { Ent = ent, Input = b.Input, Fn = b.Fn } end
	end
	-- The AIO drives the drivetrain once it has the main gearbox; only link when the controller has none.
	for _, c in ipairs(ctrls or {}) do
		if IsValid(c) and IsValid(gearbox) and not IsValid(PB.ACFLink(c, "Gearbox")) and c.Link then
			local ok, done, why = pcall(c.Link, c, gearbox)
			if not (ok and done) then print("[PB] chips: AIO could not take the gearbox: " .. tostring(ok and why or done)) end
		end
	end
	if not live[1] then return nil end
	for _, c in ipairs(ctrls or {}) do if IsValid(c) then Chips.ByCtrl[c] = live end end
	return live
end

local KMH = 0.09144 -- source units/s to km/h (ACF convention)
local Idle = {}

--- Drives one unit's bindings; writes an input only when its value changes.
function Chips.Drive(u)
	local live = u.Ctrl and Chips.ByCtrl[u.Ctrl]
	if not live then return end
	local a = (u.Alive and u.Actions) or Idle
	local speed = u.Vel and u.Vel:Length() * KMH or 0
	for _, b in ipairs(live) do
		if IsValid(b.Ent) then
			local ok, v = pcall(b.Fn, a, speed, b.Ent)
			if ok and v ~= nil and v ~= b.Last then
				b.Last = v
				pcall(b.Ent.TriggerInput, b.Ent, b.Input, v)
			end
		end
	end
end

if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("chip_bindings", 0.1, function()
		if not next(Chips.ByCtrl) then return end
		for _, u in ipairs(PB.Units and PB.Units.All() or {}) do
			if not u.Dormant then Chips.Drive(u) end -- a dormant vehicle's inputs do not change
		end
	end)
end

-- Chip stripping. PB does not run a bundled vehicle's E2/Starfall chips, except suspension chips (every wire they drive
-- goes into a suspension part), which keep working. At decode, PB.Chips.Strip removes the other chips, their constraints
-- and the Wire links they fed. A link it understands becomes either an AIO job (the controller links the gearbox and
-- then throttles, shifts and steers through it itself) or, where the AIO has no equivalent, a binding PB drives from
-- the unit's drive intent (Unit.Actions, the same W/A/S/D the AIO gets). Other links are dropped and logged.
-- What each known chip did, from its source: docs/CHIPS.md.

PB = PB or {}
PB.Chips = PB.Chips or {}
local Chips = PB.Chips

Chips.Classes = { gmod_wire_expression2 = true, starfall_processor = true }
Chips.ByCtrl = setmetatable({}, { __mode = "k" }) -- controller entity -> resolved bindings of its vehicle
-- A chip is kept when every wire it drives goes into one of these.
Chips.Suspension = { gmod_wire_hydraulic = true, gmod_wire_winch = true, gmod_wire_elastic = true, gmod_wire_muscle = true }
local AIO = "aio" -- marker: this output is the AIO drivetrain's job (link the controller to the gearbox)

local function Moving(A) return A.MoveForward or A.MoveBack or A.TurnLeft or A.TurnRight end
local function Const(V) return function() return V end end

-- Known chips by @name: output -> value function (Actions, Speed km/h, target entity).
Chips.Known = {
	-- y-266_g: throttle 100 while any drive key is held (AIO drivetrain does this); FLIR toggle (cosmetic, off).
	["Customs"] = { Throttle = AIO, FLIR = Const(0) },
	-- boomba_porjee_lt1 transmission controller: throttle, reverse, shifting and transfer-case steering, all of which the
	-- AIO drivetrain does once it is linked to the gearbox.
	["TVMC"] = { Throttle = AIO, Gear = AIO, Clutch = AIO, BrakeLatch = AIO },
	-- boomba_porjee_lt1 steering mounts: the AIO has no turret-bearing steering, so PB drives these.
	["WSWSWSWS"] = { Bearing = function(A) return A.MoveForward and 45 or A.MoveBack and -45 or 0 end },
	["ADADADADAD"] = { Bearing = function(A) return A.TurnLeft and 45 or A.TurnRight and -45 or 0 end },
}

local function ChipName(Src)
	local Code = Src._original or Src.code or ""
	if not isstring(Code) then return "?" end
	-- Stored E2 sources may separate lines with bytes other than \n, so the name ends at the first non-printable byte.
	local Name = Code:match("@name[ \t]+([\32-\126]+)")
	if Name then return (Name:gsub("%s+$", "")) end
	return Src.Class == "starfall_processor" and "starfall" or "unnamed"
end

--- Removes chips from a decoded dupe (in place). Returns bindings { Ent = index, Input, Chip, Out, Fn } and a report
--- { Removed = n, Bound = n, Dropped = { "chip.Out -> class.Input", ... } }.
function Chips.Strip(Dupe)
	local Report, Bindings = { Removed = 0, Bound = 0, Dropped = {}, Names = {} }, {}
	if type(Dupe) ~= "table" or type(Dupe.Entities) ~= "table" then return Bindings, Report end
	local Gone, Feeds = {}, {}
	for K, Src in pairs(Dupe.Entities) do
		if type(Src) == "table" and Chips.Classes[Src.Class] then Gone[tonumber(K) or K] = ChipName(Src) end
	end
	-- What each chip drives: a chip whose every output link goes into a suspension part stays.
	for _, Src in pairs(Dupe.Entities) do
		local Info = type(Src) == "table" and type(Src.EntityMods) == "table" and Src.EntityMods.WireDupeInfo
		for _, W in pairs(type(Info) == "table" and type(Info.Wires) == "table" and Info.Wires or {}) do
			local From = type(W) == "table" and (tonumber(W.Src) or W.Src)
			if From and Gone[From] then
				Feeds[From] = Feeds[From] or { Susp = true }
				if not Chips.Suspension[Src.Class] then Feeds[From].Susp = false end
			end
		end
	end
	Report.Kept = {}
	for K, F in pairs(Feeds) do
		if F.Susp then Report.Kept[#Report.Kept + 1] = Gone[K] Gone[K] = nil end
	end
	for K in pairs(Gone) do
		Dupe.Entities[K], Dupe.Entities[tostring(K)] = nil, nil
		Report.Removed = Report.Removed + 1
		Report.Names[#Report.Names + 1] = Gone[K]
	end
	if Report.Removed == 0 then return Bindings, Report end
	local Kept = {}
	for _, C in pairs(Dupe.Constraints or {}) do
		local Touches = false
		for _, CE in pairs(type(C) == "table" and type(C.Entity) == "table" and C.Entity or {}) do
			if type(CE) == "table" and Gone[tonumber(CE.Index) or CE.Index] then Touches = true end
		end
		if not Touches then Kept[#Kept + 1] = C end
	end
	Dupe.Constraints = Kept
	for K, Src in pairs(Dupe.Entities) do
		local Info = type(Src) == "table" and type(Src.EntityMods) == "table" and Src.EntityMods.WireDupeInfo
		local Wires = type(Info) == "table" and Info.Wires
		if type(Wires) == "table" then
			for Input, W in pairs(Wires) do
				local From = type(W) == "table" and Gone[tonumber(W.Src) or W.Src]
				if From then
					Wires[Input] = nil
					local Fn = Chips.Known[From] and Chips.Known[From][W.SrcId]
					if Fn then
						Bindings[#Bindings + 1] = { Ent = tonumber(K) or K, Class = Src.Class, Input = Input, Chip = From, Out = W.SrcId,
							Fn = Fn ~= AIO and Fn or nil, AIO = Fn == AIO or nil }
						Report.Bound = Report.Bound + 1
					else
						Report.Dropped[#Report.Dropped + 1] = From .. "." .. tostring(W.SrcId) .. " -> " .. tostring(Src.Class) .. "." .. tostring(Input)
					end
				end
			end
		end
	end
	return Bindings, Report
end

--- Turns bindings into live ones for one pasted vehicle (Created: dupe index -> entity) and registers them on its controllers.
function Chips.Attach(Bindings, Created, Ctrls)
	if not (Bindings and Bindings[1] and Created) then return nil end
	local Live, Gearbox = {}, nil
	for _, B in ipairs(Bindings) do
		local Ent = Created[B.Ent] or Created[tostring(B.Ent)]
		if B.AIO and IsValid(Ent) then
			if Ent:GetClass() == "acf_gearbox" then Gearbox = Gearbox or Ent
			elseif istable(Ent.Gearboxes) then Gearbox = Gearbox or next(Ent.Gearboxes) end
		elseif IsValid(Ent) and Ent.TriggerInput and B.Fn then Live[#Live + 1] = { Ent = Ent, Input = B.Input, Fn = B.Fn } end
	end
	-- The AIO drives the drivetrain once it has the main gearbox; only link when the controller has none.
	for _, C in ipairs(Ctrls or {}) do
		if IsValid(C) and IsValid(Gearbox) and not IsValid(PB.ACFLink(C, "Gearbox")) and C.Link then
			local Ok, Done, Why = pcall(C.Link, C, Gearbox)
			if not (Ok and Done) then print("[PB] chips: AIO could not take the gearbox: " .. tostring(Ok and Why or Done)) end
		end
	end
	if not Live[1] then return nil end
	for _, C in ipairs(Ctrls or {}) do if IsValid(C) then Chips.ByCtrl[C] = Live end end
	return Live
end

local KMH = 0.09144 -- source units/s to km/h (ACF convention)
local Idle = {}

--- Drives one unit's bindings; writes an input only when its value changes.
function Chips.Drive(U)
	local Live = U.Ctrl and Chips.ByCtrl[U.Ctrl]
	if not Live then return end
	local A = (U.Alive and U.Actions) or Idle
	local Speed = U.Vel and U.Vel:Length() * KMH or 0
	for _, B in ipairs(Live) do
		if IsValid(B.Ent) then
			local Ok, V = pcall(B.Fn, A, Speed, B.Ent)
			if Ok and V ~= nil and V ~= B.Last then
				B.Last = V
				pcall(B.Ent.TriggerInput, B.Ent, B.Input, V)
			end
		end
	end
end

if PB.Sched and PB.Sched.Every then
	PB.Sched.Every("chip_bindings", 0.1, function()
		if not next(Chips.ByCtrl) then return end
		for _, U in ipairs(PB.Units and PB.Units.All() or {}) do
			if not U.Dormant then Chips.Drive(U) end -- a dormant vehicle's inputs do not change
		end
	end)
end

-- Chip stripping (owner directive 2026-11-19: "for public vehicles strip the chips when we use them and just use their
-- functionality"). PB never runs a bundled vehicle's E2/Starfall chips. At decode, PB.Chips.Strip removes every chip,
-- its constraints and the Wire links it fed, and turns each link it understands into a binding: PB drives that input
-- itself from the unit's own drive intent (Unit.Actions, the same W/A/S/D the AIO controller gets). Links from chips PB
-- does not know are dropped and logged. What each known chip did, from its source: docs/CHIPS.md.

PB = PB or {}
PB.Chips = PB.Chips or {}
local Chips = PB.Chips

Chips.Classes = { gmod_wire_expression2 = true, starfall_processor = true }
Chips.ByCtrl = setmetatable({}, { __mode = "k" }) -- controller entity -> resolved bindings of its vehicle

local function Moving(A) return A.MoveForward or A.MoveBack or A.TurnLeft or A.TurnRight end
local function Const(V) return function() return V end end

-- Known chips by @name: output -> value function (Actions, Speed km/h, target entity).
Chips.Known = {
	-- y-266_g: throttle 100 while any drive key is held; FLIR toggle (cosmetic, off).
	["Customs"] = { Throttle = function(A) return Moving(A) and 100 or 0 end, FLIR = Const(0) },
	-- boomba_porjee_lt1 transmission controller: throttle 100 on any key, last gear (reverse) when backing, else a
	-- forward gear. The chip's RPM shifting is approximated by speed (one gear per 15 km/h, never the reverse gear).
	["TVMC"] = {
		Throttle = function(A) return Moving(A) and 100 or 0 end,
		Gear = function(A, Speed, Ent)
			local Max = tonumber(Ent.MaxGear) or (istable(Ent.Gears) and #Ent.Gears) or 2
			if A.MoveBack then return Max end
			return math.Clamp(1 + math.floor(Speed / 15), 1, math.max(Max - 1, 1))
		end,
	},
	-- boomba_porjee_lt1 steering turrets.
	["WSWSWSWS"] = { Bearing = function(A) return A.MoveForward and 45 or A.MoveBack and -45 or 0 end },
	["ADADADADAD"] = { Bearing = function(A) return A.TurnLeft and 45 or A.TurnRight and -45 or 0 end },
	-- didikrup LT2 hydraulic suspension at rest (H = 18 + 10, V = 0): rear pair 31.7/30.7, the rest 29.
	["Hydrawlic (CDUMod)"] = {
		Constant = Const(30000), Damping = Const(3300),
		H1 = Const(31.7), H2 = Const(30.7), H3 = Const(29), H4 = Const(29), H5 = Const(29), H6 = Const(29),
		H7 = Const(31.7), H8 = Const(30.7), H9 = Const(29), H10 = Const(29), H11 = Const(29), H12 = Const(29),
	},
}

local function ChipName(Src)
	local Code = Src._original or Src.code or ""
	if not isstring(Code) then return "?" end
	return Code:match("@name%s+([^\r\n]+)") and Code:match("@name%s+([^\r\n]+)"):gsub("%s+$", "") or (Src.Class == "starfall_processor" and "starfall" or "unnamed")
end

--- Removes chips from a decoded dupe (in place). Returns bindings { Ent = index, Input, Chip, Out, Fn } and a report
--- { Removed = n, Bound = n, Dropped = { "chip.Out -> class.Input", ... } }.
function Chips.Strip(Dupe)
	local Report, Bindings = { Removed = 0, Bound = 0, Dropped = {}, Names = {} }, {}
	if type(Dupe) ~= "table" or type(Dupe.Entities) ~= "table" then return Bindings, Report end
	local Gone = {}
	for K, Src in pairs(Dupe.Entities) do
		if type(Src) == "table" and Chips.Classes[Src.Class] then Gone[tonumber(K) or K] = ChipName(Src) end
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
						Bindings[#Bindings + 1] = { Ent = tonumber(K) or K, Input = Input, Chip = From, Out = W.SrcId, Fn = Fn }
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
	local Live = {}
	for _, B in ipairs(Bindings) do
		local Ent = Created[B.Ent] or Created[tostring(B.Ent)]
		if IsValid(Ent) and Ent.TriggerInput then Live[#Live + 1] = { Ent = Ent, Input = B.Input, Fn = B.Fn } end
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
		for _, U in ipairs(PB.Units and PB.Units.All() or {}) do Chips.Drive(U) end
	end)
end

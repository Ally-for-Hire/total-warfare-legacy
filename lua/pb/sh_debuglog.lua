-- Pure core of the PB debugger: event ring, filters, JSON encoder, argument checks, rate limits, overlay codec,
-- invariant rules and the plain-sentence "why" diagnostics. No GMod calls, so dev/tests/run_tests.lua runs it headless.
-- Server wiring lives in sv_debug.lua / sv_debug_cmd.lua, client drawing in cl_debug.lua.

PB = PB or {}
PB.DebugLog = PB.DebugLog or {}
local D = PB.DebugLog

local floor, min, max, huge, fmt = math.floor, math.min, math.max, math.huge, string.format

D.Kinds = { spawn = true, order = true, path = true, stall = true, recycle = true, death = true, purchase = true,
	plan = true, capture = true, lost = true, missile = true, fault = true, error = true, invariant = true,
	action = true, squad = true, target = true, note = true }

local function Finite(value) return type(value) == "number" and value == value and value > -huge and value < huge end
D.Finite = Finite

-- Ring buffer ------------------------------------------------------------------------------------------------------
-- Slots are preallocated and overwritten in place: pushing never grows memory, and nothing runs while recording is off.

local Ring = {}
Ring.__index = Ring

function D.NewRing(size)
	size = tonumber(size)
	size = floor(Finite(size) and max(16, min(16384, size)) or 1024)
	local ring = setmetatable({ Size = size, Head = 0, Count = 0, Seq = 0, Slots = {} }, Ring)
	for i = 1, size do ring.Slots[i] = { Seq = 0 } end
	return ring
end

--- Kind: one of D.Kinds; UnitId number|nil; Base faction name|nil; Msg short text; Data small table|nil.
function Ring:Push(time, kind, unitId, base, message, data)
	local newHead = self.Head % self.Size + 1
	self.Head, self.Seq = newHead, self.Seq + 1
	if self.Count < self.Size then self.Count = self.Count + 1 end
	local slot = self.Slots[newHead]
	slot.Seq, slot.T, slot.K, slot.U, slot.B, slot.M, slot.D = self.Seq, time, kind, unitId, base, message, data
	return slot
end

--- Calls Fn(slot) oldest -> newest.
function Ring:Each(fn)
	local size, count, head = self.Size, self.Count, self.Head
	for i = 1, count do fn(self.Slots[(head - count + i - 1) % size + 1]) end
end

function Ring:Clear() self.Head, self.Count = 0, 0 end

-- Filters: "kind=death,stall unit=12 base=red since=60 last=30 words" (all optional, words match the message) -------

local FILTER_KEYS = { kind = true, unit = true, base = true, since = true, last = true }

function D.ParseFilter(str)
	local filter = { Last = 40 }
	str = tostring(str or "")
	if #str > 200 then return nil, "filter too long (200 chars max)" end
	local termCount = 0
	for tok in str:gmatch("%S+") do
		termCount = termCount + 1
		if termCount > 8 then return nil, "too many filter terms (8 max)" end
		local key, value = tok:match("^(%a+)=(.+)$")
		if key then
			key = key:lower()
			if not FILTER_KEYS[key] then return nil, "unknown filter key '" .. key .. "' (kind, unit, base, since, last)" end
			if key == "kind" then
				filter.Kinds = {}
				for kind in value:lower():gmatch("[^,]+") do
					if not D.Kinds[kind] then return nil, "unknown event kind '" .. kind .. "'" end
					filter.Kinds[kind] = true
				end
			elseif key == "base" then
				filter.Base = value:lower():sub(1, 40)
			else
				local num = tonumber(value)
				if not Finite(num) or num < 0 or num > 1e7 then return nil, key .. " needs a number" end
				if key == "unit" then filter.Unit = floor(num) elseif key == "since" then filter.Since = num else filter.Last = max(1, min(500, floor(num))) end
			end
		else
			filter.Words = filter.Words or {}
			filter.Words[#filter.Words + 1] = tok:lower():sub(1, 40)
		end
	end
	return filter
end

function D.Match(filter, slot, now)
	if filter.Kinds and not filter.Kinds[slot.K] then return false end
	if filter.Unit and slot.U ~= filter.Unit then return false end
	if filter.Base and not (slot.B and tostring(slot.B):lower():find(filter.Base, 1, true)) then return false end
	if filter.Since and now and (slot.T or 0) < now - filter.Since then return false end
	if filter.Words then
		local lowerMessage = tostring(slot.M or ""):lower()
		for _, word in ipairs(filter.Words) do if not lowerMessage:find(word, 1, true) then return false end end
	end
	return true
end

--- Newest F.Last matching slots, oldest first.
function Ring:Query(filter, now)
	local out = {}
	self:Each(function(slot) if D.Match(filter, slot, now) then out[#out + 1] = slot end end)
	local extra = #out - (filter.Last or 40)
	if extra > 0 then for i = 1, #out - extra do out[i] = out[i + extra] end for i = #out, #out - extra + 1, -1 do out[i] = nil end end
	return out
end

function D.FormatEvent(slot, refTime)
	return fmt("[%8.1f] %-9s %-5s %-10s %s", (slot.T or 0) - (refTime or 0), tostring(slot.K), slot.U and ("u" .. slot.U) or "-",
		tostring(slot.B or "-"):sub(1, 10), tostring(slot.M or ""))
end

-- JSON encoder: bounded depth, cycle-safe, NaN/inf -> null, optional Yield() between chunks (for PB.Sched jobs) ------

local Esc = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function Str(text) return '"' .. text:gsub('[%c"\\]', function(ch) return Esc[ch] or fmt("\\u%04x", ch:byte()) end) .. '"' end

local function IsVec(value)
	local valueType = type(value)
	return (valueType == "userdata" or (valueType == "table" and getmetatable(value) ~= nil)) and type(value.x) == "number" and type(value.y) == "number" and type(value.z) == "number"
end

function D.ToJSON(value, yield)
	local out, seen, pieceCount = {}, {}, 0
	local function Put(piece)
		pieceCount = pieceCount + 1
		out[pieceCount] = piece
		if yield and pieceCount % 512 == 0 then yield() end
	end
	local function Enc(node, depth)
		local valueType = type(node)
		if node == nil then Put("null")
		elseif valueType == "boolean" then Put(node and "true" or "false")
		elseif valueType == "number" then
			if not Finite(node) then Put("null") elseif node == floor(node) and node > -1e15 and node < 1e15 then Put(fmt("%d", node)) else Put(fmt("%.4f", node)) end
		elseif valueType == "string" then Put(Str(node))
		elseif IsVec(node) then Put(fmt("[%.1f,%.1f,%.1f]", node.x, node.y, node.z))
		elseif valueType == "table" then
			if seen[node] or depth > 10 then Put('"<cut>"') return end
			seen[node] = true
			local arrayLen, count = #node, 0
			for _ in pairs(node) do count = count + 1 end
			if arrayLen > 0 and count == arrayLen then
				Put("[")
				for i = 1, arrayLen do if i > 1 then Put(",") end Enc(node[i], depth + 1) end
				Put("]")
			else
				Put("{")
				local first = true
				for key, item in pairs(node) do
					if type(key) == "string" or type(key) == "number" then
						if not first then Put(",") end
						first = false
						Put(Str(tostring(key)))
						Put(":")
						Enc(item, depth + 1)
					end
				end
				Put("}")
			end
			seen[node] = nil
		else Put(Str(tostring(node))) end
	end
	Enc(value, 0)
	return table.concat(out)
end

--- A ring slot as a plain table for dumps.
function D.EventRow(slot)
	return { t = slot.T and floor(slot.T * 10) / 10, k = slot.K, u = slot.U, b = slot.B, m = slot.M, d = slot.D }
end

-- Argument checks (everything typed at the console is hostile) -----------------------------------------------------

function D.ParseUnitArg(text)
	text = tostring(text or ""):lower()
	if text == "look" or text == "" then return "look" end
	local unitNumber = tonumber(text)
	if Finite(unitNumber) and unitNumber >= 1 and unitNumber <= 1e7 and unitNumber == floor(unitNumber) then return unitNumber end
	return nil, "unit must be an id number or 'look'"
end

function D.ParseNumber(text, lo, hi)
	local parsed = tonumber(text)
	if not Finite(parsed) then return nil, "needs a number" end
	if parsed < lo or parsed > hi then return nil, fmt("must be between %g and %g", lo, hi) end
	return parsed
end

D.OrderTypes = { capture = true, defend = true, attack = true, retreat = true, hold = true }

D.Layers = { units = 1, paths = 2, nav = 4, zones = 8, spawn = 16, missiles = 32, plan = 64 }
D.LayerOrder = { "units", "paths", "nav", "zones", "spawn", "missiles", "plan" }

function D.ParseLayers(text)
	text = tostring(text or ""):lower()
	if text == "" or text == "off" or text == "none" or text == "0" then return 0 end
	if text == "all" then return 127 end
	local mask = 0
	for name in text:gmatch("[^,%s]+") do
		local bits = D.Layers[name]
		if not bits then return nil, "unknown layer '" .. name .. "' (units, paths, nav, zones, spawn, missiles, plan, all, off)" end
		if floor(mask / bits) % 2 == 0 then mask = mask + bits end
	end
	return mask
end

function D.HasLayer(mask, name) return floor(mask / D.Layers[name]) % 2 == 1 end

-- Token-bucket rate limit per caller key, bounded key count.
local Limiter = {}
Limiter.__index = Limiter

function D.NewLimiter(rate, burst) return setmetatable({ Rate = rate, Burst = burst, Keys = {}, N = 0 }, Limiter) end

function Limiter:Allow(key, now)
	local bucket = self.Keys[key]
	if not bucket then
		if self.N >= 256 then self.Keys, self.N = {}, 0 end
		bucket = { Tokens = self.Burst, At = now }
		self.Keys[key], self.N = bucket, self.N + 1
	end
	bucket.Tokens = min(self.Burst, bucket.Tokens + (now - bucket.At) * self.Rate)
	bucket.At = now
	if bucket.Tokens < 1 then return false end
	bucket.Tokens = bucket.Tokens - 1
	return true
end

-- Overlay codec: one schema for the server packer and the client reader (W/R wrap net.Write*/net.Read*) -------------

D.OverlayCaps = { units = 48, paths = 24, pathpts = 24, nav = 300, edges = 600, zones = 32, spawn = 32, missiles = 24, plan = 32 }
local CAP = D.OverlayCaps

local function WPos(writer, pos) writer.Float(pos.x) writer.Float(pos.y) writer.Float(pos.z) end
local function RPos(reader, vec) return vec(reader.Float(), reader.Float(), reader.Float()) end
local function WCol(writer, rgb) writer.UInt(rgb and rgb[1] or 255, 8) writer.UInt(rgb and rgb[2] or 255, 8) writer.UInt(rgb and rgb[3] or 255, 8) end
local function RCol(reader) return { reader.UInt(8), reader.UInt(8), reader.UInt(8) } end
local function Lbl(s) return tostring(s or ""):sub(1, 96) end

local function WList(writer, items, cap, fn)
	local n = min(#items, cap)
	writer.UInt(n, 10)
	for i = 1, n do fn(items[i]) end
end

--- Frame = { Mask, units = { {Id, Pos, Col, Label, Tgt} }, paths = { {Id, Pts} }, nav = { Nodes = {pos}, Edges = { {A, B, Bad} } },
---   zones = { {Pos, Radius, Col, Label} }, spawn = { {Pos, Ok, Label} }, missiles = { {Pos, Tgt} }, plan = { {Pos, Col, Label} } }
function D.PackOverlay(writer, frameData)
	local mask = frameData.Mask or 0
	writer.UInt(mask, 8)
	local has = function(layer) return D.HasLayer(mask, layer) end
	if has("units") then WList(writer, frameData.units or {}, CAP.units, function(unit)
		writer.UInt(unit.Id or 0, 16) WPos(writer, unit.Pos) WCol(writer, unit.Col) writer.String(Lbl(unit.Label))
		writer.Bool(unit.Tgt ~= nil) if unit.Tgt then WPos(writer, unit.Tgt) end
	end) end
	if has("paths") then WList(writer, frameData.paths or {}, CAP.paths, function(path)
		writer.UInt(path.Id or 0, 16) WList(writer, path.Pts or {}, CAP.pathpts, function(point) WPos(writer, point) end)
	end) end
	if has("nav") then
		local nav = frameData.nav or {}
		local nodeCount = min(#(nav.Nodes or {}), CAP.nav)
		WList(writer, nav.Nodes or {}, CAP.nav, function(pos) WPos(writer, pos) end)
		local edges = {}
		for _, edge in ipairs(nav.Edges or {}) do if edge[1] <= nodeCount and edge[2] <= nodeCount then edges[#edges + 1] = edge end end
		WList(writer, edges, CAP.edges, function(edge) writer.UInt(edge[1], 10) writer.UInt(edge[2], 10) writer.Bool(edge[3] and true or false) end)
	end
	if has("zones") then WList(writer, frameData.zones or {}, CAP.zones, function(zone) WPos(writer, zone.Pos) writer.Float(zone.Radius or 0) WCol(writer, zone.Col) writer.String(Lbl(zone.Label)) end) end
	if has("spawn") then WList(writer, frameData.spawn or {}, CAP.spawn, function(spot) WPos(writer, spot.Pos) writer.Bool(spot.Ok and true or false) writer.String(Lbl(spot.Label)) end) end
	if has("missiles") then WList(writer, frameData.missiles or {}, CAP.missiles, function(missile)
		WPos(writer, missile.Pos) writer.Bool(missile.Tgt ~= nil) if missile.Tgt then WPos(writer, missile.Tgt) end
	end) end
	if has("plan") then WList(writer, frameData.plan or {}, CAP.plan, function(planItem) WPos(writer, planItem.Pos) WCol(writer, planItem.Col) writer.String(Lbl(planItem.Label)) end) end
end

function D.UnpackOverlay(reader, vec)
	vec = vec or function(x, y, z) return { x = x, y = y, z = z } end
	local frameData = { Mask = reader.UInt(8) }
	local function List(fn) local out = {} for i = 1, min(reader.UInt(10), 1000) do out[i] = fn() end return out end
	local has = function(layer) return D.HasLayer(frameData.Mask, layer) end
	if has("units") then frameData.units = List(function()
		local unit = { Id = reader.UInt(16), Pos = RPos(reader, vec), Col = RCol(reader), Label = reader.String() }
		if reader.Bool() then unit.Tgt = RPos(reader, vec) end
		return unit
	end) end
	if has("paths") then frameData.paths = List(function() return { Id = reader.UInt(16), Pts = List(function() return RPos(reader, vec) end) } end) end
	if has("nav") then frameData.nav = { Nodes = List(function() return RPos(reader, vec) end) } frameData.nav.Edges = List(function() return { reader.UInt(10), reader.UInt(10), reader.Bool() } end) end
	if has("zones") then frameData.zones = List(function() return { Pos = RPos(reader, vec), Radius = reader.Float(), Col = RCol(reader), Label = reader.String() } end) end
	if has("spawn") then frameData.spawn = List(function() return { Pos = RPos(reader, vec), Ok = reader.Bool(), Label = reader.String() } end) end
	if has("missiles") then frameData.missiles = List(function()
		local missile = { Pos = RPos(reader, vec) }
		if reader.Bool() then missile.Tgt = RPos(reader, vec) end
		return missile
	end) end
	if has("plan") then frameData.plan = List(function() return { Pos = RPos(reader, vec), Col = RCol(reader), Label = reader.String() } end) end
	return frameData
end

-- Invariants: Ctx is a plain snapshot built by sv_debug.lua; State persists between checks --------------------------
-- Ctx = { Now, Units = { {Id, Alive, Ents, ValidEnts, Order, HasPath, PathPending} }, Bases = { {Name, Points} },
--         Orphans = n, SlowTasks = { name = count }, Sizes = { name = n } }

D.NoPathSeconds, D.SlowRepeat, D.GrowthSamples, D.GrowthFloor = 20, 3, 6, 64

function D.CheckInvariants(ctx, state)
	local out, now = {}, ctx.Now or 0
	state.NoPath = state.NoPath or {}
	state.Hist = state.Hist or {}
	local seen = {}
	for _, unit in ipairs(ctx.Units or {}) do
		if unit.Alive and (unit.ValidEnts or 0) == 0 then
			out[#out + 1] = { Key = "noents:" .. unit.Id, Unit = unit.Id, Msg = fmt("unit %d is alive but has no valid entities (%d listed)", unit.Id, unit.Ents or 0),
				Cause = "its contraption was removed (cleanup, admin, map entity) without Unit:Die; the pump should notice within 0.5 s" }
		end
		if unit.Alive and unit.Order and not unit.HasPath then
			seen[unit.Id] = true
			local since = state.NoPath[unit.Id] or now
			state.NoPath[unit.Id] = since
			if now - since >= D.NoPathSeconds then
				out[#out + 1] = { Key = "nopath:" .. unit.Id, Unit = unit.Id, Msg = fmt("unit %d has had a '%s' order but no path for %d s", unit.Id, tostring(unit.Order), now - since),
					Cause = unit.PathPending and "its nav request is stuck in the queue (nav_paths task starved or a callback lost)" or "Repath never ran (no position yet?) or the nav graph is empty" }
			end
		end
	end
	for id in pairs(state.NoPath) do if not seen[id] then state.NoPath[id] = nil end end
	for _, base in ipairs(ctx.Bases or {}) do
		if Finite(base.Points) and base.Points < 0 then
			out[#out + 1] = { Key = "money:" .. tostring(base.Name), Msg = fmt("base %s has negative money (%.0f)", tostring(base.Name), base.Points),
				Cause = "a purchase was charged twice or a refund path subtracted; check purchase/recycle events for this base" }
		end
	end
	if (ctx.Orphans or 0) > 0 then
		out[#out + 1] = { Key = "orphans", Msg = fmt("%d PB NPCs are not in any live squad", ctx.Orphans),
			Cause = "a squad was dropped without removing its members (base removed, Lua refresh, OnMemberGone not called)" }
	end
	for name, count in pairs(ctx.SlowTasks or {}) do
		if count >= D.SlowRepeat then
			out[#out + 1] = { Key = "slow:" .. name, Msg = fmt("'%s' was the heaviest part of %d slow PB ticks", name, count),
				Cause = "that task/job does unbounded work per call; it should yield via PB.Sched.Yield or split its work" }
		end
	end
	for name, size in pairs(ctx.Sizes or {}) do
		local hist = state.Hist[name] or {}
		state.Hist[name] = hist
		hist[#hist + 1] = size
		if #hist > D.GrowthSamples then table.remove(hist, 1) end
		local rising = #hist == D.GrowthSamples and size > D.GrowthFloor
		for i = 2, #hist do if hist[i] <= hist[i - 1] then rising = false break end end
		if rising then
			out[#out + 1] = { Key = "grow:" .. name, Msg = fmt("table %s grew on every one of the last %d checks (now %d)", name, #hist, size),
				Cause = "entries are added but never removed (missing cleanup on death/removal, or a cache without a cap)" }
		end
	end
	return out
end

-- Plain-sentence diagnostics. U is a live unit table (fields may be missing after merges); Ctx = { Speed, NavQueue,
-- HasGun, NoAmmo, SafeZone }. Every branch returns one sentence a player can act on.

local function Ago(now, time) return fmt("%.0f s", max(0, now - (time or now))) end

function D.WhyNotMoving(unit, now, ctx)
	ctx = ctx or {}
	if not unit.Alive then return "It is dead." end
	if not unit.Activated then return "It is still activating after its paste (" .. Ago(now, unit.Spawned) .. " ago)." end
	if unit.Entry and PB.Vehicles and PB.Vehicles.Immobile and PB.Vehicles.Immobile(unit.Entry) then return "Its dupe failed the drive self-test on this map, so it is not expected to drive." end
	local order = unit.Order
	if not order then return "It has no order: its commander has not assigned it yet (plans every 4 s; see pb_debug_base)." end
	if unit.PathPending then return fmt("It is waiting for a route from the nav queue (%d requests queued).", ctx.NavQueue or 0) end
	if not unit.Path then return "It has a '" .. tostring(order.Type) .. "' order but no route yet." end
	if (unit.RecoverUntil or 0) > now then return fmt("It got stuck and is running the unstuck manoeuvre (attempt %d).", unit.StuckCount or 0) end
	if (unit.HaltUntil or 0) > now then return "It stopped for a moment to take an accurate shot." end
	if (unit.YieldUntil or 0) > now then return "It is giving way to another PB vehicle (lower id has right of way)." end
	if unit.Arrived or unit.InHold then return "It reached its '" .. tostring(order.Type) .. "' goal and is holding there." end
	local speed = ctx.Speed or 0
	if not unit.WantsMove then
		if unit.Turning then return "It is turning in place toward its next waypoint." end
		if unit.Target and unit.Traits and (unit.Traits.Standoff or 0) > 0 then return "It is holding at stand-off range to shoot its target." end
		return "It is not applying throttle (holding position for its current order)."
	end
	if speed < 2 then
		return fmt("It is applying throttle but not moving (%.0f s stuck): likely wedged, immobilised by damage, or its engine/gearbox is dead.", unit.StuckTime or 0)
	end
	return fmt("It is moving at %.0f km/h toward waypoint %d of %d ('%s' order).", speed, unit.PathIdx or 0, #unit.Path, tostring(order.Type))
end

function D.WhyNotShooting(unit, now, ctx)
	ctx = ctx or {}
	if not unit.Alive then return "It is dead." end
	if not unit.Activated then return "It is still activating after its paste." end
	if unit.InSafe and ctx.SafeZone then return "It has spawn protection (just spawned inside its own base), so it does not fire yet." end
	if (unit.GunsOffUntil or 0) > now then return fmt("Its guns are paused for %.0f s after an ACF gun error (fault %d).", unit.GunsOffUntil - now, unit.GunFaults or 0) end
	if ctx.HasGun == false then return "It has no working main gun (destroyed, or the dupe has none)." end
	if ctx.NoAmmo then return "Its main gun is out of ammunition." end
	local target = unit.Target
	if not target then return "It has no target: nothing hostile is in engage range (players are friendly until they attack it)." end
	if not target.Visible then return "Its target is out of line of sight (last seen " .. Ago(now, target.LastSeen) .. " ago)." end
	if not unit.AimValid then return "It sees its target but the turret is still traversing onto it." end
	return "It is engaging its target."
end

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

local function Finite(n) return type(n) == "number" and n == n and n > -huge and n < huge end
D.Finite = Finite

-- Ring buffer ------------------------------------------------------------------------------------------------------
-- Slots are preallocated and overwritten in place: pushing never grows memory, and nothing runs while recording is off.

local Ring = {}
Ring.__index = Ring

function D.NewRing(size)
	size = tonumber(size)
	size = floor(Finite(size) and max(16, min(16384, size)) or 1024)
	local r = setmetatable({ Size = size, Head = 0, Count = 0, Seq = 0, Slots = {} }, Ring)
	for i = 1, size do r.Slots[i] = { Seq = 0 } end
	return r
end

--- Kind: one of D.Kinds; UnitId number|nil; Base faction name|nil; Msg short text; Data small table|nil.
function Ring:Push(t, kind, unitId, base, message, data)
	local h = self.Head % self.Size + 1
	self.Head, self.Seq = h, self.Seq + 1
	if self.Count < self.Size then self.Count = self.Count + 1 end
	local s = self.Slots[h]
	s.Seq, s.T, s.K, s.U, s.B, s.M, s.D = self.Seq, t, kind, unitId, base, message, data
	return s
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
	local f = { Last = 40 }
	str = tostring(str or "")
	if #str > 200 then return nil, "filter too long (200 chars max)" end
	local n = 0
	for tok in str:gmatch("%S+") do
		n = n + 1
		if n > 8 then return nil, "too many filter terms (8 max)" end
		local k, v = tok:match("^(%a+)=(.+)$")
		if k then
			k = k:lower()
			if not FILTER_KEYS[k] then return nil, "unknown filter key '" .. k .. "' (kind, unit, base, since, last)" end
			if k == "kind" then
				f.Kinds = {}
				for kind in v:lower():gmatch("[^,]+") do
					if not D.Kinds[kind] then return nil, "unknown event kind '" .. kind .. "'" end
					f.Kinds[kind] = true
				end
			elseif k == "base" then
				f.Base = v:lower():sub(1, 40)
			else
				local num = tonumber(v)
				if not Finite(num) or num < 0 or num > 1e7 then return nil, k .. " needs a number" end
				if k == "unit" then f.Unit = floor(num) elseif k == "since" then f.Since = num else f.Last = max(1, min(500, floor(num))) end
			end
		else
			f.Words = f.Words or {}
			f.Words[#f.Words + 1] = tok:lower():sub(1, 40)
		end
	end
	return f
end

function D.Match(f, s, now)
	if f.Kinds and not f.Kinds[s.K] then return false end
	if f.Unit and s.U ~= f.Unit then return false end
	if f.Base and not (s.B and tostring(s.B):lower():find(f.Base, 1, true)) then return false end
	if f.Since and now and (s.T or 0) < now - f.Since then return false end
	if f.Words then
		local m = tostring(s.M or ""):lower()
		for _, w in ipairs(f.Words) do if not m:find(w, 1, true) then return false end end
	end
	return true
end

--- Newest F.Last matching slots, oldest first.
function Ring:Query(f, now)
	local out = {}
	self:Each(function(s) if D.Match(f, s, now) then out[#out + 1] = s end end)
	local extra = #out - (f.Last or 40)
	if extra > 0 then for i = 1, #out - extra do out[i] = out[i + extra] end for i = #out, #out - extra + 1, -1 do out[i] = nil end end
	return out
end

function D.FormatEvent(s, t0)
	return fmt("[%8.1f] %-9s %-5s %-10s %s", (s.T or 0) - (t0 or 0), tostring(s.K), s.U and ("u" .. s.U) or "-",
		tostring(s.B or "-"):sub(1, 10), tostring(s.M or ""))
end

-- JSON encoder: bounded depth, cycle-safe, NaN/inf -> null, optional Yield() between chunks (for PB.Sched jobs) ------

local Esc = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function Str(s) return '"' .. s:gsub('[%c"\\]', function(c) return Esc[c] or fmt("\\u%04x", c:byte()) end) .. '"' end

local function IsVec(v)
	local t = type(v)
	return (t == "userdata" or (t == "table" and getmetatable(v) ~= nil)) and type(v.x) == "number" and type(v.y) == "number" and type(v.z) == "number"
end

function D.ToJSON(value, yield)
	local out, seen, n = {}, {}, 0
	local function Put(s)
		n = n + 1
		out[n] = s
		if yield and n % 512 == 0 then yield() end
	end
	local function Enc(v, depth)
		local t = type(v)
		if v == nil then Put("null")
		elseif t == "boolean" then Put(v and "true" or "false")
		elseif t == "number" then
			if not Finite(v) then Put("null") elseif v == floor(v) and v > -1e15 and v < 1e15 then Put(fmt("%d", v)) else Put(fmt("%.4f", v)) end
		elseif t == "string" then Put(Str(v))
		elseif IsVec(v) then Put(fmt("[%.1f,%.1f,%.1f]", v.x, v.y, v.z))
		elseif t == "table" then
			if seen[v] or depth > 10 then Put('"<cut>"') return end
			seen[v] = true
			local len, count = #v, 0
			for _ in pairs(v) do count = count + 1 end
			if len > 0 and count == len then
				Put("[")
				for i = 1, len do if i > 1 then Put(",") end Enc(v[i], depth + 1) end
				Put("]")
			else
				Put("{")
				local first = true
				for k, item in pairs(v) do
					if type(k) == "string" or type(k) == "number" then
						if not first then Put(",") end
						first = false
						Put(Str(tostring(k)))
						Put(":")
						Enc(item, depth + 1)
					end
				end
				Put("}")
			end
			seen[v] = nil
		else Put(Str(tostring(v))) end
	end
	Enc(value, 0)
	return table.concat(out)
end

--- A ring slot as a plain table for dumps.
function D.EventRow(s)
	return { t = s.T and floor(s.T * 10) / 10, k = s.K, u = s.U, b = s.B, m = s.M, d = s.D }
end

-- Argument checks (everything typed at the console is hostile) -----------------------------------------------------

function D.ParseUnitArg(s)
	s = tostring(s or ""):lower()
	if s == "look" or s == "" then return "look" end
	local n = tonumber(s)
	if Finite(n) and n >= 1 and n <= 1e7 and n == floor(n) then return n end
	return nil, "unit must be an id number or 'look'"
end

function D.ParseNumber(s, lo, hi)
	local n = tonumber(s)
	if not Finite(n) then return nil, "needs a number" end
	if n < lo or n > hi then return nil, fmt("must be between %g and %g", lo, hi) end
	return n
end

D.OrderTypes = { capture = true, defend = true, attack = true, retreat = true, hold = true }

D.Layers = { units = 1, paths = 2, nav = 4, zones = 8, spawn = 16, missiles = 32, plan = 64 }
D.LayerOrder = { "units", "paths", "nav", "zones", "spawn", "missiles", "plan" }

function D.ParseLayers(s)
	s = tostring(s or ""):lower()
	if s == "" or s == "off" or s == "none" or s == "0" then return 0 end
	if s == "all" then return 127 end
	local mask = 0
	for name in s:gmatch("[^,%s]+") do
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
	local b = self.Keys[key]
	if not b then
		if self.N >= 256 then self.Keys, self.N = {}, 0 end
		b = { Tokens = self.Burst, At = now }
		self.Keys[key], self.N = b, self.N + 1
	end
	b.Tokens = min(self.Burst, b.Tokens + (now - b.At) * self.Rate)
	b.At = now
	if b.Tokens < 1 then return false end
	b.Tokens = b.Tokens - 1
	return true
end

-- Overlay codec: one schema for the server packer and the client reader (W/R wrap net.Write*/net.Read*) -------------

D.OverlayCaps = { units = 48, paths = 24, pathpts = 24, nav = 300, edges = 600, zones = 32, spawn = 32, missiles = 24, plan = 32 }
local CAP = D.OverlayCaps

local function WPos(w, p) w.Float(p.x) w.Float(p.y) w.Float(p.z) end
local function RPos(r, vec) return vec(r.Float(), r.Float(), r.Float()) end
local function WCol(w, c) w.UInt(c and c[1] or 255, 8) w.UInt(c and c[2] or 255, 8) w.UInt(c and c[3] or 255, 8) end
local function RCol(r) return { r.UInt(8), r.UInt(8), r.UInt(8) } end
local function Lbl(s) return tostring(s or ""):sub(1, 96) end

local function WList(w, items, cap, fn)
	local n = min(#items, cap)
	w.UInt(n, 10)
	for i = 1, n do fn(items[i]) end
end

--- Frame = { Mask, units = { {Id, Pos, Col, Label, Tgt} }, paths = { {Id, Pts} }, nav = { Nodes = {pos}, Edges = { {A, B, Bad} } },
---   zones = { {Pos, Radius, Col, Label} }, spawn = { {Pos, Ok, Label} }, missiles = { {Pos, Tgt} }, plan = { {Pos, Col, Label} } }
function D.PackOverlay(w, f)
	local mask = f.Mask or 0
	w.UInt(mask, 8)
	local has = function(l) return D.HasLayer(mask, l) end
	if has("units") then WList(w, f.units or {}, CAP.units, function(u)
		w.UInt(u.Id or 0, 16) WPos(w, u.Pos) WCol(w, u.Col) w.String(Lbl(u.Label))
		w.Bool(u.Tgt ~= nil) if u.Tgt then WPos(w, u.Tgt) end
	end) end
	if has("paths") then WList(w, f.paths or {}, CAP.paths, function(p)
		w.UInt(p.Id or 0, 16) WList(w, p.Pts or {}, CAP.pathpts, function(pt) WPos(w, pt) end)
	end) end
	if has("nav") then
		local nav = f.nav or {}
		local nn = min(#(nav.Nodes or {}), CAP.nav)
		WList(w, nav.Nodes or {}, CAP.nav, function(p) WPos(w, p) end)
		local edges = {}
		for _, e in ipairs(nav.Edges or {}) do if e[1] <= nn and e[2] <= nn then edges[#edges + 1] = e end end
		WList(w, edges, CAP.edges, function(e) w.UInt(e[1], 10) w.UInt(e[2], 10) w.Bool(e[3] and true or false) end)
	end
	if has("zones") then WList(w, f.zones or {}, CAP.zones, function(z) WPos(w, z.Pos) w.Float(z.Radius or 0) WCol(w, z.Col) w.String(Lbl(z.Label)) end) end
	if has("spawn") then WList(w, f.spawn or {}, CAP.spawn, function(s) WPos(w, s.Pos) w.Bool(s.Ok and true or false) w.String(Lbl(s.Label)) end) end
	if has("missiles") then WList(w, f.missiles or {}, CAP.missiles, function(m)
		WPos(w, m.Pos) w.Bool(m.Tgt ~= nil) if m.Tgt then WPos(w, m.Tgt) end
	end) end
	if has("plan") then WList(w, f.plan or {}, CAP.plan, function(p) WPos(w, p.Pos) WCol(w, p.Col) w.String(Lbl(p.Label)) end) end
end

function D.UnpackOverlay(r, vec)
	vec = vec or function(x, y, z) return { x = x, y = y, z = z } end
	local f = { Mask = r.UInt(8) }
	local function List(fn) local out = {} for i = 1, min(r.UInt(10), 1000) do out[i] = fn() end return out end
	local has = function(l) return D.HasLayer(f.Mask, l) end
	if has("units") then f.units = List(function()
		local u = { Id = r.UInt(16), Pos = RPos(r, vec), Col = RCol(r), Label = r.String() }
		if r.Bool() then u.Tgt = RPos(r, vec) end
		return u
	end) end
	if has("paths") then f.paths = List(function() return { Id = r.UInt(16), Pts = List(function() return RPos(r, vec) end) } end) end
	if has("nav") then f.nav = { Nodes = List(function() return RPos(r, vec) end) } f.nav.Edges = List(function() return { r.UInt(10), r.UInt(10), r.Bool() } end) end
	if has("zones") then f.zones = List(function() return { Pos = RPos(r, vec), Radius = r.Float(), Col = RCol(r), Label = r.String() } end) end
	if has("spawn") then f.spawn = List(function() return { Pos = RPos(r, vec), Ok = r.Bool(), Label = r.String() } end) end
	if has("missiles") then f.missiles = List(function()
		local m = { Pos = RPos(r, vec) }
		if r.Bool() then m.Tgt = RPos(r, vec) end
		return m
	end) end
	if has("plan") then f.plan = List(function() return { Pos = RPos(r, vec), Col = RCol(r), Label = r.String() } end) end
	return f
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
	for _, u in ipairs(ctx.Units or {}) do
		if u.Alive and (u.ValidEnts or 0) == 0 then
			out[#out + 1] = { Key = "noents:" .. u.Id, Unit = u.Id, Msg = fmt("unit %d is alive but has no valid entities (%d listed)", u.Id, u.Ents or 0),
				Cause = "its contraption was removed (cleanup, admin, map entity) without Unit:Die; the pump should notice within 0.5 s" }
		end
		if u.Alive and u.Order and not u.HasPath then
			seen[u.Id] = true
			local since = state.NoPath[u.Id] or now
			state.NoPath[u.Id] = since
			if now - since >= D.NoPathSeconds then
				out[#out + 1] = { Key = "nopath:" .. u.Id, Unit = u.Id, Msg = fmt("unit %d has had a '%s' order but no path for %d s", u.Id, tostring(u.Order), now - since),
					Cause = u.PathPending and "its nav request is stuck in the queue (nav_paths task starved or a callback lost)" or "Repath never ran (no position yet?) or the nav graph is empty" }
			end
		end
	end
	for id in pairs(state.NoPath) do if not seen[id] then state.NoPath[id] = nil end end
	for _, b in ipairs(ctx.Bases or {}) do
		if Finite(b.Points) and b.Points < 0 then
			out[#out + 1] = { Key = "money:" .. tostring(b.Name), Msg = fmt("base %s has negative money (%.0f)", tostring(b.Name), b.Points),
				Cause = "a purchase was charged twice or a refund path subtracted; check purchase/recycle events for this base" }
		end
	end
	if (ctx.Orphans or 0) > 0 then
		out[#out + 1] = { Key = "orphans", Msg = fmt("%d PB NPCs are not in any live squad", ctx.Orphans),
			Cause = "a squad was dropped without removing its members (base removed, Lua refresh, OnMemberGone not called)" }
	end
	for name, n in pairs(ctx.SlowTasks or {}) do
		if n >= D.SlowRepeat then
			out[#out + 1] = { Key = "slow:" .. name, Msg = fmt("'%s' was the heaviest part of %d slow PB ticks", name, n),
				Cause = "that task/job does unbounded work per call; it should yield via PB.Sched.Yield or split its work" }
		end
	end
	for name, size in pairs(ctx.Sizes or {}) do
		local h = state.Hist[name] or {}
		state.Hist[name] = h
		h[#h + 1] = size
		if #h > D.GrowthSamples then table.remove(h, 1) end
		local rising = #h == D.GrowthSamples and size > D.GrowthFloor
		for i = 2, #h do if h[i] <= h[i - 1] then rising = false break end end
		if rising then
			out[#out + 1] = { Key = "grow:" .. name, Msg = fmt("table %s grew on every one of the last %d checks (now %d)", name, #h, size),
				Cause = "entries are added but never removed (missing cleanup on death/removal, or a cache without a cap)" }
		end
	end
	return out
end

-- Plain-sentence diagnostics. U is a live unit table (fields may be missing after merges); Ctx = { Speed, NavQueue,
-- HasGun, NoAmmo, SafeZone }. Every branch returns one sentence a player can act on.

local function Ago(now, t) return fmt("%.0f s", max(0, now - (t or now))) end

function D.WhyNotMoving(u, now, ctx)
	ctx = ctx or {}
	if not u.Alive then return "It is dead." end
	if not u.Activated then return "It is still activating after its paste (" .. Ago(now, u.Spawned) .. " ago)." end
	if u.Entry and PB.Vehicles and PB.Vehicles.Immobile and PB.Vehicles.Immobile(u.Entry) then return "Its dupe failed the drive self-test on this map, so it is not expected to drive." end
	local o = u.Order
	if not o then return "It has no order: its commander has not assigned it yet (plans every 4 s; see pb_debug_base)." end
	if u.PathPending then return fmt("It is waiting for a route from the nav queue (%d requests queued).", ctx.NavQueue or 0) end
	if not u.Path then return "It has a '" .. tostring(o.Type) .. "' order but no route yet." end
	if (u.RecoverUntil or 0) > now then return fmt("It got stuck and is running the unstuck manoeuvre (attempt %d).", u.StuckCount or 0) end
	if (u.HaltUntil or 0) > now then return "It stopped for a moment to take an accurate shot." end
	if (u.YieldUntil or 0) > now then return "It is giving way to another PB vehicle (lower id has right of way)." end
	if u.Arrived or u.InHold then return "It reached its '" .. tostring(o.Type) .. "' goal and is holding there." end
	local speed = ctx.Speed or 0
	if not u.WantsMove then
		if u.Turning then return "It is turning in place toward its next waypoint." end
		if u.Target and u.Traits and (u.Traits.Standoff or 0) > 0 then return "It is holding at stand-off range to shoot its target." end
		return "It is not applying throttle (holding position for its current order)."
	end
	if speed < 2 then
		return fmt("It is applying throttle but not moving (%.0f s stuck): likely wedged, immobilised by damage, or its engine/gearbox is dead.", u.StuckTime or 0)
	end
	return fmt("It is moving at %.0f km/h toward waypoint %d of %d ('%s' order).", speed, u.PathIdx or 0, #u.Path, tostring(o.Type))
end

function D.WhyNotShooting(u, now, ctx)
	ctx = ctx or {}
	if not u.Alive then return "It is dead." end
	if not u.Activated then return "It is still activating after its paste." end
	if u.InSafe and ctx.SafeZone then return "It has spawn protection (just spawned inside its own base), so it does not fire yet." end
	if (u.GunsOffUntil or 0) > now then return fmt("Its guns are paused for %.0f s after an ACF gun error (fault %d).", u.GunsOffUntil - now, u.GunFaults or 0) end
	if ctx.HasGun == false then return "It has no working main gun (destroyed, or the dupe has none)." end
	if ctx.NoAmmo then return "Its main gun is out of ammunition." end
	local t = u.Target
	if not t then return "It has no target: nothing hostile is in engage range (players are friendly until they attack it)." end
	if not t.Visible then return "Its target is out of line of sight (last seen " .. Ago(now, t.LastSeen) .. " ago)." end
	if not u.AimValid then return "It sees its target but the turret is still traversing onto it." end
	return "It is engaging its target."
end

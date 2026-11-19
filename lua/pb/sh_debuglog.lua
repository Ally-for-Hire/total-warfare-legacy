-- Pure core of the PB debugger: event ring, filters, JSON encoder, argument checks, rate limits, overlay codec,
-- invariant rules and the plain-sentence "why" diagnostics. No GMod calls, so tests/run_tests.lua runs it headless.
-- Server wiring lives in sv_debug.lua / sv_debug_cmd.lua, client drawing in cl_debug.lua.

PB = PB or {}
PB.DebugLog = PB.DebugLog or {}
local D = PB.DebugLog

local floor, min, max, huge, fmt = math.floor, math.min, math.max, math.huge, string.format

D.Kinds = { spawn = true, order = true, path = true, stall = true, recycle = true, death = true, purchase = true,
	plan = true, capture = true, lost = true, missile = true, fault = true, error = true, invariant = true,
	action = true, squad = true, target = true, note = true }

local function Finite(N) return type(N) == "number" and N == N and N > -huge and N < huge end
D.Finite = Finite

-- Ring buffer ------------------------------------------------------------------------------------------------------
-- Slots are preallocated and overwritten in place: pushing never grows memory, and nothing runs while recording is off.

local Ring = {}
Ring.__index = Ring

function D.NewRing(Size)
	Size = tonumber(Size)
	Size = floor(Finite(Size) and max(16, min(16384, Size)) or 1024)
	local R = setmetatable({ Size = Size, Head = 0, Count = 0, Seq = 0, Slots = {} }, Ring)
	for I = 1, Size do R.Slots[I] = { Seq = 0 } end
	return R
end

--- Kind: one of D.Kinds; UnitId number|nil; Base faction name|nil; Msg short text; Data small table|nil.
function Ring:Push(T, Kind, UnitId, Base, Msg, Data)
	local H = self.Head % self.Size + 1
	self.Head, self.Seq = H, self.Seq + 1
	if self.Count < self.Size then self.Count = self.Count + 1 end
	local S = self.Slots[H]
	S.Seq, S.T, S.K, S.U, S.B, S.M, S.D = self.Seq, T, Kind, UnitId, Base, Msg, Data
	return S
end

--- Calls Fn(slot) oldest -> newest.
function Ring:Each(Fn)
	local Size, Count, Head = self.Size, self.Count, self.Head
	for I = 1, Count do Fn(self.Slots[(Head - Count + I - 1) % Size + 1]) end
end

function Ring:Clear() self.Head, self.Count = 0, 0 end

-- Filters: "kind=death,stall unit=12 base=red since=60 last=30 words" (all optional, words match the message) -------

local FILTER_KEYS = { kind = true, unit = true, base = true, since = true, last = true }

function D.ParseFilter(Str)
	local F = { Last = 40 }
	Str = tostring(Str or "")
	if #Str > 200 then return nil, "filter too long (200 chars max)" end
	local N = 0
	for Tok in Str:gmatch("%S+") do
		N = N + 1
		if N > 8 then return nil, "too many filter terms (8 max)" end
		local K, V = Tok:match("^(%a+)=(.+)$")
		if K then
			K = K:lower()
			if not FILTER_KEYS[K] then return nil, "unknown filter key '" .. K .. "' (kind, unit, base, since, last)" end
			if K == "kind" then
				F.Kinds = {}
				for Kind in V:lower():gmatch("[^,]+") do
					if not D.Kinds[Kind] then return nil, "unknown event kind '" .. Kind .. "'" end
					F.Kinds[Kind] = true
				end
			elseif K == "base" then
				F.Base = V:lower():sub(1, 40)
			else
				local Num = tonumber(V)
				if not Finite(Num) or Num < 0 or Num > 1e7 then return nil, K .. " needs a number" end
				if K == "unit" then F.Unit = floor(Num) elseif K == "since" then F.Since = Num else F.Last = max(1, min(500, floor(Num))) end
			end
		else
			F.Words = F.Words or {}
			F.Words[#F.Words + 1] = Tok:lower():sub(1, 40)
		end
	end
	return F
end

function D.Match(F, S, Now)
	if F.Kinds and not F.Kinds[S.K] then return false end
	if F.Unit and S.U ~= F.Unit then return false end
	if F.Base and not (S.B and tostring(S.B):lower():find(F.Base, 1, true)) then return false end
	if F.Since and Now and (S.T or 0) < Now - F.Since then return false end
	if F.Words then
		local M = tostring(S.M or ""):lower()
		for _, W in ipairs(F.Words) do if not M:find(W, 1, true) then return false end end
	end
	return true
end

--- Newest F.Last matching slots, oldest first.
function Ring:Query(F, Now)
	local Out = {}
	self:Each(function(S) if D.Match(F, S, Now) then Out[#Out + 1] = S end end)
	local Extra = #Out - (F.Last or 40)
	if Extra > 0 then for I = 1, #Out - Extra do Out[I] = Out[I + Extra] end for I = #Out, #Out - Extra + 1, -1 do Out[I] = nil end end
	return Out
end

function D.FormatEvent(S, T0)
	return fmt("[%8.1f] %-9s %-5s %-10s %s", (S.T or 0) - (T0 or 0), tostring(S.K), S.U and ("u" .. S.U) or "-",
		tostring(S.B or "-"):sub(1, 10), tostring(S.M or ""))
end

-- JSON encoder: bounded depth, cycle-safe, NaN/inf -> null, optional Yield() between chunks (for PB.Sched jobs) ------

local Esc = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function Str(S) return '"' .. S:gsub('[%c"\\]', function(C) return Esc[C] or fmt("\\u%04x", C:byte()) end) .. '"' end

local function IsVec(V)
	local T = type(V)
	return (T == "userdata" or (T == "table" and getmetatable(V) ~= nil)) and type(V.x) == "number" and type(V.y) == "number" and type(V.z) == "number"
end

function D.ToJSON(Value, Yield)
	local Out, Seen, N = {}, {}, 0
	local function Put(S)
		N = N + 1
		Out[N] = S
		if Yield and N % 512 == 0 then Yield() end
	end
	local function Enc(V, Depth)
		local T = type(V)
		if V == nil then Put("null")
		elseif T == "boolean" then Put(V and "true" or "false")
		elseif T == "number" then
			if not Finite(V) then Put("null") elseif V == floor(V) and V > -1e15 and V < 1e15 then Put(fmt("%d", V)) else Put(fmt("%.4f", V)) end
		elseif T == "string" then Put(Str(V))
		elseif IsVec(V) then Put(fmt("[%.1f,%.1f,%.1f]", V.x, V.y, V.z))
		elseif T == "table" then
			if Seen[V] or Depth > 10 then Put('"<cut>"') return end
			Seen[V] = true
			local Len, Count = #V, 0
			for _ in pairs(V) do Count = Count + 1 end
			if Len > 0 and Count == Len then
				Put("[")
				for I = 1, Len do if I > 1 then Put(",") end Enc(V[I], Depth + 1) end
				Put("]")
			else
				Put("{")
				local First = true
				for K, Item in pairs(V) do
					if type(K) == "string" or type(K) == "number" then
						if not First then Put(",") end
						First = false
						Put(Str(tostring(K)))
						Put(":")
						Enc(Item, Depth + 1)
					end
				end
				Put("}")
			end
			Seen[V] = nil
		else Put(Str(tostring(V))) end
	end
	Enc(Value, 0)
	return table.concat(Out)
end

--- A ring slot as a plain table for dumps.
function D.EventRow(S)
	return { t = S.T and floor(S.T * 10) / 10, k = S.K, u = S.U, b = S.B, m = S.M, d = S.D }
end

-- Argument checks (everything typed at the console is hostile) -----------------------------------------------------

function D.ParseUnitArg(S)
	S = tostring(S or ""):lower()
	if S == "look" or S == "" then return "look" end
	local N = tonumber(S)
	if Finite(N) and N >= 1 and N <= 1e7 and N == floor(N) then return N end
	return nil, "unit must be an id number or 'look'"
end

function D.ParseNumber(S, Lo, Hi)
	local N = tonumber(S)
	if not Finite(N) then return nil, "needs a number" end
	if N < Lo or N > Hi then return nil, fmt("must be between %g and %g", Lo, Hi) end
	return N
end

D.OrderTypes = { capture = true, defend = true, attack = true, retreat = true, hold = true }

D.Layers = { units = 1, paths = 2, nav = 4, zones = 8, spawn = 16, missiles = 32, plan = 64 }
D.LayerOrder = { "units", "paths", "nav", "zones", "spawn", "missiles", "plan" }

function D.ParseLayers(S)
	S = tostring(S or ""):lower()
	if S == "" or S == "off" or S == "none" or S == "0" then return 0 end
	if S == "all" then return 127 end
	local Mask = 0
	for Name in S:gmatch("[^,%s]+") do
		local Bit = D.Layers[Name]
		if not Bit then return nil, "unknown layer '" .. Name .. "' (units, paths, nav, zones, spawn, missiles, plan, all, off)" end
		if floor(Mask / Bit) % 2 == 0 then Mask = Mask + Bit end
	end
	return Mask
end

function D.HasLayer(Mask, Name) return floor(Mask / D.Layers[Name]) % 2 == 1 end

-- Token-bucket rate limit per caller key, bounded key count.
local Limiter = {}
Limiter.__index = Limiter

function D.NewLimiter(Rate, Burst) return setmetatable({ Rate = Rate, Burst = Burst, Keys = {}, N = 0 }, Limiter) end

function Limiter:Allow(Key, Now)
	local B = self.Keys[Key]
	if not B then
		if self.N >= 256 then self.Keys, self.N = {}, 0 end
		B = { Tokens = self.Burst, At = Now }
		self.Keys[Key], self.N = B, self.N + 1
	end
	B.Tokens = min(self.Burst, B.Tokens + (Now - B.At) * self.Rate)
	B.At = Now
	if B.Tokens < 1 then return false end
	B.Tokens = B.Tokens - 1
	return true
end

-- Overlay codec: one schema for the server packer and the client reader (W/R wrap net.Write*/net.Read*) -------------

D.OverlayCaps = { units = 48, paths = 24, pathpts = 24, nav = 300, edges = 600, zones = 32, spawn = 32, missiles = 24, plan = 32 }
local CAP = D.OverlayCaps

local function WPos(W, P) W.Float(P.x) W.Float(P.y) W.Float(P.z) end
local function RPos(R, Vec) return Vec(R.Float(), R.Float(), R.Float()) end
local function WCol(W, C) W.UInt(C and C[1] or 255, 8) W.UInt(C and C[2] or 255, 8) W.UInt(C and C[3] or 255, 8) end
local function RCol(R) return { R.UInt(8), R.UInt(8), R.UInt(8) } end
local function Lbl(S) return tostring(S or ""):sub(1, 96) end

local function WList(W, List, Cap, Fn)
	local N = min(#List, Cap)
	W.UInt(N, 10)
	for I = 1, N do Fn(List[I]) end
end

--- Frame = { Mask, units = { {Id, Pos, Col, Label, Tgt} }, paths = { {Id, Pts} }, nav = { Nodes = {pos}, Edges = { {A, B, Bad} } },
---   zones = { {Pos, Radius, Col, Label} }, spawn = { {Pos, Ok, Label} }, missiles = { {Pos, Tgt} }, plan = { {Pos, Col, Label} } }
function D.PackOverlay(W, F)
	local Mask = F.Mask or 0
	W.UInt(Mask, 8)
	local Has = function(L) return D.HasLayer(Mask, L) end
	if Has("units") then WList(W, F.units or {}, CAP.units, function(U)
		W.UInt(U.Id or 0, 16) WPos(W, U.Pos) WCol(W, U.Col) W.String(Lbl(U.Label))
		W.Bool(U.Tgt ~= nil) if U.Tgt then WPos(W, U.Tgt) end
	end) end
	if Has("paths") then WList(W, F.paths or {}, CAP.paths, function(P)
		W.UInt(P.Id or 0, 16) WList(W, P.Pts or {}, CAP.pathpts, function(Pt) WPos(W, Pt) end)
	end) end
	if Has("nav") then
		local Nav = F.nav or {}
		local NN = min(#(Nav.Nodes or {}), CAP.nav)
		WList(W, Nav.Nodes or {}, CAP.nav, function(P) WPos(W, P) end)
		local Edges = {}
		for _, E in ipairs(Nav.Edges or {}) do if E[1] <= NN and E[2] <= NN then Edges[#Edges + 1] = E end end
		WList(W, Edges, CAP.edges, function(E) W.UInt(E[1], 10) W.UInt(E[2], 10) W.Bool(E[3] and true or false) end)
	end
	if Has("zones") then WList(W, F.zones or {}, CAP.zones, function(Z) WPos(W, Z.Pos) W.Float(Z.Radius or 0) WCol(W, Z.Col) W.String(Lbl(Z.Label)) end) end
	if Has("spawn") then WList(W, F.spawn or {}, CAP.spawn, function(S) WPos(W, S.Pos) W.Bool(S.Ok and true or false) W.String(Lbl(S.Label)) end) end
	if Has("missiles") then WList(W, F.missiles or {}, CAP.missiles, function(M)
		WPos(W, M.Pos) W.Bool(M.Tgt ~= nil) if M.Tgt then WPos(W, M.Tgt) end
	end) end
	if Has("plan") then WList(W, F.plan or {}, CAP.plan, function(P) WPos(W, P.Pos) WCol(W, P.Col) W.String(Lbl(P.Label)) end) end
end

function D.UnpackOverlay(R, Vec)
	Vec = Vec or function(X, Y, Z) return { x = X, y = Y, z = Z } end
	local F = { Mask = R.UInt(8) }
	local function List(Fn) local Out = {} for I = 1, min(R.UInt(10), 1000) do Out[I] = Fn() end return Out end
	local Has = function(L) return D.HasLayer(F.Mask, L) end
	if Has("units") then F.units = List(function()
		local U = { Id = R.UInt(16), Pos = RPos(R, Vec), Col = RCol(R), Label = R.String() }
		if R.Bool() then U.Tgt = RPos(R, Vec) end
		return U
	end) end
	if Has("paths") then F.paths = List(function() return { Id = R.UInt(16), Pts = List(function() return RPos(R, Vec) end) } end) end
	if Has("nav") then F.nav = { Nodes = List(function() return RPos(R, Vec) end) } F.nav.Edges = List(function() return { R.UInt(10), R.UInt(10), R.Bool() } end) end
	if Has("zones") then F.zones = List(function() return { Pos = RPos(R, Vec), Radius = R.Float(), Col = RCol(R), Label = R.String() } end) end
	if Has("spawn") then F.spawn = List(function() return { Pos = RPos(R, Vec), Ok = R.Bool(), Label = R.String() } end) end
	if Has("missiles") then F.missiles = List(function()
		local M = { Pos = RPos(R, Vec) }
		if R.Bool() then M.Tgt = RPos(R, Vec) end
		return M
	end) end
	if Has("plan") then F.plan = List(function() return { Pos = RPos(R, Vec), Col = RCol(R), Label = R.String() } end) end
	return F
end

-- Invariants: Ctx is a plain snapshot built by sv_debug.lua; State persists between checks --------------------------
-- Ctx = { Now, Units = { {Id, Alive, Ents, ValidEnts, Order, HasPath, PathPending} }, Bases = { {Name, Points} },
--         Orphans = n, SlowTasks = { name = count }, Sizes = { name = n } }

D.NoPathSeconds, D.SlowRepeat, D.GrowthSamples, D.GrowthFloor = 20, 3, 6, 64

function D.CheckInvariants(Ctx, State)
	local Out, Now = {}, Ctx.Now or 0
	State.NoPath = State.NoPath or {}
	State.Hist = State.Hist or {}
	local Seen = {}
	for _, U in ipairs(Ctx.Units or {}) do
		if U.Alive and (U.ValidEnts or 0) == 0 then
			Out[#Out + 1] = { Key = "noents:" .. U.Id, Unit = U.Id, Msg = fmt("unit %d is alive but has no valid entities (%d listed)", U.Id, U.Ents or 0),
				Cause = "its contraption was removed (cleanup, admin, map entity) without Unit:Die; the pump should notice within 0.5 s" }
		end
		if U.Alive and U.Order and not U.HasPath then
			Seen[U.Id] = true
			local Since = State.NoPath[U.Id] or Now
			State.NoPath[U.Id] = Since
			if Now - Since >= D.NoPathSeconds then
				Out[#Out + 1] = { Key = "nopath:" .. U.Id, Unit = U.Id, Msg = fmt("unit %d has had a '%s' order but no path for %d s", U.Id, tostring(U.Order), Now - Since),
					Cause = U.PathPending and "its nav request is stuck in the queue (nav_paths task starved or a callback lost)" or "Repath never ran (no position yet?) or the nav graph is empty" }
			end
		end
	end
	for Id in pairs(State.NoPath) do if not Seen[Id] then State.NoPath[Id] = nil end end
	for _, B in ipairs(Ctx.Bases or {}) do
		if Finite(B.Points) and B.Points < 0 then
			Out[#Out + 1] = { Key = "money:" .. tostring(B.Name), Msg = fmt("base %s has negative money (%.0f)", tostring(B.Name), B.Points),
				Cause = "a purchase was charged twice or a refund path subtracted; check purchase/recycle events for this base" }
		end
	end
	if (Ctx.Orphans or 0) > 0 then
		Out[#Out + 1] = { Key = "orphans", Msg = fmt("%d PB NPCs are not in any live squad", Ctx.Orphans),
			Cause = "a squad was dropped without removing its members (base removed, Lua refresh, OnMemberGone not called)" }
	end
	for Name, N in pairs(Ctx.SlowTasks or {}) do
		if N >= D.SlowRepeat then
			Out[#Out + 1] = { Key = "slow:" .. Name, Msg = fmt("'%s' was the heaviest part of %d slow PB ticks", Name, N),
				Cause = "that task/job does unbounded work per call; it should yield via PB.Sched.Yield or split its work" }
		end
	end
	for Name, Size in pairs(Ctx.Sizes or {}) do
		local H = State.Hist[Name] or {}
		State.Hist[Name] = H
		H[#H + 1] = Size
		if #H > D.GrowthSamples then table.remove(H, 1) end
		local Rising = #H == D.GrowthSamples and Size > D.GrowthFloor
		for I = 2, #H do if H[I] <= H[I - 1] then Rising = false break end end
		if Rising then
			Out[#Out + 1] = { Key = "grow:" .. Name, Msg = fmt("table %s grew on every one of the last %d checks (now %d)", Name, #H, Size),
				Cause = "entries are added but never removed (missing cleanup on death/removal, or a cache without a cap)" }
		end
	end
	return Out
end

-- Plain-sentence diagnostics. U is a live unit table (fields may be missing after merges); Ctx = { Speed, NavQueue,
-- HasGun, NoAmmo, SafeZone }. Every branch returns one sentence a player can act on.

local function Ago(Now, T) return fmt("%.0f s", max(0, Now - (T or Now))) end

function D.WhyNotMoving(U, Now, Ctx)
	Ctx = Ctx or {}
	if not U.Alive then return "It is dead." end
	if not U.Activated then return "It is still activating after its paste (" .. Ago(Now, U.Spawned) .. " ago)." end
	if U.Entry and PB.Vehicles and PB.Vehicles.Immobile and PB.Vehicles.Immobile(U.Entry) then return "Its dupe failed the drive self-test on this map, so it is not expected to drive." end
	local O = U.Order
	if not O then return "It has no order: its commander has not assigned it yet (plans every 4 s; see pb_debug_base)." end
	if U.PathPending then return fmt("It is waiting for a route from the nav queue (%d requests queued).", Ctx.NavQueue or 0) end
	if not U.Path then return "It has a '" .. tostring(O.Type) .. "' order but no route yet." end
	if (U.RecoverUntil or 0) > Now then return fmt("It got stuck and is running the unstuck manoeuvre (attempt %d).", U.StuckCount or 0) end
	if (U.HaltUntil or 0) > Now then return "It stopped for a moment to take an accurate shot." end
	if (U.YieldUntil or 0) > Now then return "It is giving way to another PB vehicle (lower id has right of way)." end
	if U.Arrived or U.InHold then return "It reached its '" .. tostring(O.Type) .. "' goal and is holding there." end
	local Speed = Ctx.Speed or 0
	if not U.WantsMove then
		if U.Turning then return "It is turning in place toward its next waypoint." end
		if U.Target and U.Traits and (U.Traits.Standoff or 0) > 0 then return "It is holding at stand-off range to shoot its target." end
		return "It is not applying throttle (holding position for its current order)."
	end
	if Speed < 2 then
		return fmt("It is applying throttle but not moving (%.0f s stuck): likely wedged, immobilised by damage, or its engine/gearbox is dead.", U.StuckTime or 0)
	end
	return fmt("It is moving at %.0f km/h toward waypoint %d of %d ('%s' order).", Speed, U.PathIdx or 0, #U.Path, tostring(O.Type))
end

function D.WhyNotShooting(U, Now, Ctx)
	Ctx = Ctx or {}
	if not U.Alive then return "It is dead." end
	if not U.Activated then return "It is still activating after its paste." end
	if U.InSafe and Ctx.SafeZone then return "It is inside its own base safe zone, where PB vehicles never fire." end
	if (U.GunsOffUntil or 0) > Now then return fmt("Its guns are paused for %.0f s after an ACF gun error (fault %d).", U.GunsOffUntil - Now, U.GunFaults or 0) end
	if Ctx.HasGun == false then return "It has no working main gun (destroyed, or the dupe has none)." end
	if Ctx.NoAmmo then return "Its main gun is out of ammunition." end
	local T = U.Target
	if not T then return "It has no target: nothing hostile is in engage range (players are friendly until they attack it)." end
	if not T.Visible then return "Its target is out of line of sight (last seen " .. Ago(Now, T.LastSeen) .. " ago)." end
	if not U.AimValid then return "It sees its target but the turret is still traversing onto it." end
	return "It is engaging its target."
end

-- Pure helpers for the menu protocol and the player-facing side: input validation, rate limiting, placement scoring,
-- plain-language error text, problem diagnosis, auto-difficulty and kill-feed merging.
-- No engine calls here (only Lua), so every function is covered by dev/tests/run_tests.lua. sv_net.lua and sv_war.lua
-- do the GMod work and call into this file; nothing a client sends is used before it passes through here.

PB = PB or {}
PB.NetCheck = PB.NetCheck or {}
local NC = PB.NetCheck

local type, floor, min, max, huge = type, math.floor, math.min, math.max, math.huge
local byte, sub, lower, find, gsub, format = string.byte, string.sub, string.lower, string.find, string.gsub, string.format

NC.MaxBases = 8               -- palette size of pb_base; also the cap on armies per map
NC.MaxCmdBytes = 8192         -- compressed command payload
NC.MaxCmdBits = (8192 + 64) * 8
NC.MaxJsonBytes = 32768       -- decompressed command payload
NC.MaxEntIndex = 8192

-- Scalars -----------------------------------------------------------------------------------------------------

function NC.Finite(n) return type(n) == "number" and n == n and n > -huge and n < huge end

--- A finite number clamped to Lo..Hi, or Def (default nil) when the value is not a finite number.
function NC.Num(v, lo, hi, def)
	if not NC.Finite(v) then return def end
	return min(max(v, lo), hi)
end

function NC.Int(v, lo, hi, def)
	if not NC.Finite(v) then return def end
	return floor(min(max(v, lo), hi) + 0.5)
end

--- A printable string of at most Max bytes (control characters removed, UTF-8 never cut mid-character), or nil.
function NC.Str(v, maximum)
	if type(v) ~= "string" then return nil end
	local s = gsub(v, "[%c\127]", "")
	s = gsub(s, "^%s+", "")
	s = gsub(s, "%s+$", "")
	if #s > maximum then
		s = sub(s, 1, maximum)
		for back = 0, 3 do -- drop an incomplete trailing multi-byte sequence
			local p = #s - back
			if p < 1 then break end
			local b = byte(s, p)
			if b >= 0xC0 then
				local need = b >= 0xF0 and 4 or (b >= 0xE0 and 3 or 2)
				if #s - p + 1 < need then s = sub(s, 1, p - 1) end
				break
			elseif b < 0x80 then break end
		end
	end
	return s
end

--- A usable entity index (1..MaxEntIndex) from untrusted input, or nil.
function NC.EntIndex(v)
	if not NC.Finite(v) or v ~= floor(v) or v < 1 or v > NC.MaxEntIndex then return nil end
	return v
end

--- True when a decoded table is small enough to trust with: depth, node count and string length bounded.
function NC.Bounded(t, maxDepth, maxNodes, maxStr)
	local nodes = 0
	local function Walk(v, depth)
		nodes = nodes + 1
		if nodes > maxNodes then return false end
		local ty = type(v)
		if ty == "string" then return #v <= (maxStr or 512) end
		if ty == "number" then return v == v end
		if ty == "boolean" then return true end
		if ty ~= "table" or depth >= maxDepth then return false end
		for k, x in pairs(v) do
			local kt = type(k)
			if kt ~= "string" and kt ~= "number" then return false end
			if kt == "string" and #k > 64 then return false end
			if not Walk(x, depth + 1) then return false end
		end
		return true
	end
	return Walk(t, 0)
end

-- Rate limiting -----------------------------------------------------------------------------------------------

local Gate = {}
Gate.__index = Gate

--- Token bucket per key plus a per-command cooldown. PerSec/Burst bound the whole command stream of one player.
function NC.NewGate(perSec, burst)
	return setmetatable({ Rate = perSec, Burst = burst, B = {}, Last = {} }, Gate)
end

function Gate:Allow(key, cmd, cost, cooldown, now)
	local e = self.B[key]
	if not e then e = { Tokens = self.Burst, T = now } self.B[key] = e end
	e.Tokens = min(self.Burst, e.Tokens + max(0, now - e.T) * self.Rate)
	e.T = now
	if e.Tokens < cost then return false, "rate" end
	local l = self.Last[key]
	if not l then l = {} self.Last[key] = l end
	if cooldown and cooldown > 0 then
		local prev = l[cmd]
		if prev and now >= prev and now - prev < cooldown then return false, "cooldown", cooldown - (now - prev) end
		l[cmd] = now
	end
	e.Tokens = e.Tokens - cost
	return true
end

function Gate:Forget(key) self.B[key], self.Last[key] = nil, nil end

--- Every client command: who may send it, what it costs, how often. sv_net.lua refuses anything not listed here
--- (dev/tests/run_tests.lua checks that every Commands.<name> in sv_net.lua has a row).
--  Public = any player; Tier = "destructive" (PB.Allowed: admin regardless of pb_menu_admin_only); otherwise edit
--  (PB.CanEdit). Cost = tokens; Cool = seconds between two uses by one player.
NC.CmdSpec = {
	sub = { Public = true, Cost = 1 }, base_join = { Public = true, Cost = 2, Cool = 0.5 },
	base_spawn = { Cost = 3, Cool = 1 }, base_update = { Cost = 2 }, base_remove = { Tier = "destructive", Cost = 3, Cool = 0.5 },
	base_clear_units = { Tier = "destructive", Cost = 3, Cool = 1 }, base_goto = { Cost = 2, Cool = 1 },
	war_start = { Cost = 8, Cool = 4 }, war_end = { Tier = "destructive", Cost = 6, Cool = 4 }, fix = { Cost = 5, Cool = 2 },
	veh_reseed = { Tier = "destructive", Cost = 6, Cool = 10 }, veh_files = { Cost = 4, Cool = 2 }, veh_add = { Cost = 4, Cool = 1 },
	veh_update = { Cost = 2 }, veh_remove = { Tier = "destructive", Cost = 2, Cool = 0.5 }, veh_test = { Cost = 8, Cool = 5 },
	zone_add = { Cost = 3, Cool = 0.5 }, zone_remove = { Tier = "destructive", Cost = 2, Cool = 0.3 }, zone_update = { Cost = 2 },
	zone_regen = { Tier = "destructive", Cost = 6, Cool = 5 }, zone_clear_auto = { Tier = "destructive", Cost = 4, Cool = 2 },
	nav_rebuild = { Tier = "destructive", Cost = 8, Cool = 10 }, cvar = { Cost = 2 }, save = { Cost = 3, Cool = 2 },
}

-- Config and cvar sanitising ------------------------------------------------------------------------------------

--- Whitelist and clamp a base configuration sent by a client. Unknown keys are dropped; the base ID is never accepted.
function NC.CleanConfig(cfg, isInfantryKind)
	if type(cfg) ~= "table" then return nil end
	local out = {}
	local name = NC.Str(cfg.Name, 32)
	if name and name ~= "" then out.Name = name end
	if type(cfg.Color) == "table" then
		local c = cfg.Color
		out.Color = {
			x = NC.Num(c.x or c[1], 0, 1, 1), y = NC.Num(c.y or c[2], 0, 1, 1), z = NC.Num(c.z or c[3], 0, 1, 1),
		}
	end
	local lValue = PB.BaseLimits
	out.Alliance = NC.Int(cfg.Alliance, lValue.Alliance[1], lValue.Alliance[2])
	out.Difficulty = NC.Int(cfg.Difficulty, lValue.Difficulty[1], lValue.Difficulty[2])
	out.MaxUnits = NC.Int(cfg.MaxUnits, lValue.MaxUnits[1], lValue.MaxUnits[2])
	out.Exclusion = NC.Num(cfg.Exclusion, lValue.Exclusion[1], lValue.Exclusion[2])
	out.Income = NC.Num(cfg.Income, lValue.Income[1], lValue.Income[2])
	if type(cfg.Active) == "boolean" then out.Active = cfg.Active end
	if type(cfg.Persistent) == "boolean" then out.Persistent = cfg.Persistent end
	if type(cfg.AutoDiff) == "boolean" then out.AutoDiff = cfg.AutoDiff end
	if type(cfg.Infantry) == "string" and (cfg.Infantry == "" or (isInfantryKind and isInfantryKind(cfg.Infantry))) then out.Infantry = cfg.Infantry end
	if type(cfg.Roster) == "table" then
		local r = {}
		for i = 1, min(#cfg.Roster, 64) do
			local raw = cfg.Roster[i]
			local id = type(raw) == "string" and #raw <= 160 and NC.Str(raw, 160)
			if id and id ~= "" then r[#r + 1] = id end
		end
		out.Roster = r
	end
	return out
end

--- Strings the nav_source convar may take; every other string convar is refused.
NC.StringCvars = { nav_source = { auto = true, navmesh = true, ain = true, grid = true } }

--- Who may change setting Name from the menu: war rules follow "edit" (everyone when pb_menu_admin_only is 0);
--- performance, debug and maintenance settings, and the admin switch itself, always need an admin ("destructive").
local ADMIN_GROUP = { perf = true, debug = true, maintenance = true }
function NC.CvarTier(name)
	local info = PB.CVInfo and PB.CVInfo[name]
	if name == "menu_admin_only" or not info or ADMIN_GROUP[info.Group] then return "destructive" end
	return "edit"
end

--- Path when it names a .txt file inside one of Roots (data folders PB lists dupes from), else nil: no "..", drive,
--- backslash or absolute path, so a client can never point PB at another addon's data.
function NC.DupePath(path, roots)
	path = NC.Str(path, 200)
	if not path or string.find(path, "..", 1, true) or string.find(path, "[:" .. string.char(92) .. "]") or string.sub(path, 1, 1) == "/"
		or string.lower(string.sub(path, -4)) ~= ".txt" then return nil end
	for _, root in ipairs(roots) do
		if string.sub(path, 1, #root + 1) == root .. "/" then return path end
	end
	return nil
end

--- The value to hand to RunConsoleCommand for pb_<Name>, or nil when the input is not acceptable.
--- Cv needs :GetDefault() (string) and optional :GetMin() / :GetMax().
function NC.CvarValue(name, cv, raw)
	if type(name) ~= "string" or not cv then return nil end
	local allowed = NC.StringCvars[name]
	if allowed then
		if type(raw) == "string" and allowed[raw] then return raw end
		return nil
	end
	if raw == true then raw = 1 elseif raw == false then raw = 0 end
	if type(raw) == "string" then raw = tonumber(raw) end
	if not NC.Finite(raw) then return nil end
	local lo, hi = cv.GetMin and cv:GetMin(), cv.GetMax and cv:GetMax()
	if lo then raw = max(raw, lo) end
	if hi then raw = min(raw, hi) end
	return format("%.4g", raw)
end

-- Placement -----------------------------------------------------------------------------------------------------

--- N points evenly around Center, starting at YawDeg, at Radius: where each army would ideally stand.
function NC.WantPoints(cx, cy, yawDeg, n, radius)
	local out = {}
	for i = 0, n - 1 do
		local a = math.rad(yawDeg + i * 360 / n)
		out[#out + 1] = { x = cx + math.cos(a) * radius, y = cy + math.sin(a) * radius }
	end
	return out
end

--- Distance wanted between two opposing bases, from the size of the playable area (units): most of it (owner: wars
--- are map-wide; capped at 8000 u, a war on a 30 000 u city stayed in one district). Small maps keep 3500..85 %.
function NC.WarSeparation(extent)
	return min(max(extent * 0.75, 3500), max(extent * 0.85, 400))
end

--- The way left from Pos along Path (waypoints from Idx on) to Goal, flat (x, y only); the straight line with no route.
function NC.RouteLeft(pos, path, idx, goal)
	local sum, x, y = 0, pos.x, pos.y
	for i = idx or 1, path and #path or 0 do
		local w = path[i]
		sum, x, y = sum + math.sqrt((w.x - x) ^ 2 + (w.y - y) ^ 2), w.x, w.y
	end
	return sum + math.sqrt((goal.x - x) ^ 2 + (goal.y - y) ^ 2)
end

--- What Start a battle does: "new" places the armies, "running" turns the war already there into the battle, nil is
--- no battle (not asked for, or a side is being added). Need: armies still to place.
function NC.BattleStart(battle, add, need)
	if not battle or add then return nil end
	return need == 0 and "running" or "new"
end

--- The least gap PickSpots keeps between two bases that should stand Sep apart: over half of it, at least 1200 u, and
--- less on a map too small for that (both bases must still fit).
function NC.MinBaseGap(sep) return max(sep * 0.55, min(1200, sep * 0.8)) end

-- War size follows map size: the playable extent (NC.Extent of the navigation's open ground, measured
-- once navigation is ready: sv_war_place.lua War.MeasureMap) becomes the factor every cap is multiplied by (the
-- governor's vehicle, soldier and squad caps; the zone count has its own curve in sv_zones.lua). A map of SCALE_REF
-- units fights the war the settings describe; pb_map_scale 0 switches the factor off.
NC.SCALE_REF, NC.SCALE_MIN, NC.SCALE_MAX = 10000, 0.25, 3
NC.VEHICLE_MIN_EXTENT = 2500 -- below this there is no room to drive: the war is fought by infantry
function NC.WarScale(extent)
	if not NC.Finite(extent) or extent <= 0 then return 1 end
	return min(max(extent / NC.SCALE_REF, NC.SCALE_MIN), NC.SCALE_MAX)
end
--- Whether a map of this extent has room for vehicles (an unmeasured map: yes).
function NC.WarVehicles(extent) return not NC.Finite(extent) or extent <= 0 or extent >= NC.VEHICLE_MIN_EXTENT end
--- Cap N under Scale, rounded, never under Floor (default 1); a cap of 0 stays 0.
function NC.Scaled(n, scale, floor)
	if n <= 0 then return 0 end
	return max(floor or 1, math.floor(n * scale + 0.5))
end

--- Middle of the area covered by Cands (array of tables with x,y): where a new war is centred.
function NC.WarCenter(cands)
	local x0, x1, y0, y1 = huge, -huge, huge, -huge
	for i = 1, #cands do
		local c = cands[i]
		if c.x < x0 then x0 = c.x end
		if c.x > x1 then x1 = c.x end
		if c.y < y0 then y0 = c.y end
		if c.y > y1 then y1 = c.y end
	end
	if x1 < x0 then return 0, 0 end
	return (x0 + x1) / 2, (y0 + y1) / 2
end

--- The axis through (Cx, Cy) a two-army war stands on, in degrees (0..165; the armies go to both ends, Half from the
--- centre). Each axis scores how far its ends lie from real ground (Cands) plus how unequal the two bases' distances
--- from the centre would be; one of the near-best is picked with Rnd(n) -> 1..n (math.random by default), so wars vary.
function NC.WarAxis(cands, cx, cy, half, rnd)
	local scores, best = {}, huge
	for k = 0, 11 do
		local a = math.rad(k * 15)
		local dx, dy = math.cos(a) * half, math.sin(a) * half
		local e1, e2, r1, r2 = huge, huge, 0, 0
		for i = 1, #cands do
			local c = cands[i]
			local d1 = (c.x - cx - dx) ^ 2 + (c.y - cy - dy) ^ 2
			local d2 = (c.x - cx + dx) ^ 2 + (c.y - cy + dy) ^ 2
			if d1 < e1 then e1, r1 = d1, (c.x - cx) ^ 2 + (c.y - cy) ^ 2 end
			if d2 < e2 then e2, r2 = d2, (c.x - cx) ^ 2 + (c.y - cy) ^ 2 end
		end
		local s = math.sqrt(e1) + math.sqrt(e2) + math.abs(math.sqrt(r1) - math.sqrt(r2))
		scores[k + 1] = s
		if s < best then best = s end
	end
	local good = {}
	for k = 1, 12 do
		if scores[k] <= best + max(600, best * 0.25) then good[#good + 1] = (k - 1) * 15 end
	end
	return good[(rnd or math.random)(#good)] or 0
end

--- Safe-zone radius for bases that end up Dist apart: the default, shrunk on small maps so zones still fit between
--- (0.3 of the gap, at least 600 u), and under half the gap on a tiny one: there a 600 u radius covered the whole map,
--- so no zone fitted and nobody ever stood outside their own base to be shot at.
function NC.ExclusionFor(dist, default)
	return min(default, max(min(600, dist * 0.4), dist * 0.3))
end

--- How a squad follows PB's path. Returns the distance at which a waypoint counts as passed and the distance to the
--- target under which no path is asked. FootOnly (a map linked with a soldier's box, Nav.FootOnly): node by node and
--- from close by, since a straight line there leaves the deck or meets a wall; otherwise long strides of Leg.
function NC.PathStep(footOnly, leg)
	if footOnly then return 210, 420 end
	return 350, 2 * leg
end

--- The waypoint of Path a squad at Pos heads for, from I: past those within Done (flat), then the farthest of the next
--- Look on its floor (within WAYPOINT_DZ) that Clear(pos, waypoint) can walk to straight, else I. Lost: not even I is
--- in reach, so the squad should ask for a new path from where it stands.
NC.WAYPOINT_DZ = 48
function NC.WaypointPick(path, i, pos, done, look, clear)
	local n, done2 = #path, done * done
	while i < n and (path[i].x - pos.x) ^ 2 + (path[i].y - pos.y) ^ 2 < done2 do i = i + 1 end
	for j = math.min(n, i + look), i + 1, -1 do
		if math.abs(path[j].z - pos.z) < NC.WAYPOINT_DZ and clear(pos, path[j]) then return j, false end
	end
	return i, not clear(pos, path[i])
end

--- A squad is stuck when it has held an order STUCK_AFTER s without getting STUCK_MOVE u away from where it was: the engine's
--- walk stops at a wedge and nothing else notices. Rec is {Pos = {x, y}, T}; returns stuck, and the record to keep (moving
--- restarts the clock). Pos: the squad's centre now.
NC.STUCK_AFTER, NC.STUCK_MOVE = 30, 150
function NC.Stuck(rec, pos, now)
	if not rec then return false, { Pos = pos, T = now } end
	local dx, dy = pos.x - rec.Pos.x, pos.y - rec.Pos.y
	if dx * dx + dy * dy >= NC.STUCK_MOVE * NC.STUCK_MOVE then return false, { Pos = pos, T = now } end
	return now - rec.T >= NC.STUCK_AFTER, rec
end

--- Where a squad of Size forms: around the first of Centers, on the first of Rings (radii), where Fit(x, y, z) gives
--- at least one standing spot (a position, or nil). Returns those spots, none when nowhere fits.
function NC.SquadSpots(centers, size, rings, fit)
	local spots = {}
	for _, c in ipairs(centers) do
		for _, ring in ipairs(rings) do
			for i = 1, size do
				local a = i * 2 * math.pi / size
				local p = fit(c.x + math.cos(a) * ring, c.y + math.sin(a) * ring, c.z)
				if p then spots[#spots + 1] = p end
			end
			if #spots > 0 then return spots end
		end
	end
	return spots
end

--- Whether crush damage to a soldier is dropped: it comes from a PB vehicle (ByVehicle) of a side his is not at war
--- with (not Hostile).
function NC.FriendlyCrush(crush, byVehicle, hostile)
	return crush == true and byVehicle == true and not hostile
end

--- Whether a warhead landing on Target is safe to launch: neither Shooter nor any of Friends (positions) within Radius.
function NC.BlastClear(target, shooter, friends, radius)
	local r2 = radius * radius
	local function Near(p)
		local dx, dy, dz = p.x - target.x, p.y - target.y, p.z - target.z
		return dx * dx + dy * dy + dz * dz < r2
	end
	if Near(shooter) then return false end
	for i = 1, #friends do if Near(friends[i]) then return false end end
	return true
end

--- The down-probe for a leg point's ground: its top and bottom. LegZ: the leg's height on the line to the goal;
--- CeilingZ: what is over the leg at chest height, nil for nothing within reach (or the chest point is in the ground:
--- a slope).
function NC.LegProbe(legZ, ceilingZ, reach)
	return ceilingZ and ceilingZ - 4 or legZ + (reach or 200), legZ - 400
end

--- Zone sizes that fit between bases Longest apart whose safe radius is Exclusion. Returns the capture radius (Radius,
--- no more than 0.35 of the gap), the margin a zone keeps outside a safe radius (half of what is left before the
--- midpoint, so the midpoint always qualifies) and the least distance between a zone and any base or other zone.
function NC.ZoneFit(radius, longest, exclusion)
	local r = min(radius, max(100, longest * 0.35))
	local pad = min(r, max(0, longest * 0.5 - exclusion) * 0.5)
	return r, pad, min(max(r * 2.4, 1400), longest * 0.45)
end

--- Longest side of the area covered by Cands (array of tables with x,y).
function NC.Extent(cands)
	local x0, x1, y0, y1 = huge, -huge, huge, -huge
	for i = 1, #cands do
		local c = cands[i]
		if c.x < x0 then x0 = c.x end
		if c.x > x1 then x1 = c.x end
		if c.y < y0 then y0 = c.y end
		if c.y > y1 then y1 = c.y end
	end
	if x1 < x0 then return 0 end
	return max(x1 - x0, y1 - y0)
end

--- Choose one candidate for each wanted point: the nearest one that keeps MinSep from everything already placed,
--- shares a connected component with the first pick, and passes Opts.Valid(index) (ground/clearance checks).
--- Opts: Comp (array parallel to Cands), Existing (array of {x,y}), MinSep, Valid, MaxChecks.
--- Returns an array of candidate indices (shorter than Want when the map has no room) and whether MinSep had to relax.
function NC.PickSpots(cands, want, opts)
	opts = opts or {}
	local picked, anchors, relaxed = {}, {}, false
	for _, e in ipairs(opts.Existing or {}) do anchors[#anchors + 1] = e end
	local comp, valid, maxChecks = opts.Comp, opts.Valid, opts.MaxChecks or 60
	local minSep = opts.MinSep or 0
	local taken, wantComp = {}, nil

	for _, w in ipairs(want) do
		local order = {}
		for i = 1, #cands do
			if not taken[i] and (not wantComp or not comp or comp[i] == wantComp) then
				local c = cands[i]
				order[#order + 1] = { i, (c.x - w.x) ^ 2 + (c.y - w.y) ^ 2 }
			end
		end
		table.sort(order, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)

		local found
		for pass = 1, 2 do
			local sep = pass == 1 and minSep or minSep * 0.5
			local checks = 0
			for k = 1, #order do
				local i = order[k][1]
				local c = cands[i]
				local ok = true
				for a = 1, #anchors do
					local an = anchors[a]
					if (c.x - an.x) ^ 2 + (c.y - an.y) ^ 2 < sep * sep then ok = false break end
				end
				if ok then
					checks = checks + 1
					if checks > maxChecks then break end
					if not valid or valid(i) then found = i break end
				end
			end
			if found then if pass == 2 then relaxed = true end break end
		end
		if not found then break end
		picked[#picked + 1] = found
		taken[found] = true
		anchors[#anchors + 1] = cands[found]
		if comp then wantComp = comp[found] end
	end
	return picked, relaxed
end

-- A base's yard: where its vehicles spawn and make their first moves. Two rings of 8 samples around the base.
NC.YARD_R, NC.YARD_DROP = { 350, 700 }, 250
--- True when the ground around (Gx, Gy, Gz) is dry everywhere and, on the inner ring, nowhere more than YARD_DROP
--- below the base (a cliff edge). Probe(x, y, z) returns ground z (nil: no ground within reach), wet, wall; a wall
--- sample is neutral. A failure also returns why ("wet" or "drop").
function NC.YardOk(gx, gy, gz, probe)
	for ring = 1, #NC.YARD_R do
		local r = NC.YARD_R[ring]
		for k = 0, 7 do
			local a = k * math.pi / 4
			local z, wet, wall = probe(gx + math.cos(a) * r, gy + math.sin(a) * r, gz)
			if not wall then
				if wet then return false, "wet" end
				if ring == 1 and (z == nil or gz - z > NC.YARD_DROP) then return false, "drop" end
			end
		end
	end
	return true
end

-- A base footprint's ground: flat to the first GROUND_NZ, steeper steps only when a map has nothing flatter (a mountain
-- map's grid accepts normal z > 0.75; vehicles spawn on 0.8).
NC.GROUND_NZ = { 0.9, 0.8 }
--- Why a footprint's down trace and checks fail at slope MinNz: nil (usable), "miss", "steep", "wet" or "hull".
function NC.GroundWhy(hit, sky, startSolid, nz, wet, hullBlocked, minNz)
	if not hit or sky or startSolid then return "miss" end
	if nz < minNz then return "steep" end
	if wet then return "wet" end
	if hullBlocked then return "hull" end
end

--- How far a footprint clearance hull of half width Half must sit over a ground point with normal z Nz so its corners
--- clear the slope: 4 u on flat ground.
function NC.HullLift(nz, half)
	nz = math.max(nz, 0.1)
	return 4 + half * 1.4143 * math.sqrt(math.max(0, 1 - nz * nz)) / nz
end

-- Auto difficulty ---------------------------------------------------------------------------------------------------

--- How far ahead a side is, -1 (losing badly) .. 1 (crushing): kill balance and its share of the zones against an even split.
function NC.Lead(kills, lost, held, totalZones, sides)
	local fights = kills + lost
	local kd = (kills - lost) / max(fights, 10)
	local zd = 0
	if totalZones > 0 and sides > 0 then zd = (held / totalZones - 1 / sides) * 2 end
	return min(max(0.5 * kd + 0.5 * zd, -1), 1)
end

--- Income multiplier from a side's Lead (NC.Lead): well behind (under -0.2) it surges, up to x1.75 at -0.8; far ahead
--- (over 0.4) it pays overextension upkeep, down to x0.85 at 1. Strength (pb_comeback, 0..1) scales both; 0 is off.
function NC.Comeback(lead, strength)
	strength = tonumber(strength) or 1
	if type(lead) ~= "number" or lead ~= lead or strength <= 0 then return 1 end
	if lead < -0.2 then return 1 + strength * 0.75 * min(1, (-lead - 0.2) / 0.6) end
	if lead > 0.4 then return 1 - strength * 0.15 * min(1, (lead - 0.4) / 0.6) end
	return 1
end

--- The next hot zone (sv_war.lua): an index into Zones (points with x, y), never Prev and never a zone that is the
--- nearest to one of Bases (its home zone) while another is left. Rand(n) returns 1..n. Nil when there are no zones.
function NC.PickHot(zones, bases, prev, rand)
	local home, cands = {}, {}
	for _, b in ipairs(bases) do
		local best, bd = nil, huge
		for i, z in ipairs(zones) do
			local d = (z.x - b.x) ^ 2 + (z.y - b.y) ^ 2
			if d < bd then best, bd = i, d end
		end
		if best then home[best] = true end
	end
	for i in ipairs(zones) do if i ~= prev and not home[i] then cands[#cands + 1] = i end end
	if #cands == 0 then for i in ipairs(zones) do if i ~= prev then cands[#cands + 1] = i end end end
	if #cands == 0 and #zones > 0 then cands[1] = 1 end
	return cands[1] and cands[rand(#cands)] or nil
end

--- Keeps a war close: a side that stays far ahead gets a notch easier, one that stays far behind a notch harder.
--- State is the per-base table the caller keeps (Up, Dn, Changed). Needs two readings in a row and a cooldown, so it
--- cannot oscillate; difficulty stays within 2 (Regular) .. 4 (Ace).
function NC.AdaptDifficulty(state, cur, lead, now)
	state.Up, state.Dn = state.Up or 0, state.Dn or 0
	if lead > 0.35 then state.Up, state.Dn = state.Up + 1, 0
	elseif lead < -0.35 then state.Dn, state.Up = state.Dn + 1, 0
	else state.Up, state.Dn = 0, 0 end
	if state.Changed and now - state.Changed < 90 then return cur end
	local new = cur
	if state.Up >= 2 then new = max(cur - 1, 2)
	elseif state.Dn >= 2 then new = min(cur + 1, 4) end
	if new ~= cur then state.Changed, state.Up, state.Dn = now, 0, 0 end
	return new
end

-- Plain-language text -----------------------------------------------------------------------------------------------

local ErrorText = {
	{ "no baseplate", "A vehicle's driving controller is not attached to its baseplate, so that vehicle cannot move. PB skipped it." },
	{ "no acf all-in-one controller", "That dupe has no ACF All-In-One controller, so PB cannot drive it. Pick a dupe that has one." },
	{ "no controller", "A vehicle was built but has no ACF All-In-One controller, so PB cannot drive it." },
	{ "file not found", "That file is no longer on the server." },
	{ "bad path", "That file path is not allowed." },
	{ "cannot read", "PB could not read that dupe file." },
	{ "decode failed", "PB could not read that dupe: it may be damaged or saved by an old Advanced Duplicator version." },
	{ "unsupported advdupe2 revision", "That dupe was saved by an old Advanced Duplicator version. Re-save it with the current one." },
	{ "not an advdupe2 file", "That is not an Advanced Duplicator 2 file." },
	{ "no spawn", "There was no clear ground to build on. Move the base to open ground." },
	{ "nav not ready", "The map is still being prepared for driving. Try again in a few seconds." },
}

--- Turn a raw server error into a sentence a player can act on. Unknown errors are passed through, shortened.
function NC.Humanize(err)
	if err == nil then return "" end
	local s = type(err) == "string" and err or tostring(err)
	local l = lower(s)
	for _, row in ipairs(ErrorText) do
		if find(l, row[1], 1, true) then return row[2] end
	end
	s = NC.Str(s, 160) or ""
	return "Something went wrong: " .. s
end

local ORDER_VERB = { capture = "Capturing", defend = "Defending", attack = "Attacking", retreat = "Retreating", hold = "Holding", assault = "Assaulting", flank = "Flanking", escort = "Escorting", escort_player = "Escorting a player" }

--- Short label of what a unit is doing right now ("Capturing Bravo").
function NC.OrderText(kind, zoneName)
	if type(kind) ~= "string" or kind == "" then return "Idle" end
	local verb = ORDER_VERB[kind]
	if not verb then
		local w = NC.Str(kind, 12) or ""
		verb = w == "" and "Moving" or (string.upper(sub(w, 1, 1)) .. sub(w, 2))
	end
	if type(zoneName) == "string" and zoneName ~= "" and kind ~= "retreat" and kind ~= "hold" then
		return verb .. " " .. (NC.Str(zoneName, 16) or "")
	end
	return verb
end

-- Problems with a fix button ------------------------------------------------------------------------------------------

local SWEP_LINK = "https://github.com/ACF-Team/ACF-3-SWEPs"
local ACF_LINK = "https://github.com/ACF-Team/ACF-3"

--- What a player with no side is told about being shot at, true for the settings: everyone is a target
--- (pb_players_hostile), or only an attacker and, with pb_armed_hostile (the default), their armed ACF vehicle.
function NC.NeutralStance(playersHostile, armedHostile)
	if playersHostile then return "Every army treats everyone without a side as an enemy." end
	if armedHostile then return "Nobody shoots you on foot unless you attack; an armed ACF vehicle of yours is a target until you join a side." end
	return "Nobody shoots you unless you attack."
end
--- NC.NeutralStance for this server's settings.
function NC.Stance() return NC.NeutralStance(PB.CV.PlayersHostile:GetBool(), PB.CV.ArmedHostile:GetBool()) end

--- The methods of ACF-3's All-In-One controller (acf_controller) that PB drives every vehicle with. NC.ControllerLacks
--- names the first one a controller's entity table does not have, or nil (also for no table: no controller at all is
--- another problem row). An ACF-3 of another version would otherwise fail on every vehicle, every tick. Not listed:
--- CONTROLLER_OPTIONAL, which a vehicle fights without (Unit:AIO backs off a call that fails).
NC.CONTROLLER_METHODS = { "ProcessDrivetrain", "ProcessDrivetrainLowFreq", "ProcessTurrets", "RegroupWeapons", "LaseTarget", "AnalyzeCams" }
NC.CONTROLLER_OPTIONAL = { ProcessGuidance = true }
function NC.ControllerLacks(t)
	if type(t) ~= "table" then return nil end
	for _, name in ipairs(NC.CONTROLLER_METHODS) do
		if type(t[name]) ~= "function" then return name end
	end
end

--- The addon an entity class comes from, for the classes ACF's bundled vehicles are built of; nil when unknown.
local ADDON_OF = { { "^primitive_", "Primitive" }, { "prop2mesh", "prop2mesh" }, { "tanktracks", "Tank Track Tool" }, { "^gmod_wire_", "Wiremod" }, { "^acf_", "ACF-3" } }
function NC.AddonOf(class)
	if type(class) ~= "string" then return nil end
	for _, row in ipairs(ADDON_OF) do if find(class, row[1]) then return row[2] end end
end

--- What is wrong, in order of importance. Facts is a plain table (see War.Facts in sv_war.lua).
--- Each problem: Id, Sev (3 blocks the war, 2 hurts it, 1 is information), Text, and optionally Fix (server fix id),
--- FixLabel, Admin (the fix needs admin rights), Link + LinkLabel (the client copies the link).
function NC.Diagnose(f)
	local p = {}
	local function Add(row) p[#p + 1] = row end

	if f.Enabled == false then
		Add({ Id = "paused", Sev = 3, Text = "PB is paused, so nothing is being built or fought.", Fix = "resume", FixLabel = "Resume", Admin = true })
	end
	if not f.HasACF then
		Add({ Id = "no_acf", Sev = 3, Text = "ACF-3 is not installed on this server. PB needs it for every vehicle and gun.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	end
	if f.HasACF and f.HasController == false then
		Add({ Id = "old_acf", Sev = 3, Text = "This ACF-3 has no All-In-One controller, so PB's vehicles cannot drive. Update ACF-3 to the current version and change the map.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	elseif f.HasACF and f.ControllerLacks then
		Add({ Id = "old_acf", Sev = 3, Text = "This ACF-3's All-In-One controller is not the version PB drives vehicles with (it has no " .. (NC.Str(f.ControllerLacks, 40) or "?")
			.. "). Update ACF-3 to the current version and change the map.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	end
	if f.HasACF and (f.LibraryEnabled or 0) == 0 then
		Add({ Id = "no_vehicles", Sev = 3, Text = "No vehicles are available to build. ACF's bundled vehicles were not found or are all switched off.", Fix = "veh_reseed", FixLabel = "Reload ACF's vehicles", Admin = true })
	end
	if f.Missing and #f.Missing > 0 then -- parts the paster had to skip (sv_paste.lua P.Missing): the vehicles are incomplete
		local names = {}
		for i = 1, math.min(#f.Missing, 4) do
			local class = NC.Str(f.Missing[i], 40) or "?"
			local addon = NC.AddonOf(class)
			names[i] = addon and (class .. " (" .. addon .. ")") or class
		end
		if #f.Missing > 4 then names[#names + 1] = "and " .. (#f.Missing - 4) .. " more" end
		Add({ Id = "missing_parts", Sev = 2, Text = "Vehicles are being built without some of their parts, because this server cannot make: " .. table.concat(names, ", ")
			.. ". Install the addons they come from and change the map." })
	end
	if f.NavBuilding then
		Add({ Id = "nav_building", Sev = 1, Text = "Preparing the map so vehicles can drive on it. This takes a few seconds." })
	elseif f.NavReady and f.NavSource == "grid" then
		-- No navmesh button: the engine's nav_generate freezes the server for minutes on a large map, and the grid already
		-- covers every base.
		Add({ Id = "nav_grid", Sev = 1, Text = "PB built its own driving grid over the area around every base. Nothing to do." })
	elseif not f.NavReady and not f.NavBuilding then
		Add({ Id = "nav_missing", Sev = 2, Text = "Navigation is not ready, so vehicles cannot plan routes.", Fix = "nav_rebuild", FixLabel = "Build it now", Admin = true })
	end
	if f.InfantryOn and f.HasACF and not f.HasSweps then
		Add({ Id = "no_sweps", Sev = 1, Text = "The ACF weapon pack is not installed, so infantry use the built-in HL2 RPG fallback. Rockets still hurt armour; the pack gives them proper ACF launchers.",
			Link = SWEP_LINK, LinkLabel = "Copy SWEP pack link" })
	end
	if (f.Bases or 0) == 1 then
		Add({ Id = "one_base", Sev = 2, Text = "Only one army exists, so nothing will fight.", Fix = "add_enemy", FixLabel = "Add an enemy army", Admin = true })
	end
	if (f.Bases or 0) >= 1 and f.NavReady and (f.Zones or 0) == 0 and (f.ZoneCount or 0) > 0 then
		Add({ Id = "no_zones", Sev = 2, Text = "There is nothing to capture yet.", Fix = "zone_regen", FixLabel = "Create capture zones", Admin = true })
	end
	for i, e in ipairs(f.Errors or {}) do
		if i > 3 then break end
		Add({ Id = "spawn_" .. i, Sev = 2, Text = (e.Base or "A base") .. " could not build a vehicle. " .. NC.Humanize(e.Text),
			Fix = "retry", FixLabel = "Try again", Admin = true })
	end
	table.sort(p, function(a, b) if a.Sev ~= b.Sev then return a.Sev > b.Sev end return a.Id < b.Id end)
	return p
end

-- Kill feed -----------------------------------------------------------------------------------------------------------

--- Add Entry to a pending list, merging with an identical earlier entry (same victim and killer kinds, bases, roles,
--- names) so a firefight of thirty soldiers is one line with a count. Bounded to MaxEntries; returns false when dropped.
function NC.FeedAdd(items, entry, maxEntries)
	for i = 1, #items do
		local e = items[i]
		if e.VK == entry.VK and e.VB == entry.VB and e.VR == entry.VR and e.KK == entry.KK and e.KB == entry.KB
			and e.KR == entry.KR and e.VN == entry.VN and e.KN == entry.KN then
			e.N = min(e.N + (entry.N or 1), 31)
			return true
		end
	end
	if #items >= maxEntries then return false end
	items[#items + 1] = { VK = entry.VK, VB = entry.VB, VR = entry.VR, KK = entry.KK, KB = entry.KB, KR = entry.KR,
		VN = entry.VN, KN = entry.KN, N = min(entry.N or 1, 31) }
	return true
end

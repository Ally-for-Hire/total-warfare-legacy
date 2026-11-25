-- Pure helpers for the menu protocol and the player side: input validation, rate limits, placement, error text,
-- problem diagnosis, auto-difficulty and kill-feed merging. No engine calls, so dev/tests/run_tests.lua covers every
-- function. sv_net.lua and sv_war.lua do the GMod work; nothing a client sends is used before it passes through here.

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

function NC.Finite(value) return type(value) == "number" and value == value and value > -huge and value < huge end

--- A finite number clamped to Lo..Hi, or Def (default nil) when the value is not a finite number.
function NC.Num(value, lo, hi, def)
	if not NC.Finite(value) then return def end
	return min(max(value, lo), hi)
end

function NC.Int(value, lo, hi, def)
	if not NC.Finite(value) then return def end
	return floor(min(max(value, lo), hi) + 0.5)
end

--- A printable string of at most Max bytes (control characters removed, UTF-8 never cut mid-character), or nil.
function NC.Str(value, maximum)
	if type(value) ~= "string" then return nil end
	local text = gsub(value, "[%c\127]", "")
	text = gsub(text, "^%s+", "")
	text = gsub(text, "%s+$", "")
	if #text > maximum then
		text = sub(text, 1, maximum)
		for back = 0, 3 do -- drop an incomplete trailing multi-byte sequence
			local pos = #text - back
			if pos < 1 then break end
			local lead = byte(text, pos)
			if lead >= 0xC0 then
				local seqLen = lead >= 0xF0 and 4 or (lead >= 0xE0 and 3 or 2)
				if #text - pos + 1 < seqLen then text = sub(text, 1, pos - 1) end
				break
			elseif lead < 0x80 then break end
		end
	end
	return text
end

--- A usable entity index (1..MaxEntIndex) from untrusted input, or nil.
function NC.EntIndex(value)
	if not NC.Finite(value) or value ~= floor(value) or value < 1 or value > NC.MaxEntIndex then return nil end
	return value
end

--- True when a decoded table is small enough to trust with: depth, node count and string length bounded.
function NC.Bounded(root, maxDepth, maxNodes, maxStr)
	local nodes = 0
	local function walk(node, depth)
		nodes = nodes + 1
		if nodes > maxNodes then return false end
		local valueType = type(node)
		if valueType == "string" then return #node <= (maxStr or 512) end
		if valueType == "number" then return node == node end
		if valueType == "boolean" then return true end
		if valueType ~= "table" or depth >= maxDepth then return false end
		for key, child in pairs(node) do
			local keyType = type(key)
			if keyType ~= "string" and keyType ~= "number" then return false end
			if keyType == "string" and #key > 64 then return false end
			if not walk(child, depth + 1) then return false end
		end
		return true
	end
	return walk(root, 0)
end

-- Rate limiting -----------------------------------------------------------------------------------------------

local Gate = {}
Gate.__index = Gate

--- Token bucket per key plus a per-command cooldown. PerSec/Burst bound the whole command stream of one player.
function NC.NewGate(perSec, burst)
	return setmetatable({ Rate = perSec, Burst = burst, B = {}, Last = {} }, Gate)
end

function Gate:Allow(key, cmd, cost, cooldown, now)
	local bucket = self.B[key]
	if not bucket then bucket = { Tokens = self.Burst, T = now } self.B[key] = bucket end
	bucket.Tokens = min(self.Burst, bucket.Tokens + max(0, now - bucket.T) * self.Rate)
	bucket.T = now
	if bucket.Tokens < cost then return false, "rate" end
	local lastByCmd = self.Last[key]
	if not lastByCmd then lastByCmd = {} self.Last[key] = lastByCmd end
	if cooldown and cooldown > 0 then
		local prev = lastByCmd[cmd]
		if prev and now >= prev and now - prev < cooldown then return false, "cooldown", cooldown - (now - prev) end
		lastByCmd[cmd] = now
	end
	bucket.Tokens = bucket.Tokens - cost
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
		local color = cfg.Color
		out.Color = {
			x = NC.Num(color.x or color[1], 0, 1, 1), y = NC.Num(color.y or color[2], 0, 1, 1), z = NC.Num(color.z or color[3], 0, 1, 1),
		}
	end
	local limits = PB.BaseLimits
	out.Alliance = NC.Int(cfg.Alliance, limits.Alliance[1], limits.Alliance[2])
	out.Difficulty = NC.Int(cfg.Difficulty, limits.Difficulty[1], limits.Difficulty[2])
	out.MaxUnits = NC.Int(cfg.MaxUnits, limits.MaxUnits[1], limits.MaxUnits[2])
	out.Exclusion = NC.Num(cfg.Exclusion, limits.Exclusion[1], limits.Exclusion[2])
	out.Income = NC.Num(cfg.Income, limits.Income[1], limits.Income[2])
	if type(cfg.Active) == "boolean" then out.Active = cfg.Active end
	if type(cfg.Persistent) == "boolean" then out.Persistent = cfg.Persistent end
	if type(cfg.AutoDiff) == "boolean" then out.AutoDiff = cfg.AutoDiff end
	if type(cfg.Infantry) == "string" and (cfg.Infantry == "" or (isInfantryKind and isInfantryKind(cfg.Infantry))) then out.Infantry = cfg.Infantry end
	if type(cfg.Roster) == "table" then
		local roster = {}
		for i = 1, min(#cfg.Roster, 64) do
			local raw = cfg.Roster[i]
			local id = type(raw) == "string" and #raw <= 160 and NC.Str(raw, 160)
			if id and id ~= "" then roster[#roster + 1] = id end
		end
		out.Roster = roster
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
		local angle = math.rad(yawDeg + i * 360 / n)
		out[#out + 1] = { x = cx + math.cos(angle) * radius, y = cy + math.sin(angle) * radius }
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
		local cand = cands[i]
		if cand.x < x0 then x0 = cand.x end
		if cand.x > x1 then x1 = cand.x end
		if cand.y < y0 then y0 = cand.y end
		if cand.y > y1 then y1 = cand.y end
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
		local angle = math.rad(k * 15)
		local dx, dy = math.cos(angle) * half, math.sin(angle) * half
		local endSq1, endSq2, centreSq1, centreSq2 = huge, huge, 0, 0
		for i = 1, #cands do
			local cand = cands[i]
			local d1 = (cand.x - cx - dx) ^ 2 + (cand.y - cy - dy) ^ 2
			local d2 = (cand.x - cx + dx) ^ 2 + (cand.y - cy + dy) ^ 2
			if d1 < endSq1 then endSq1, centreSq1 = d1, (cand.x - cx) ^ 2 + (cand.y - cy) ^ 2 end
			if d2 < endSq2 then endSq2, centreSq2 = d2, (cand.x - cx) ^ 2 + (cand.y - cy) ^ 2 end
		end
		local score = math.sqrt(endSq1) + math.sqrt(endSq2) + math.abs(math.sqrt(centreSq1) - math.sqrt(centreSq2))
		scores[k + 1] = score
		if score < best then best = score end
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
function NC.WaypointPick(path, i, pos, doneDist, look, clear)
	local count, doneSq = #path, doneDist * doneDist
	while i < count and (path[i].x - pos.x) ^ 2 + (path[i].y - pos.y) ^ 2 < doneSq do i = i + 1 end
	for j = math.min(count, i + look), i + 1, -1 do
		if math.abs(path[j].z - pos.z) < NC.WAYPOINT_DZ and clear(pos, path[j]) then return j, false end
	end
	return i, not clear(pos, path[i])
end

--- A squad is stuck when it has held an order STUCK_AFTER s without getting STUCK_MOVE u away from where it was: the engine's
--- walk stops at a wedge and nothing else notices. Rec is {Pos = {x, y}, T}; returns stuck, and the record to keep (moving
--- restarts the clock). Pos: the squad's centre now.
NC.STUCK_AFTER, NC.STUCK_MOVE = 30, 150
function NC.Stuck(record, pos, now)
	if not record then return false, { Pos = pos, T = now } end
	local dx, dy = pos.x - record.Pos.x, pos.y - record.Pos.y
	if dx * dx + dy * dy >= NC.STUCK_MOVE * NC.STUCK_MOVE then return false, { Pos = pos, T = now } end
	return now - record.T >= NC.STUCK_AFTER, record
end

--- Where a squad of Size forms: around the first of Centers, on the first of Rings (radii), where Fit(x, y, z) gives
--- at least one standing spot (a position, or nil). Returns those spots, none when nowhere fits.
function NC.SquadSpots(centers, size, rings, fit)
	local spots = {}
	for _, center in ipairs(centers) do
		for _, ring in ipairs(rings) do
			for i = 1, size do
				local angle = i * 2 * math.pi / size
				local spot = fit(center.x + math.cos(angle) * ring, center.y + math.sin(angle) * ring, center.z)
				if spot then spots[#spots + 1] = spot end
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
	local radiusSq = radius * radius
	local function near(point)
		local dx, dy, dz = point.x - target.x, point.y - target.y, point.z - target.z
		return dx * dx + dy * dy + dz * dz < radiusSq
	end
	if near(shooter) then return false end
	for i = 1, #friends do if near(friends[i]) then return false end end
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
	local captureRadius = min(radius, max(100, longest * 0.35))
	local margin = min(captureRadius, max(0, longest * 0.5 - exclusion) * 0.5)
	return captureRadius, margin, min(max(captureRadius * 2.4, 1400), longest * 0.45)
end

--- Longest side of the area covered by Cands (array of tables with x,y).
function NC.Extent(cands)
	local x0, x1, y0, y1 = huge, -huge, huge, -huge
	for i = 1, #cands do
		local cand = cands[i]
		if cand.x < x0 then x0 = cand.x end
		if cand.x > x1 then x1 = cand.x end
		if cand.y < y0 then y0 = cand.y end
		if cand.y > y1 then y1 = cand.y end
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
		local radius = NC.YARD_R[ring]
		for step = 0, 7 do
			local angle = step * math.pi / 4
			local z, wet, wall = probe(gx + math.cos(angle) * radius, gy + math.sin(angle) * radius, gz)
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
	for _, base in ipairs(bases) do
		local best, bestDistSq = nil, huge
		for i, zone in ipairs(zones) do
			local distSq = (zone.x - base.x) ^ 2 + (zone.y - base.y) ^ 2
			if distSq < bestDistSq then best, bestDistSq = i, distSq end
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

local ERROR_TEXT = {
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
	local text = type(err) == "string" and err or tostring(err)
	local lowered = lower(text)
	for _, row in ipairs(ERROR_TEXT) do
		if find(lowered, row[1], 1, true) then return row[2] end
	end
	text = NC.Str(text, 160) or ""
	return "Something went wrong: " .. text
end

local ORDER_VERB = { capture = "Capturing", defend = "Defending", attack = "Attacking", retreat = "Retreating", hold = "Holding", assault = "Assaulting", flank = "Flanking", escort = "Escorting", escort_player = "Escorting a player" }

--- Short label of what a unit is doing right now ("Capturing Bravo").
function NC.OrderText(kind, zoneName)
	if type(kind) ~= "string" or kind == "" then return "Idle" end
	local verb = ORDER_VERB[kind]
	if not verb then
		local word = NC.Str(kind, 12) or ""
		verb = word == "" and "Moving" or (string.upper(sub(word, 1, 1)) .. sub(word, 2))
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
function NC.ControllerLacks(controller)
	if type(controller) ~= "table" then return nil end
	for _, name in ipairs(NC.CONTROLLER_METHODS) do
		if type(controller[name]) ~= "function" then return name end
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
function NC.Diagnose(facts)
	local problems = {}
	local function addProblem(row) problems[#problems + 1] = row end

	if facts.Enabled == false then
		addProblem({ Id = "paused", Sev = 3, Text = "PB is paused, so nothing is being built or fought.", Fix = "resume", FixLabel = "Resume", Admin = true })
	end
	if not facts.HasACF then
		addProblem({ Id = "no_acf", Sev = 3, Text = "ACF-3 is not installed on this server. PB needs it for every vehicle and gun.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	end
	if facts.HasACF and facts.HasController == false then
		addProblem({ Id = "old_acf", Sev = 3, Text = "This ACF-3 has no All-In-One controller, so PB's vehicles cannot drive. Update ACF-3 to the current version and change the map.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	elseif facts.HasACF and facts.ControllerLacks then
		addProblem({ Id = "old_acf", Sev = 3, Text = "This ACF-3's All-In-One controller is not the version PB drives vehicles with (it has no " .. (NC.Str(facts.ControllerLacks, 40) or "?")
			.. "). Update ACF-3 to the current version and change the map.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	end
	if facts.HasACF and (facts.LibraryEnabled or 0) == 0 then
		addProblem({ Id = "no_vehicles", Sev = 3, Text = "No vehicles are available to build. ACF's bundled vehicles were not found or are all switched off.", Fix = "veh_reseed", FixLabel = "Reload ACF's vehicles", Admin = true })
	end
	if facts.Missing and #facts.Missing > 0 then -- parts the paster had to skip (sv_paste.lua P.Missing): the vehicles are incomplete
		local names = {}
		for i = 1, math.min(#facts.Missing, 4) do
			local class = NC.Str(facts.Missing[i], 40) or "?"
			local addon = NC.AddonOf(class)
			names[i] = addon and (class .. " (" .. addon .. ")") or class
		end
		if #facts.Missing > 4 then names[#names + 1] = "and " .. (#facts.Missing - 4) .. " more" end
		addProblem({ Id = "missing_parts", Sev = 2, Text = "Vehicles are being built without some of their parts, because this server cannot make: " .. table.concat(names, ", ")
			.. ". Install the addons they come from and change the map." })
	end
	if facts.NavBuilding then
		addProblem({ Id = "nav_building", Sev = 1, Text = "Preparing the map so vehicles can drive on it. This takes a few seconds." })
	elseif facts.NavReady and facts.NavSource == "grid" then
		-- No navmesh button: the engine's nav_generate freezes the server for minutes on a large map, and the grid already
		-- covers every base.
		addProblem({ Id = "nav_grid", Sev = 1, Text = "PB built its own driving grid over the area around every base. Nothing to do." })
	elseif not facts.NavReady and not facts.NavBuilding then
		addProblem({ Id = "nav_missing", Sev = 2, Text = "Navigation is not ready, so vehicles cannot plan routes.", Fix = "nav_rebuild", FixLabel = "Build it now", Admin = true })
	end
	if facts.InfantryOn and facts.HasACF and not facts.HasSweps then
		addProblem({ Id = "no_sweps", Sev = 1, Text = "The ACF weapon pack is not installed, so infantry use the built-in HL2 RPG fallback. Rockets still hurt armour; the pack gives them proper ACF launchers.",
			Link = SWEP_LINK, LinkLabel = "Copy SWEP pack link" })
	end
	if (facts.Bases or 0) == 1 then
		addProblem({ Id = "one_base", Sev = 2, Text = "Only one army exists, so nothing will fight.", Fix = "add_enemy", FixLabel = "Add an enemy army", Admin = true })
	end
	if (facts.Bases or 0) >= 1 and facts.NavReady and (facts.Zones or 0) == 0 and (facts.ZoneCount or 0) > 0 then
		addProblem({ Id = "no_zones", Sev = 2, Text = "There is nothing to capture yet.", Fix = "zone_regen", FixLabel = "Create capture zones", Admin = true })
	end
	for i, err in ipairs(facts.Errors or {}) do
		if i > 3 then break end
		addProblem({ Id = "spawn_" .. i, Sev = 2, Text = (err.Base or "A base") .. " could not build a vehicle. " .. NC.Humanize(err.Text),
			Fix = "retry", FixLabel = "Try again", Admin = true })
	end
	table.sort(problems, function(a, b) if a.Sev ~= b.Sev then return a.Sev > b.Sev end return a.Id < b.Id end)
	return problems
end

-- Kill feed -----------------------------------------------------------------------------------------------------------

--- Add Entry to a pending list, merging with an identical earlier entry (same victim and killer kinds, bases, roles,
--- names) so a firefight of thirty soldiers is one line with a count. Bounded to MaxEntries; returns false when dropped.
function NC.FeedAdd(items, entry, maxEntries)
	for i = 1, #items do
		local existing = items[i]
		if existing.VK == entry.VK and existing.VB == entry.VB and existing.VR == entry.VR and existing.KK == entry.KK and existing.KB == entry.KB
			and existing.KR == entry.KR and existing.VN == entry.VN and existing.KN == entry.KN then
			existing.N = min(existing.N + (entry.N or 1), 31)
			return true
		end
	end
	if #items >= maxEntries then return false end
	items[#items + 1] = { VK = entry.VK, VB = entry.VB, VR = entry.VR, KK = entry.KK, KB = entry.KB, KR = entry.KR,
		VN = entry.VN, KN = entry.KN, N = min(entry.N or 1, 31) }
	return true
end

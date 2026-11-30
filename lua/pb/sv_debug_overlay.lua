-- PB debug overlays for superadmins: pb_debug_overlay <layers> (units,paths,nav,zones,spawn,missiles,plan | all | off).
-- The server packs a compact frame of what is near each subscriber twice a second (one net message, schema in
-- sh_debuglog.lua) and cl_debug.lua draws it. No task runs while nobody is subscribed.

local D, Dbg = PB.DebugLog, PB.Debug
local Safe, Reply = Dbg.Safe, Dbg.Reply
local NET = "pb_debug_ov"
util.AddNetworkString(NET)

local RADIUS, NAV_RADIUS, MAX_SUBS, CELL = 7000, 1600, 4, 512
Dbg.Subs = Dbg.Subs or {} -- [player] = mask

local function Col(base)
	local color = IsValid(base) and Safe(base.GetFactionColor, base)
	local function toByte(value) return math.floor(math.Clamp((tonumber(value) or 0.8) * 255, 0, 255)) end
	return color and { toByte(color.x), toByte(color.y), toByte(color.z) } or { 200, 200, 200 }
end

local function Near(pos, center, radius) return pos and pos:DistToSqr(center) < radius * radius end

-- Spawn candidates: the same ring geometry as PB.Vehicles.FindSpawnSpot, with the reason each spot fails a ground
-- check. HullClear and nav-component rejects are inside sv_vehicles (local); those need a PB_SpawnProbe hook.
local SpawnCache = {}
local function SpawnSpots(base, now)
	local cached = SpawnCache[base]
	if cached and now < cached.At then return cached.List end
	local items, center, facing = {}, base:GetPos(), base:GetAngles().y
	local nav = PB.Nav
	local root = nav and nav.Ready and nav.Nearest(center)
	local comp = root and nav.Comp[root]
	local veh = PB.Vehicles
	local ctx = veh and veh.SpotCtx and veh.SpotCtx(center)
	for ring = 1, (veh and veh.SpotRings or 4) do
		local dist = 250 + 150 * 1.4 * ring
		for i = 0, 11 do
			local yaw = facing + math.ceil(i / 2) * 30 * (i % 2 == 0 and 1 or -1)
			local spot = center + Angle(0, yaw, 0):Forward() * dist
			local trace = util.TraceLine({ start = Vector(spot.x, spot.y, PB.Vehicles.SpotTop(spot)), endpos = spot - Vector(0, 0, 800), mask = MASK_SOLID_BRUSHONLY })
			local why
			if not trace.Hit then why = "no ground" elseif trace.StartSolid then why = "inside solid" elseif trace.HitNormal.z <= 0.8 then why = "too steep"
			elseif comp then
				local navNode, distSqr = nav.Nearest(trace.HitPos, comp)
				if not navNode or distSqr >= 250 * 250 then why = "off the base's nav component" end
			end
			if not why and ctx and veh.Spot:Shunned(ctx, veh.SpotKey(trace.HitPos), 0.9, veh.SpotShun) then why = "learned bad (trapped vehicles)" end
			items[#items + 1] = { Pos = trace.Hit and trace.HitPos or spot, Ok = why == nil, Label = why or "ok (hull not checked)" }
		end
	end
	SpawnCache[base] = { At = now + 3, List = items }
	return items
end

local function NavFrame(center)
	local nav = PB.Nav
	if not (nav and nav.Ready and nav.Hash) or (nav.InWorld and not nav.InWorld(center)) then return { Nodes = {}, Edges = {} } end -- inf center: endless grid loop (dev/docs/HANG.md)
	local nodes, index, edges = {}, {}, {}
	local centerCellX, centerCellY = math.floor(center.x / CELL), math.floor(center.y / CELL)
	local span = math.ceil(NAV_RADIUS / CELL)
	for cellX = centerCellX - span, centerCellX + span do
		for cellY = centerCellY - span, centerCellY + span do
			for _, navNode in ipairs(nav.Hash[cellX * 65536 + cellY] or {}) do
				local nodePos = nav.Pos[navNode]
				if #nodes < D.OverlayCaps.nav and Near(nodePos, center, NAV_RADIUS) then nodes[#nodes + 1] = nodePos index[navNode] = #nodes end
			end
		end
	end
	for node, slot in pairs(index) do
		for _, neighbor in ipairs(nav.Adj[node] or {}) do
			local neighborSlot = index[neighbor]
			local back = false
			if neighborSlot then for _, other in ipairs(nav.Adj[neighbor] or {}) do if other == node then back = true break end end end
			if neighborSlot and (slot < neighborSlot or not back) then -- each two-way edge once; one-way edges always
				local a, b = nav.Pos[node], nav.Pos[neighbor]
				local flat = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
				-- Bad: one-way, crosses components, very long, or steeper than ~35 degrees.
				local bad = not back or nav.Comp[node] ~= nav.Comp[neighbor] or flat > CELL * 3 or math.abs(a.z - b.z) > math.max(flat, 1) * 0.7
				edges[#edges + 1] = { slot, neighborSlot, bad }
			end
		end
	end
	return { Nodes = nodes, Edges = edges }
end

local function Frame(ply, mask, now)
	local center = ply:GetPos()
	local frame = { Mask = mask }
	local hasLayer = function(layer) return D.HasLayer(mask, layer) end
	local units = PB.Units and PB.Units.List or {}
	if hasLayer("units") or hasLayer("paths") then
		frame.units, frame.paths = {}, {}
		for _, unit in ipairs(units) do
			if unit.Alive and Near(unit.Pos, center, RADIUS) then
				local order = unit.Order
				local zone = order and IsValid(order.Zone) and Safe(order.Zone.GetZoneName, order.Zone)
				frame.units[#frame.units + 1] = { Id = unit.Id, Pos = unit.Pos + Vector(0, 0, 90), Col = Col(unit.Base),
					Label = string.format("u%d %s %s%s %.0f%%%s", unit.Id, tostring(unit.Role), order and tostring(order.Type) or "idle", zone and (" " .. zone) or "",
						(unit.Health or 0) * 100, (unit.StuckCount or 0) > 0 and " STUCK" or ""),
					Tgt = unit.Target and (unit.AimPoint or unit.Target.Point) or nil }
				if unit.Path and #frame.paths < D.OverlayCaps.paths then
					local pathPts = { unit.Pos }
					for i = unit.PathIdx or 1, #unit.Path do
						if #pathPts >= D.OverlayCaps.pathpts then break end
						pathPts[#pathPts + 1] = unit.Path[i]
					end
					frame.paths[#frame.paths + 1] = { Id = unit.Id, Pts = pathPts }
				end
			end
		end
	end
	if hasLayer("nav") then frame.nav = NavFrame(center) end
	if hasLayer("zones") then
		frame.zones = {}
		for _, zoneEnt in ipairs(Safe(PB.Zones.All) or {}) do
			local owner, cap = Safe(zoneEnt.GetOwnerBase, zoneEnt), Safe(zoneEnt.GetCapBase, zoneEnt)
			frame.zones[#frame.zones + 1] = { Pos = zoneEnt:GetPos(), Radius = Safe(zoneEnt.GetRadius, zoneEnt) or 0, Col = Col(owner),
				Label = string.format("%s: %s%s%s", tostring(Safe(zoneEnt.GetZoneName, zoneEnt)), tostring(Dbg.BaseName(owner) or "neutral"),
					IsValid(cap) and string.format(", %s capturing %.0f%%", tostring(Dbg.BaseName(cap)), (Safe(zoneEnt.GetProgress, zoneEnt) or 0) * 100) or "",
					Safe(zoneEnt.GetContested, zoneEnt) and ", CONTESTED" or "") }
		end
	end
	local bases = Safe(PB.ActiveBases) or {}
	if hasLayer("spawn") then
		frame.spawn = {}
		for _, base in ipairs(bases) do
			if Near(base:GetPos(), center, RADIUS) then
				for _, spot in ipairs(SpawnSpots(base, now)) do frame.spawn[#frame.spawn + 1] = spot end
			end
		end
	end
	if hasLayer("missiles") then
		frame.missiles = {}
		for _, missile in ipairs(PB.Infantry and PB.Infantry.Missiles or {}) do
			if IsValid(missile.Ent) then frame.missiles[#frame.missiles + 1] = { Pos = missile.Ent:GetPos(), Tgt = missile.Target and missile.Target.Pos } end
		end
	end
	if hasLayer("plan") then
		frame.plan = {}
		for _, base in ipairs(bases) do
			frame.plan[#frame.plan + 1] = { Pos = base:GetPos() + Vector(0, 0, 160), Col = Col(base),
				Label = string.format("%s HQ  money %.0f  %s", tostring(Dbg.BaseName(base)), Safe(base.GetPoints, base) or 0, Safe(base.GetBaseActive, base) and "" or "PAUSED") }
			local goals = {}
			for _, unit in ipairs(units) do
				local order = unit.Alive and unit.Base == base and unit.Order
				if order and order.Pos then
					local goalKey = tostring(order.Type) .. (IsValid(order.Zone) and (" " .. tostring(Safe(order.Zone.GetZoneName, order.Zone))) or "")
					local goal = goals[goalKey]
					if not goal then goal = { Pos = order.Pos, N = 0 } goals[goalKey] = goal end
					goal.N = goal.N + 1
				end
			end
			for goalKey, goal in pairs(goals) do frame.plan[#frame.plan + 1] = { Pos = goal.Pos + Vector(0, 0, 120), Col = Col(base), Label = string.format("%s: %s x%d", tostring(Dbg.BaseName(base)), goalKey, goal.N) } end
		end
	end
	return frame
end

local W = { UInt = net.WriteUInt, Float = net.WriteFloat, String = net.WriteString, Bool = net.WriteBool }

local function Send(now)
	local any = false
	for ply, mask in pairs(Dbg.Subs) do
		if not IsValid(ply) or not ply:IsSuperAdmin() then
			Dbg.Subs[ply] = nil
		else
			any = true
			local frame = Safe(Frame, ply, mask, now)
			if frame then
				net.Start(NET)
				local ok = pcall(D.PackOverlay, W, frame)
				if ok then net.Send(ply) else net.Abort() end
			end
		end
	end
	if not any then timer.Remove("PB_DebugOverlay") end
end

Dbg.Command("pb_debug_overlay", "<units,paths,nav,zones,spawn,missiles,plan | all | off>", function(ply, _, argStr)
	if not IsValid(ply) then Reply(ply, "[PB-debug] overlays draw on a superadmin's client; run this in your game console") return end
	local mask, err = D.ParseLayers(argStr)
	if not mask then Reply(ply, "[PB-debug] " .. err) return end
	if mask == 0 then
		Dbg.Subs[ply] = nil
		net.Start(NET) net.WriteUInt(0, 8) net.Send(ply) -- empty frame clears the client
		Reply(ply, "[PB-debug] overlay off")
		return
	end
	local others = 0
	for sub in pairs(Dbg.Subs) do if sub ~= ply then others = others + 1 end end
	if others >= MAX_SUBS then Reply(ply, "[PB-debug] " .. MAX_SUBS .. " overlay viewers already; try later") return end
	Dbg.Subs[ply] = mask
	if not timer.Exists("PB_DebugOverlay") then timer.Create("PB_DebugOverlay", 0.5, 0, function() Send(CurTime()) end) end
	Reply(ply, "[PB-debug] overlay on: " .. argStr .. " (refreshes twice a second; pb_debug_overlay off to stop)")
end)

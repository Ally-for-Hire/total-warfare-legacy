-- PB debug overlays for superadmins: pb_debug_overlay <layers> (units,paths,nav,zones,spawn,missiles,plan | all | off).
-- The server packs a compact frame of what is near each subscriber twice a second (one net message, schema in
-- sh_debuglog.lua) and cl_debug.lua draws it. No task runs while nobody is subscribed.

local D, Dbg = PB.DebugLog, PB.Debug
local Safe, Reply = Dbg.Safe, Dbg.Reply
local NET = "pb_debug_ov"
util.AddNetworkString(NET)

local RADIUS, NAV_RADIUS, MAX_SUBS, CELL = 7000, 1600, 4, 512
Dbg.Subs = Dbg.Subs or {} -- [player] = mask

local function Col(b)
	local c = IsValid(b) and Safe(b.GetFactionColor, b)
	local function B8(v) return math.floor(math.Clamp((tonumber(v) or 0.8) * 255, 0, 255)) end
	return c and { B8(c.x), B8(c.y), B8(c.z) } or { 200, 200, 200 }
end

local function Near(p, center, r) return p and p:DistToSqr(center) < r * r end

-- Spawn candidates: the same ring geometry as PB.Vehicles.FindSpawnSpot, with the reason each spot fails a ground
-- check. HullClear and nav-component rejects are inside sv_vehicles (local); those need a PB_SpawnProbe hook.
local SpawnCache = {}
local function SpawnSpots(b, now)
	local c = SpawnCache[b]
	if c and now < c.At then return c.List end
	local items, center, facing = {}, b:GetPos(), b:GetAngles().y
	local nav = PB.Nav
	local root = nav and nav.Ready and nav.Nearest(center)
	local comp = root and nav.Comp[root]
	local veh = PB.Vehicles
	local ctx = veh and veh.SpotCtx and veh.SpotCtx(center)
	for ring = 1, (veh and veh.SpotRings or 4) do
		local dist = 250 + 150 * 1.4 * ring
		for i = 0, 11 do
			local yaw = facing + math.ceil(i / 2) * 30 * (i % 2 == 0 and 1 or -1)
			local p = center + Angle(0, yaw, 0):Forward() * dist
			local tr = util.TraceLine({ start = Vector(p.x, p.y, PB.Vehicles.SpotTop(p)), endpos = p - Vector(0, 0, 800), mask = MASK_SOLID_BRUSHONLY })
			local why
			if not tr.Hit then why = "no ground" elseif tr.StartSolid then why = "inside solid" elseif tr.HitNormal.z <= 0.8 then why = "too steep"
			elseif comp then
				local n, d2 = nav.Nearest(tr.HitPos, comp)
				if not n or d2 >= 250 * 250 then why = "off the base's nav component" end
			end
			if not why and ctx and veh.Spot:Shunned(ctx, veh.SpotKey(tr.HitPos), 0.9, veh.SpotShun) then why = "learned bad (trapped vehicles)" end
			items[#items + 1] = { Pos = tr.Hit and tr.HitPos or p, Ok = why == nil, Label = why or "ok (hull not checked)" }
		end
	end
	SpawnCache[b] = { At = now + 3, List = items }
	return items
end

local function NavFrame(center)
	local nav = PB.Nav
	if not (nav and nav.Ready and nav.Hash) or (nav.InWorld and not nav.InWorld(center)) then return { Nodes = {}, Edges = {} } end -- inf center: endless grid loop (dev/docs/HANG.md)
	local nodes, index, edges = {}, {}, {}
	local cx, cy = math.floor(center.x / CELL), math.floor(center.y / CELL)
	local span = math.ceil(NAV_RADIUS / CELL)
	for x = cx - span, cx + span do
		for y = cy - span, cy + span do
			for _, n in ipairs(nav.Hash[x * 65536 + y] or {}) do
				local p = nav.Pos[n]
				if #nodes < D.OverlayCaps.nav and Near(p, center, NAV_RADIUS) then nodes[#nodes + 1] = p index[n] = #nodes end
			end
		end
	end
	for n, i in pairs(index) do
		for _, m in ipairs(nav.Adj[n] or {}) do
			local j = index[m]
			local back = false
			if j then for _, k in ipairs(nav.Adj[m] or {}) do if k == n then back = true break end end end
			if j and (i < j or not back) then -- each two-way edge once; one-way edges always
				local a, b = nav.Pos[n], nav.Pos[m]
				local flat = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
				-- Bad: one-way, crosses components, very long, or steeper than ~35 degrees.
				local bad = not back or nav.Comp[n] ~= nav.Comp[m] or flat > CELL * 3 or math.abs(a.z - b.z) > math.max(flat, 1) * 0.7
				edges[#edges + 1] = { i, j, bad }
			end
		end
	end
	return { Nodes = nodes, Edges = edges }
end

local function Frame(ply, mask, now)
	local center = ply:GetPos()
	local f = { Mask = mask }
	local has = function(l) return D.HasLayer(mask, l) end
	local units = PB.Units and PB.Units.List or {}
	if has("units") or has("paths") then
		f.units, f.paths = {}, {}
		for _, u in ipairs(units) do
			if u.Alive and Near(u.Pos, center, RADIUS) then
				local o = u.Order
				local zone = o and IsValid(o.Zone) and Safe(o.Zone.GetZoneName, o.Zone)
				f.units[#f.units + 1] = { Id = u.Id, Pos = u.Pos + Vector(0, 0, 90), Col = Col(u.Base),
					Label = string.format("u%d %s %s%s %.0f%%%s", u.Id, tostring(u.Role), o and tostring(o.Type) or "idle", zone and (" " .. zone) or "",
						(u.Health or 0) * 100, (u.StuckCount or 0) > 0 and " STUCK" or ""),
					Tgt = u.Target and (u.AimPoint or u.Target.Point) or nil }
				if u.Path and #f.paths < D.OverlayCaps.paths then
					local pts = { u.Pos }
					for i = u.PathIdx or 1, #u.Path do
						if #pts >= D.OverlayCaps.pathpts then break end
						pts[#pts + 1] = u.Path[i]
					end
					f.paths[#f.paths + 1] = { Id = u.Id, Pts = pts }
				end
			end
		end
	end
	if has("nav") then f.nav = NavFrame(center) end
	if has("zones") then
		f.zones = {}
		for _, z in ipairs(Safe(PB.Zones.All) or {}) do
			local owner, cap = Safe(z.GetOwnerBase, z), Safe(z.GetCapBase, z)
			f.zones[#f.zones + 1] = { Pos = z:GetPos(), Radius = Safe(z.GetRadius, z) or 0, Col = Col(owner),
				Label = string.format("%s: %s%s%s", tostring(Safe(z.GetZoneName, z)), tostring(Dbg.BaseName(owner) or "neutral"),
					IsValid(cap) and string.format(", %s capturing %.0f%%", tostring(Dbg.BaseName(cap)), (Safe(z.GetProgress, z) or 0) * 100) or "",
					Safe(z.GetContested, z) and ", CONTESTED" or "") }
		end
	end
	local bases = Safe(PB.ActiveBases) or {}
	if has("spawn") then
		f.spawn = {}
		for _, b in ipairs(bases) do
			if Near(b:GetPos(), center, RADIUS) then
				for _, s in ipairs(SpawnSpots(b, now)) do f.spawn[#f.spawn + 1] = s end
			end
		end
	end
	if has("missiles") then
		f.missiles = {}
		for _, m in ipairs(PB.Infantry and PB.Infantry.Missiles or {}) do
			if IsValid(m.Ent) then f.missiles[#f.missiles + 1] = { Pos = m.Ent:GetPos(), Tgt = m.Target and m.Target.Pos } end
		end
	end
	if has("plan") then
		f.plan = {}
		for _, b in ipairs(bases) do
			f.plan[#f.plan + 1] = { Pos = b:GetPos() + Vector(0, 0, 160), Col = Col(b),
				Label = string.format("%s HQ  money %.0f  %s", tostring(Dbg.BaseName(b)), Safe(b.GetPoints, b) or 0, Safe(b.GetBaseActive, b) and "" or "PAUSED") }
			local goals = {}
			for _, u in ipairs(units) do
				local o = u.Alive and u.Base == b and u.Order
				if o and o.Pos then
					local k = tostring(o.Type) .. (IsValid(o.Zone) and (" " .. tostring(Safe(o.Zone.GetZoneName, o.Zone))) or "")
					local g = goals[k]
					if not g then g = { Pos = o.Pos, N = 0 } goals[k] = g end
					g.N = g.N + 1
				end
			end
			for k, g in pairs(goals) do f.plan[#f.plan + 1] = { Pos = g.Pos + Vector(0, 0, 120), Col = Col(b), Label = string.format("%s: %s x%d", tostring(Dbg.BaseName(b)), k, g.N) } end
		end
	end
	return f
end

local W = { UInt = net.WriteUInt, Float = net.WriteFloat, String = net.WriteString, Bool = net.WriteBool }

local function Send(now)
	local any = false
	for ply, mask in pairs(Dbg.Subs) do
		if not IsValid(ply) or not ply:IsSuperAdmin() then
			Dbg.Subs[ply] = nil
		else
			any = true
			local f = Safe(Frame, ply, mask, now)
			if f then
				net.Start(NET)
				local ok = pcall(D.PackOverlay, W, f)
				if ok then net.Send(ply) else net.Abort() end
			end
		end
	end
	if not any then PB.Sched.Tasks.debug_overlay = nil end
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
	local n = 0
	for p in pairs(Dbg.Subs) do if p ~= ply then n = n + 1 end end
	if n >= MAX_SUBS then Reply(ply, "[PB-debug] " .. MAX_SUBS .. " overlay viewers already; try later") return end
	Dbg.Subs[ply] = mask
	if not PB.Sched.Tasks.debug_overlay then PB.Sched.Every("debug_overlay", 0.5, Send) end
	Reply(ply, "[PB-debug] overlay on: " .. argStr .. " (refreshes twice a second; pb_debug_overlay off to stop)")
end)

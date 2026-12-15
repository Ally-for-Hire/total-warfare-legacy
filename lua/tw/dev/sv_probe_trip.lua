-- Dev probe: tw_live_trip x y z [seconds] sends one war vehicle (the one nearest the goal that fits the lanes) there,
-- holds that order against the commander, and logs its drive once a second to data/tw_live/trip.json. tw_live_trip off
-- stops it. Load with: tw_live_reload tw/dev/sv_probe_trip.lua
if not SERVER then return end

local function Round(v) return v and { math.Round(v.x), math.Round(v.y), math.Round(v.z) } end

local function Stop(why)
	local trip = TW.Trip
	if not trip then return end
	timer.Remove("TW_Trip")
	TW.Trip = nil
	trip.Out.End = why
	file.CreateDir("tw_live")
	file.Write("tw_live/trip.json", util.TableToJSON(trip.Out, true))
	trip.Unit.Errand = nil
	if trip.Unit.Alive and trip.Unit.Order == trip.Order then trip.Unit:SetOrder(nil) end
	MsgN("[TW-trip] " .. why)
end

concommand.Add("tw_live_trip", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	Stop("replaced")
	local x, y, z = tonumber(args[1]), tonumber(args[2]), tonumber(args[3])
	if not (x and y and z) then return end
	local goal, vn = Vector(x, y, z), TW.VNav
	local best, bestD, need
	for _, unit in ipairs(TW.Units.All()) do
		local k = unit.Alive and unit.Pos and vn.NeedClass(unit.HalfW or (unit.Footprint or 150) * 0.55)
		-- args[5], args[6]: only vehicles whose height lies between them (which level it starts from)
		if k and k <= 3 and TW.Units.Commandable(unit) and (unit.StuckTotal or 0) <= (tonumber(args[7]) or 60) and unit.Pos.z >= (tonumber(args[5]) or -1e9) and unit.Pos.z <= (tonumber(args[6]) or 1e9) then
			local d = unit.Pos:Distance(goal)
			if not bestD or d < bestD then best, bestD, need = unit, d, k end
		end
	end
	if not best then MsgN("[TW-trip] no free vehicle fits the lanes") return end
	local order = { Type = "attack", Pos = goal }
	local out = { Name = best.Entry.Name, Need = need, HalfW = best.HalfW, Goal = Round(goal), From = Round(best.Pos), Track = {} }
	TW.Trip = { Unit = best, Order = order, Out = out }
	local started, deadline = CurTime(), CurTime() + math.min(tonumber(args[4]) or 420, 1800)
	best.Errand = true -- generals leave an errand runner alone (sv_drop.lua)
	best:SetOrder(order, true)
	timer.Create("TW_Trip", 1, 0, function()
		if not best.Alive then Stop("vehicle lost") return end
		if best.Order ~= order then best:SetOrder(order, true) end -- the commander's orders wait
		local wp = best:Waypoint()
		local ride = wp and TW.Lifts and TW.Lifts.RideWp[wp]
		-- on a lift: each wheel's centre over the platform top, its solidity and collision group, and the plate's own
		local wheels
		for _, lift in ipairs(TW.Lifts and TW.Lifts.List or {}) do
			if IsValid(lift.Ent) and math.abs(best.Pos.x - lift.X) < lift.HalfX + 150 and math.abs(best.Pos.y - lift.Y) < lift.HalfY + 150 then
				local top = lift.Ent:GetPos().z + lift.TopOff
				wheels = { Top = math.Round(top), Plate = { math.Round(best.Baseplate:GetPos().z - top), best.Baseplate:GetCollisionGroup() } }
				for wheel in pairs(best.T and best.T.Wheels or {}) do
					if IsValid(wheel) then
						local phys = wheel:GetPhysicsObject()
						wheels[#wheels + 1] = { math.Round(wheel:GetPos().z - top), math.Round(wheel:GetPos().x - lift.X), math.Round(wheel:GetPos().y - lift.Y), wheel:GetCollisionGroup(), wheel:GetSolid(),
							IsValid(phys) and phys:IsCollisionEnabled() or false, IsValid(phys) and phys:IsPenetrating() or false, wheel:GetClass() }
					end
				end
			end
		end
		out.Track[#out.Track + 1] = { Wheels = wheels, T = math.Round(CurTime() - started), P = Round(best.Pos), Wp = Round(wp), I = best.PathIdx,
			N = best.Path and #best.Path, Why = best.PathWhy, Fallback = best.PathFallback or nil, Stuck = best.StuckCount, State = best.Why, Thr = best.CmdThr, Turn = best.CmdTurn, Brake = best.Braked, Wants = best.WantsMove, Key = best.RouteKey, To = Round(best.Order and best.Order.Pos), Pend = best.PathPending or nil, Enemy = best.Target and best.Target.Visible or nil, Need = best.HalfW and math.Round(best.HalfW), Ride = ride and (ride.Board and "board" or "ride") or nil, Lift = ride and math.Round(ride.Lift.Ent:GetPos().z + ride.Lift.TopOff) or nil, Speed = best.Speed and math.Round(best.Speed) }
		file.CreateDir("tw_live")
		file.Write("tw_live/trip.json", util.TableToJSON(out, true))
		if best.Pos:Distance(goal) < 600 then Stop("arrived") elseif CurTime() > deadline then Stop("time up") end
	end)
	MsgN("[TW-trip] " .. tostring(best.Entry.Name) .. " class " .. need)
end, nil, "Dev: send one war vehicle to x y z and log its drive.")

-- tw_live_lifts: the lifts found and their lane links -> data/tw_live/lifts.json.
concommand.Add("tw_live_lifts", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	if args[1] == "relink" then TW.Lifts.List, TW.Lifts.Cache = nil, nil TW.Lifts.Portals() end
	local out = { Lifts = {}, Links = {}, Stats = TW.Lifts.Stats }
	for _, lift in ipairs(TW.Lifts.All()) do
		local blocked = {}
		for i in pairs(lift.Blocked) do blocked[#blocked + 1] = i end
		out.Lifts[#out.Lifts + 1] = { Name = lift.Ent:GetName(), X = lift.X, Y = lift.Y, Half = { lift.HalfX, lift.HalfY }, Low = lift.Low, High = lift.High,
			Top = lift.Ent:GetPos().z + lift.TopOff, Buttons = #lift.Buttons, Blocked = blocked }
	end
	for node, ports in pairs(TW.Lifts.Portals() or {}) do
		local x, y = TW.VNav.Center(node)
		for _, port in ipairs(ports) do
			local tx, ty = TW.VNav.Center(port.To)
			out.Links[#out.Links + 1] = { Lift = port.Lift.Ent:GetName(), From = { x, y, TW.VNav.Z[node] }, To = { tx, ty, TW.VNav.Z[port.To] }, Cls = port.Cls }
		end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/lifts.json", util.TableToJSON(out, true))
end, nil, "Dev: write the vehicle lifts and their lane links.")

-- tw_live_laneq x1 y1 z1 x2 y2 z2 need: one lane route asked through the solver's own queue (the search's scratch tables
-- are shared, so a probe must never call VN.Search itself) -> data/tw_live/laneq.json.
concommand.Add("tw_live_laneq", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local n = {}
	for i = 1, 7 do n[i] = tonumber(args[i]) if not n[i] then return end end
	local from, to, t0 = Vector(n[1], n[2], n[3]), Vector(n[4], n[5], n[6]), SysTime()
	TW.LaneProbe = TW.LaneProbe or {}
	TW.VNav.Request(TW.LaneProbe, from, to, nil, function(path, why)
		local out = { Why = why, WallS = SysTime() - t0, Iter = TW.VNav.LastIter, Path = {} }
		for i, wp in ipairs(path or {}) do
			local r = TW.Lifts.RideWp[wp]
			out.Path[i] = { math.Round(wp.x), math.Round(wp.y), math.Round(wp.z), r and (r.Board and "board" or "ride") or nil }
		end
		file.CreateDir("tw_live")
		file.Write("tw_live/laneq.json", util.TableToJSON(out))
	end, { Need = n[7] })
end, nil, "Dev: ask the vehicle lanes for one route and write it.")

-- tw_live_where: every vehicle's place, width class and drive state -> data/tw_live/where.json.
concommand.Add("tw_live_where", function(ply)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local out = {}
	for _, unit in ipairs(TW.Units.All()) do
		if unit.Alive and unit.Pos then
			local halfW = unit.HalfW or (unit.Footprint or 150) * 0.55
			local vn = TW.VNav
			local need = vn.NeedClass(halfW)
			local regions = need and vn.Regions(need)
			local sn = regions and (vn.Nearest(unit.Pos, need) or vn.Nearest(unit.Pos, need, 6))
			local gn = regions and unit.Order and unit.Order.Pos and vn.Nearest(unit.Order.Pos, need, 6)
			out[#out + 1] = { Id = unit.Id, Name = unit.Entry.Name, P = Round(unit.Pos), HalfW = math.Round(halfW), Need = TW.VNav.NeedClass(halfW),
				State = unit.Why, Stuck = unit.StuckTotal, Order = unit.Order and unit.Order.Type, Goal = unit.Order and Round(unit.Order.Pos),
				Up = IsValid(unit.Base) and unit.Base:GetFactionName() or nil, Commandable = TW.Units.Commandable(unit) or false,
				StartNode = sn or false, StartRegion = sn and regions[sn], GoalNode = gn or false, GoalRegion = gn and regions[gn], PathWhy = unit.PathWhy }
		end
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/where.json", util.TableToJSON(out, true))
	file.Write("tw_live/jobs.json", util.TableToJSON({ Ms = TW.JOB_MS, Jobs = TW.JobOrder, LaneQueue = #TW.VNav.Queue, NavQueue = TW.Nav.Queue and #TW.Nav.Queue,
		Slow = TW.JobSlow, Stats = TW.VNav.Stats }, true))
end, nil, "Dev: write where every vehicle is.")

-- tw_live_stalls [seconds]: each new stall of any war vehicle (where, why, route, drive, contacts) -> data/tw_live/stalls.json.
concommand.Add("tw_live_stalls", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local secs = math.min(tonumber(args[1]) or 600, 3600)
	local out, seen, deadline = {}, {}, CurTime() + secs
	local host = player.GetHumans()[1] -- a corner timer while it records (a progress notice, never a menu)
	if IsValid(host) then host:SendLua('notification.AddProgress("tw_stalls", "TW stall scan: ' .. secs .. ' s")') end
	timer.Create("TW_Stalls", 1, 0, function()
		for _, unit in ipairs(TW.Units.All()) do
			if unit.Alive and unit.Pos then
				local was = seen[unit.Id]
				seen[unit.Id] = unit.StuckTotal
				if was and unit.StuckTotal > was and #out < 400 then
					local wp = unit:Waypoint()
					out[#out + 1] = { T = math.floor(CurTime()), Id = unit.Id, Name = unit.Entry.Name, P = Round(unit.Pos), Why = unit.Why,
						Order = unit.Order and unit.Order.Type, Goal = Round(unit.Order and unit.Order.Pos), Wp = Round(wp), I = unit.PathIdx,
						N = unit.Path and #unit.Path, Key = unit.RouteKey, Path = unit.PathWhy, Rung = unit.StuckCount, Up = math.Round(unit.Baseplate:GetUp().z, 2),
						Yaw = math.floor(unit.Baseplate:GetAngles().y), Err = unit.SteerErr and math.floor(unit.SteerErr), NoRev = unit.NoReverse or nil,
						Drive = unit:DriveState(), Touch = TW.Units.ContactRing(unit),
						Hit = unit.Why == "blocked_world" and Round(unit.BlockHit) or nil, Nz = unit.BlockNz,
						HitClass = unit.Why == "blocked_world" and IsValid(unit.BlockEnt) and unit.BlockEnt:GetClass() or nil,
						HitModel = unit.Why == "blocked_world" and IsValid(unit.BlockEnt) and unit.BlockEnt:GetModel() or nil }
					file.Write("tw_live/stalls.json", util.TableToJSON(out, true))
				end
			end
		end
		if CurTime() > deadline then
			timer.Remove("TW_Stalls")
			if IsValid(host) then host:SendLua('notification.Kill("tw_stalls")') end
		end
	end)
end, nil, "Dev: log every vehicle stall for a while.")

-- tw_live_at x y z [radius]: the solid things standing round a spot -> data/tw_live/at.json.
concommand.Add("tw_live_at", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local pos = Vector(tonumber(args[1]) or 0, tonumber(args[2]) or 0, tonumber(args[3]) or 0)
	local out, hulks = {}, 0
	for _, ent in ipairs(ents.FindInSphere(pos, tonumber(args[4]) or 300)) do
		if ent:IsSolid() and #out < 40 then
			out[#out + 1] = { Class = ent:GetClass(), P = Round(ent:GetPos()), Hulk = ent.TW_Hulk or nil, Unit = ent.TW_Unit and ent.TW_Unit.Id,
				Model = ent:GetModel(), Radius = math.floor(ent:BoundingRadius()), Parent = IsValid(ent:GetParent()) and (ent:GetParent():GetClass() .. " " .. tostring(ent:GetParent():GetName())) or nil, Solid = ent:GetSolid(), Kids = table.Count(ent:GetChildren()) }
		end
	end
	for _, hulk in ipairs(TW.Memory and TW.Memory.Hulks or {}) do if IsValid(hulk.Ent) then hulks = hulks + 1 end end
	file.Write("tw_live/at.json", util.TableToJSON({ Ents = out, Hulks = hulks }, true))
end, nil, "Dev: what stands at a spot.")

-- tw_live_deck x1 y1 x2 y2 z: the surface height every 24 u along a line (what a trace hits, and a 16 u ball), vehicles and
-- people left out -> data/tw_live/deck.json.
concommand.Add("tw_live_deck", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local a = Vector(tonumber(args[1]) or 0, tonumber(args[2]) or 0, tonumber(args[5]) or 0)
	local b = Vector(tonumber(args[3]) or 0, tonumber(args[4]) or 0, a.z)
	local skip = function(e) return not e.TW_Unit and (e:IsWorld() or string.sub(e:GetClass(), 1, 5) == "func_" or e:GetClass() == "prop_dynamic") end
	local out, steps = {}, math.min(80, math.floor(a:Distance(b) / 24))
	for i = 0, steps do
		local p = a + (b - a) * (i / math.max(steps, 1))
		local line = util.TraceLine({ start = p + Vector(0, 0, 120), endpos = p - Vector(0, 0, 200), mask = MASK_SOLID, filter = skip })
		local ball = util.TraceHull({ start = p + Vector(0, 0, 120), endpos = p - Vector(0, 0, 200), mins = Vector(-16, -16, 0), maxs = Vector(16, 16, 1), mask = MASK_SOLID, filter = skip })
		out[#out + 1] = { math.Round(p.x), math.Round(p.y), line.Hit and math.Round(line.HitPos.z) or false, ball.Hit and math.Round(ball.HitPos.z) or false,
			IsValid(line.Entity) and line.Entity:GetClass() or "world" }
	end
	file.Write("tw_live/deck.json", util.TableToJSON(out))
end, nil, "Dev: surface heights along a line.")

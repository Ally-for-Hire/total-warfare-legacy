-- World snapshot for the live overseer (see everything objectively, without screenshots).
-- While tw_live is 1, data/tw_live/world.json is written every WORLD_EVERY s: each side, each settlement and building,
-- each vehicle and each soldier, with the facts the AAA list judges (floating, T-pose, stuck, overturned) measured
-- here rather than guessed from pictures. Read-only: it changes nothing in the world.
local Live = TW.Live
if not Live then return end

local WORLD_EVERY, MAX_SOLDIERS, FLOAT_GAP = 10, 200, 24
local floor = math.floor
local liveCvar = GetConVar("tw_live")
local DownTr = { mask = MASK_SOLID }

local function P(v) return { floor(v.x), floor(v.y), floor(v.z) } end

-- Distance from Pos down to the first solid under it, ignoring Skip (an entity or a list); 2048 when nothing is there.
local function Gap(pos, skip)
	DownTr.start, DownTr.endpos, DownTr.filter = pos + Vector(0, 0, 4), pos - Vector(0, 0, 2048), skip
	local tr = util.TraceLine(DownTr)
	return tr.Hit and floor((tr.Fraction * 2052) - 4) or 2048
end

local function SideName(base) return IsValid(base) and base.GetFactionName and base:GetFactionName() or "?" end

local function Sides()
	local out = {}
	for _, base in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		out[#out + 1] = { Name = SideName(base), Supply = floor(base:GetPoints()), Pos = P(base:GetPos()) }
	end
	return out
end

local TOUCH = 2 -- pieces this close hold each other up
local UNDER = { { 0, 0 }, { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } } -- a piece's bottom centre and corners

local function Touches(a, b)
	return math.abs(a.X - b.X) <= a.HX + b.HX + TOUCH and math.abs(a.Y - b.Y) <= a.HY + b.HY + TOUCH
		and math.abs(a.Z - b.Z) <= a.HZ + b.HZ + TOUCH
end

-- Standing pieces nothing holds up: no ground under them and no chain of touching pieces down to one that has it.
local function Unsupported(ent, st)
	local loose, held = {}, {}
	for _, p in ipairs(st.Pieces) do
		if p.Stage <= st.Stage and p.HP > 0 and not p.Ghost then
			local grounded = false
			for _, c in ipairs(UNDER) do
				-- from the centre, not the bottom: a trace starting under a slope passes through it. Below HZ = buried.
				if Gap(ent:LocalToWorld(Vector(p.X + c[1] * p.HX, p.Y + c[2] * p.HY, p.Z)), ent) - p.HZ <= FLOAT_GAP then grounded = true break end
			end
			local list = grounded and held or loose
			list[#list + 1] = p
		end
	end
	local i = 1
	while held[i] do
		for k = #loose, 1, -1 do
			if Touches(held[i], loose[k]) then held[#held + 1] = table.remove(loose, k) end
		end
		i = i + 1
	end
	return #loose
end

local function Buildings(flags)
	local out = {}
	for _, ent in ipairs(ents.FindByClass("tw_structure")) do
		local st = ent.GetStructure and ent:GetStructure()
		local solid = ent:GetSolid() ~= SOLID_NONE -- a plan has nothing built yet, so nothing that could float
		local row = { Ent = ent:EntIndex(), Kind = st and st.Kind, Stage = st and TW.Structure and TW.Structure.StageName(st),
			Pos = P(ent:GetPos()), Solid = solid, Drop = st and st.Drop, Style = st and st.Style, Yaw = floor(ent:GetAngles().y) }
		if solid and st and st.Pieces then
			row.Unsupported = Unsupported(ent, st)
			if row.Unsupported > 0 then flags.FloatingBuildings = flags.FloatingBuildings + 1 end
		end
		out[#out + 1] = row
	end
	return out
end

local function Vehicles(flags)
	local out = {}
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		local plate = unit.Alive and unit.Baseplate
		if IsValid(plate) then
			local up = plate:GetUp().z
			local row = { Name = unit.Entry and unit.Entry.Name, Side = SideName(unit.Base), Pos = P(plate:GetPos()),
				Speed = floor(plate:GetVelocity():Length()), Why = unit.Why, Moving = unit.Moving and true or false,
				Stuck = unit.StuckTotal, Stalled = unit.Stalled and true or nil, Hopeless = (unit.Hopeless or 0) >= (TW.Units and TW.Units.Meta and TW.Units.Meta.HOPE_TRIES or math.huge) or nil,
				AtHome = unit.AtHome and true or nil, Vet = unit.VetLevel, Upright = floor(up * 100) / 100 }
			-- Why a unit does or does not fall back (sv_unit.lua Unit:SlowRetreat): health, the retreat threshold, its order, the
			-- main gun's crate rounds (nil = a crate reported no count, which OutOfAmmo reads as not empty) and the verdict.
			row.Health = unit.Health and math.Round(unit.Health, 2)
			row.RetreatAt = unit.Diff and unit.Diff.Retreat
			row.Order = unit.Order and unit.Order.Type or nil
			if IsValid(unit.Gun1) and TW.ACFEach then
				local rounds, unknown = 0, false
				TW.ACFEach(unit.Gun1, "Crates", function(crate) local n = tonumber(crate.Amount) if n then rounds = rounds + n else unknown = true end end)
				row.Rounds, row.AmmoUnknown, row.GunState = not unknown and rounds or nil, unknown or nil, unit.Gun1.State
			end
			row.OutOfAmmo = unit.OutOfAmmo and unit:OutOfAmmo() or nil
			if up < 0.3 then flags.Overturned = flags.Overturned + 1 end
			if (unit.StuckTotal or 0) > 0 and not unit.Moving then flags.StuckVehicles = flags.StuckVehicles + 1 end
			out[#out + 1] = row
		end
	end
	return out
end

-- T-pose is judged by sequence name: some models name sequence 0 "idle".
local function OrderName(order)
	if type(order) ~= "table" then return order ~= nil and tostring(order) or nil end
	return order.Kind or order.Type or order.Name or "order"
end

local function Soldiers(flags)
	local out, squads = {}, {}
	for _, s in ipairs(ents.FindByClass("tw_soldier")) do
		if #out >= MAX_SOLDIERS then flags.SoldiersCut = true break end
		local squad = s.TW_Squad
		local seqName = s:GetSequenceName(s:GetSequence()) or "?"
		local wep = s.GetActiveWeapon and s:GetActiveWeapon()
		local vel = s:GetVelocity()
		local row = { Ent = s:EntIndex(), Side = squad and SideName(squad.Base) or "none", Role = squad and squad.Role,
			Order = squad and OrderName(squad.Order), Pos = P(s:GetPos()), HP = s:Health(), Seq = seqName,
			Wep = IsValid(wep) and wep:GetClass() or nil, Speed = floor(vel:Length()), Far = s.TW_Far and true or nil,
			Gap = Gap(s:GetPos(), s) }
		if s.TW_Far then -- not animated: how close is the nearest living human (a soldier a player can see must never be Far)
			local best = math.huge
			for _, ply in ipairs(player.GetHumans()) do
				if ply:Alive() then best = math.min(best, ply:GetPos():Distance(s:GetPos())) end
			end
			row.NearHuman = best < math.huge and floor(best) or nil
			row.Cycle = math.Round(s:GetCycle(), 3) -- moves between snapshots when the animation steps
			if best < 6000 then flags.FarNearHuman = (flags.FarNearHuman or 0) + 1 end
		end
		if row.Speed > 40 then -- facing against moving (skating sideways) and whether the model steers its legs by move_yaw
			local face = s:GetAngles().y
			local moveYaw = vel:Angle().y
			row.Skew = floor(math.abs(math.AngleDifference(moveYaw, face)))
			row.MoveYaw = s:LookupPoseParameter("move_yaw") >= 0 and floor(s:GetPoseParameter("move_yaw")) or nil
			row.MoveX = s:LookupPoseParameter("move_x") >= 0 or nil
		end
		local low = string.lower(seqName)
		if seqName == "?" or low:find("ragdoll") or low:find("reference") then row.TPose = true flags.TPose = flags.TPose + 1 end
		if row.Gap > FLOAT_GAP and math.abs(vel.z) < 20 and not IsValid(s:GetParent()) then
			row.Floating = true
			flags.FloatingSoldiers = flags.FloatingSoldiers + 1
			-- What holds him up and what is over him: under the terrain, the hit above is world from below (displacement).
			local up = util.TraceLine({ start = s:GetPos() + Vector(0, 0, 8), endpos = s:GetPos() + Vector(0, 0, 400), mask = MASK_SOLID, filter = s })
			row.Above = up.Hit and { D = floor(up.Fraction * 392), World = up.HitWorld or nil, Class = IsValid(up.Entity) and up.Entity:GetClass() or nil, Start = up.StartSolid or nil } or nil
			row.OnGround = s.loco and s.loco:IsOnGround() or nil
			local inf, p = TW.Infantry, s:GetPos() -- what the world guard (sv_world.lua) sees: under terrain, in world, last good
			row.Guard = { Under = inf and inf.UnderTerrain and inf.UnderTerrain(p.x, p.y, p.z + 16) or false,
				InWorld = util.IsInWorld(p + Vector(0, 0, 16)), LastGood = s.TW_LastGood and P(s.TW_LastGood) or nil,
				Listed = (function() for _, sq in ipairs(inf and inf.All and inf.All() or {}) do for _, m in ipairs(sq.Members or {}) do if m == s then return true end end end return false end)() }
			local ground = s.GetGroundEntity and s:GetGroundEntity()
			row.On = IsValid(ground) and ground:GetClass() or (ground == game.GetWorld() and "world" or nil)
		end
		if s.TW_Moving and low:find("^idle") then -- moving with a standing sequence: why (model, wanted act, does the model have it)
			local act = s.CurAct
			row.Slide = { Model = s:GetModel(), Act = act, ActName = act and isfunction(util.GetActivityNameByID) and util.GetActivityNameByID(act) or nil,
				HasSeq = act and s:SelectWeightedSequence(act) or nil, Kind = s.Wep and s.Wep.Act, Ride = s.TW_Ride and true or nil, Far = s.TW_Far and true or nil }
			flags.Sliding = (flags.Sliding or 0) + 1
		end
		if not squad then flags.Orphans = flags.Orphans + 1 end
		if squad then squads[squad] = true end
		out[#out + 1] = row
	end
	return out, table.Count(squads)
end

function Live.World()
	local flags = { FloatingBuildings = 0, FloatingSoldiers = 0, TPose = 0, Overturned = 0, StuckVehicles = 0, Orphans = 0 }
	local world = { T = floor(CurTime()), Map = game.GetMap(), Sides = Sides(),
		Colony = TW.Colony and TW.Colony.Stats and TW.Colony.Stats() or nil }
	for i, s in ipairs(TW.Colony and TW.Colony.All or {}) do -- where each settlement is and why its last placement went so
		local row = world.Colony and world.Colony.List and world.Colony.List[i]
		if row then
			row.Side, row.Pos, row.Tried = SideName(s.Side), { floor(s.X), floor(s.Y), floor(s.Z) }, s.Tried
			local w = TW.Ways -- the floor under the centre, as Candidates' FloorAt sees it: nodes near, blocked, home found
			if w and w.Ready and w.Cols then
				local sp, nodes, blocked, near = w.Spacing, 0, 0, 0
				local gx, gy = floor(s.X / sp + 0.5), floor(s.Y / sp + 0.5)
				for dx = -2, 2 do for dy = -2, 2 do
					for _, n in ipairs(w.Cols[w.ColKey(gx + dx, gy + dy)] or {}) do
						nodes = nodes + 1
						local dz = w.Pos[n].z - s.Z
						if dz < w.LOOSE_ABOVE and dz > -w.LOOSE_BELOW then near = near + 1 end
						if w.Blocked[n] then blocked = blocked + 1 end
					end
				end end
				row.Floor = { Nodes = nodes, NearZ = near, Blocked = blocked, Home = w.Nearest(Vector(s.X, s.Y, s.Z), 2, true) ~= nil }
				if TW.Nav and TW.Nav.GridGround then -- the ground the flood would start from at the centre, or why not
					local g, why = TW.Nav.GridGround(s.X, s.Y, s.Z + 300, s.Z - 600)
					row.Floor.Ground, row.Floor.GroundWhy = g and floor(g.z) or nil, why
				end
			end
		end
	end
	world.Buildings = Buildings(flags)
	world.Vehicles = Vehicles(flags)
	world.Soldiers, world.Squads = Soldiers(flags)
	world.Flags = flags
	return world
end

timer.Create("TW_LiveWorld", WORLD_EVERY, 0, function()
	if not (liveCvar and liveCvar:GetBool()) then return end
	file.CreateDir("tw_live")
	file.Write("tw_live/world.json", util.TableToJSON(Live.World(), true))
end)

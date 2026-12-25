-- The truth, level 1 (dev/FOUNDATIONS.md): what the engine gives each pillar, read as plain numbers and strings.
-- Nothing here decides anything; level 2 (what TW knows, sv_know.lua) is built on these getters. TW's soldiers report
-- their own shots, hits and deaths (T.Shot, T.Hit, T.Died from tw_soldier.lua): a shared hook can be cut off by any
-- addon's hook that returns a value first, TW's own code cannot.
-- The hooks are kept for everything else (players, other NPCs); they only append and never return a value.
TW = TW or {}
TW.Truth = TW.Truth or {}
local T = TW.Truth

-- A ring keeps the last N happenings as columns (time, x, y, z, a, b, c), so nothing is allocated per happening once
-- full. Push returns the slot it wrote.
function T.Ring(n) return { N = n, Head = 0, Count = 0, T = {}, X = {}, Y = {}, Z = {}, A = {}, B = {}, C = {} } end
function T.Push(r, t, x, y, z, a, b, c)
	local i = r.Head % r.N + 1
	if not r.C then r.C = {} end -- a ring kept across a reload from before the c column
	r.Head, r.Count = i, math.min(r.Count + 1, r.N)
	r.T[i], r.X[i], r.Y[i], r.Z[i], r.A[i], r.B[i], r.C[i] = t, x, y, z, a, b, c
	return i
end
--- The ring's rows, oldest first, as plain tables (for reports; never in a hot path).
function T.Rows(r)
	local rows, first = {}, r.Count < r.N and 1 or r.Head % r.N + 1
	for k = 0, r.Count - 1 do
		local i = (first + k - 1) % r.N + 1
		rows[#rows + 1] = { t = r.T[i], x = r.X[i], y = r.Y[i], z = r.Z[i], a = r.A[i], b = r.B[i], c = type(r.C[i]) == "number" and r.C[i] or nil }
	end
	return rows
end

T.Noise = T.Noise or T.Ring(256) -- shots and blasts: where (a = class, b = side or "player", c = the shooter)
T.Damage = T.Damage or T.Ring(256) -- damage taken: where it landed (a = target class, b = amount)
T.Deaths = T.Deaths or T.Ring(256) -- deaths: where (a = victim class, b = side or "player")

-- What TW knows (sv_know.lua) is told of each happening as it is recorded: Listener(ring, slot).
local function Tell(r, i) if T.Listener then T.Listener(r, i) end end
local function SideOf(ent)
	if ent:IsPlayer() then return "player" end
	local base = ent.TW_Base
	return IsValid(base) and base.GetFactionName and base:GetFactionName() or ent:GetClass()
end

--- A TW soldier fired from src (tw_soldier.lua, after FireBullets).
function T.Shot(ent, src)
	local x, y, z = src:Unpack()
	Tell(T.Noise, T.Push(T.Noise, CurTime(), x, y, z, ent:GetClass(), SideOf(ent), ent))
end
--- One of its bullets hit (the bullet's Callback: the trace's exact hit position).
function T.Hit(target, hitPos, amount)
	local x, y, z = hitPos:Unpack()
	Tell(T.Damage, T.Push(T.Damage, CurTime(), x, y, z, IsValid(target) and target:GetClass() or "world", amount))
end
--- Someone died where he stood.
function T.Died(victim)
	if not IsValid(victim) then return end
	local x, y, z = victim:GetPos():Unpack()
	Tell(T.Deaths, T.Push(T.Deaths, CurTime(), x, y, z, victim:GetClass(), SideOf(victim), victim))
end
T.Cost = T.Cost or T.Ring(120) -- once a second: Lua heap KB (x), edicts (y), worst tick interval ms (z)
for _, r in ipairs({ T.Noise, T.Damage, T.Deaths, T.Cost }) do r.C = r.C or {} end -- rings kept from before the c column

if SERVER then
	-- Hearing and gunfire: every bullet fired through FireBullets, by anyone.
	hook.Add("EntityFireBullets", "TW_Truth", function(ent, data)
		local src = data and data.Src
		if not src or not IsValid(ent) or ent:GetClass() == "tw_soldier" then return end -- TW's own report themselves
		T.Shot(ent, src)
	end)
	-- Bodies: where damage landed; a blast is also a noise.
	-- Blasts are noise; damage from anything but a TW bullet (which reports its own hit) is recorded where it landed.
	hook.Add("EntityTakeDamage", "TW_Truth", function(target, dmg)
		local x, y, z = dmg:GetDamagePosition():Unpack()
		if dmg:IsExplosionDamage() then Tell(T.Noise, T.Push(T.Noise, CurTime(), x, y, z, "blast", "blast")) end
		local attacker = dmg:GetAttacker()
		if dmg:IsBulletDamage() and IsValid(attacker) and attacker:GetClass() == "tw_soldier" then return end
		Tell(T.Damage, T.Push(T.Damage, CurTime(), x, y, z, IsValid(target) and target:GetClass() or "world", dmg:GetDamage()))
	end)
	hook.Add("OnNPCKilled", "TW_Truth", function(npc) if npc:GetClass() ~= "tw_soldier" then T.Died(npc) end end)
	hook.Add("PlayerDeath", "TW_Truth", function(ply) T.Died(ply) end)

	-- Cost: the worst gap between two ticks in each second, the heap and the edicts, once a second.
	local last, worst = SysTime(), 0
	hook.Add("Tick", "TW_Truth", function()
		local now = SysTime()
		if now - last > worst then worst = now - last end
		last = now
	end)
	timer.Create("TW_Truth_Cost", 1, 0, function()
		T.Push(T.Cost, CurTime(), collectgarbage("count"), ents.GetEdictCount(), worst * 1000, nil, nil)
		worst = 0
	end)
end

--- Players: eye, aim and the navmesh area under each (0 when there is none).
function T.Players()
	local out = {}
	for _, ply in ipairs(player.GetHumans()) do
		local ex, ey, ez = ply:GetShootPos():Unpack()
		local ax, ay, az = ply:GetAimVector():Unpack()
		local area = navmesh.GetNavArea(ply:GetPos(), 128)
		out[#out + 1] = { Id = ply:UserID(), Eye = { ex, ey, ez }, Aim = { ax, ay, az }, Area = area and area:GetID() or 0 }
	end
	return out
end

-- A soldier's eye is 60 u over its feet: the height its own shots start from (EYE in tw_soldier.lua). EyePos() on a
-- tw_soldier reads 36, the middle of its box, so it is not used.
T.EYE = 60

--- Minds: each TW soldier's eye.
function T.Minds()
	local out = {}
	for _, ent in ipairs(ents.FindByClass("tw_soldier")) do
		local x, y, z = ent:GetPos():Unpack()
		out[#out + 1] = { Eye = { x, y, z + T.EYE } }
	end
	return out
end

--- Map: the world's bounds and what the navmesh carries (areas, and how many of a sample have a visible-area list).
function T.Map(sample)
	local mins, maxs = game.GetWorld():GetModelBounds()
	local areas = navmesh.IsLoaded() and navmesh.GetAllNavAreas() or {}
	local withVis, visTotal, step = 0, 0, math.max(1, math.floor(#areas / (sample or 50)))
	for i = 1, #areas, step do
		local n = #areas[i]:GetVisibleAreas()
		if n > 0 then withVis = withVis + 1 visTotal = visTotal + n end
	end
	local sampled = #areas > 0 and math.ceil(#areas / step) or 0
	return { Name = game.GetMap(), Mins = { mins:Unpack() }, Maxs = { maxs:Unpack() }, NavAreas = #areas,
		VisSampled = sampled, VisWithList = withVis, VisAverage = withVis > 0 and visTotal / withVis or 0 }
end

--- The surface under a point: its material name ("**displacement**" for terrain, "**studio**" for a prop).
function T.Surface(x, y, z)
	local tr = util.TraceLine({ start = Vector(x, y, z + 8), endpos = Vector(x, y, z - 256), mask = MASK_SOLID_BRUSHONLY })
	return tr.Hit and tr.HitTexture or nil
end

--- Install: mounted games, SProps, the optional modules (each registered provider and whether its mod is installed: the
--- engine names no mod, sv_providers.lua), Workshop addons, the edict count and the tick.
function T.Install()
	local games, addons, providers = {}, 0, {}
	for _, def in ipairs(TW.Providers and TW.Providers.List or {}) do providers[def.Name] = TW.Providers.Available(def.Name) end
	for _, g in ipairs(engine.GetGames()) do if g.mounted then games[#games + 1] = g.folder end end
	for _, a in ipairs(engine.GetAddons()) do if a.mounted then addons = addons + 1 end end
	local _, spropsDirs = file.Find("models/sprops/*", "GAME")
	return { Games = games, SProps = #spropsDirs > 0, SPropsDirs = #spropsDirs, Providers = providers, Addons = addons,
		Edicts = ents.GetEdictCount(), EdictLimit = 8192, TickMs = engine.TickInterval() * 1000, MaxPlayers = game.MaxPlayers() }
end

--- Bodies: TW's fighters in the world now, and their health.
function T.Bodies()
	local n, hp = 0, 0
	for _, ent in ipairs(ents.FindByClass("tw_soldier")) do n = n + 1 hp = hp + ent:Health() end
	return { Soldiers = n, HealthTotal = hp, DamageSeen = T.Damage.Count }
end

--- Forces: the map and the world's seed (TW's own number, made once per server and kept).
function T.Forces()
	local seed = tonumber(file.Read("tw_truth/seed.txt", "DATA") or "")
	if not seed then
		seed = math.random(1, 2147483646)
		file.CreateDir("tw_truth")
		file.Write("tw_truth/seed.txt", tostring(seed))
	end
	return { Map = game.GetMap(), Seed = seed }
end

--- History: what has been kept on disk, and the happenings seen since load.
function T.History()
	local files = file.Find("tw_bases/maps/*.json", "DATA")
	return { MapFiles = #files, Deaths = T.Deaths.Count, Noise = T.Noise.Count }
end

-- Sight: how far a fighter can pick a target out on this map now. A fighter never shoots at what a player standing in its
-- place could not see: the map's own fog (env_fog_controller) and far clip, bound every engagement.
-- SIGHT_SEEN is the fog share at which a figure is lost in it.
T.SIGHT_SEEN, T.SIGHT_REFRESH = 0.6, 10

--- Sight under a linear fog (on, start, end, densest 0..1) and a far clip (0: none); math.huge when nothing bounds it.
function T.SightOf(on, fogStart, fogEnd, density, farZ, seen)
	local sight = math.huge
	fogStart, fogEnd, density, farZ = tonumber(fogStart) or 0, tonumber(fogEnd) or 0, tonumber(density) or 1, tonumber(farZ) or 0
	seen = seen or T.SIGHT_SEEN
	if on and fogEnd > 0 and density >= T.SIGHT_SEEN then
		fogStart = math.min(fogStart, fogEnd)
		sight = math.max(fogStart + (fogEnd - fogStart) * seen / density, 256)
	end
	if farZ > 0 then sight = math.min(sight, farZ) end
	return sight
end

local SightAt, SightMap, SightHull = -math.huge, math.huge, math.huge
--- This map's sight now (re-read every SIGHT_REFRESH seconds).
function T.Sight()
	local now = CurTime()
	if now - SightAt >= T.SIGHT_REFRESH then
		SightAt, SightMap, SightHull = now, math.huge, math.huge
		local fog = ents.FindByClass("env_fog_controller")[1]
		if IsValid(fog) then
			local function Var(name) return (fog:GetInternalVariable(name)) end
			SightMap = T.SightOf(Var("fogenable") == true, Var("fogstart"), Var("fogend"), Var("fogmaxdensity"), Var("farz"))
			SightHull = T.SightOf(Var("fogenable") == true, Var("fogstart"), Var("fogend"), Var("fogmaxdensity"), Var("farz"), 1)
		end
	end
	return SightMap
end

--- How far a vehicle is made out: to where the fog is at its densest (a figure is lost well before that).
function T.SightBig()
	local near = T.Sight()
	return near == SightMap and SightHull or near
end

return T

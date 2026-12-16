-- Watching the war (TOTAL_WARFARE phase 3, the spectator view): `tw_watch` turns a player into a free camera, `tw_watch
-- next` follows the busiest fight, then the next one, `tw_watch stop` puts them back where they were. A watcher is the
-- same as a player for what is real (far-fight markers near the camera become entities, sv_farfight.lua) but no side
-- fights them (TW.IgnoresPlayer) and they hold no ground (sv_sectors.lua S.Fightable).
TW = TW or {}
local W = TW.Watch or {}
TW.Watch = W
W.FIGHT_RADIUS = 2000 -- hostile fighters this close make a fight
W.SPOTS = 6           -- fights offered in turn
W.SAMPLE = 80         -- most fighters W.Busiest judges (it compares every pair)
W.State = W.State or setmetatable({}, { __mode = "k" }) -- [player] = { Pos, Ang, Spot }

--- Fight spots from Fighters ({ Ent, Pos, Base }): each fighter scored by the hostile fighters within FIGHT_RADIUS, best
--- first, one per area (a spot within the radius of a better one is the same fight). Hostile(a, b) says whether two
--- sides fight. Returns up to SPOTS { Ent, Pos, Score }, none with a score of 0.
function W.Spots(fighters, hostile)
	local r2 = W.FIGHT_RADIUS * W.FIGHT_RADIUS
	local scored = {}
	for _, a in ipairs(fighters) do
		local score = 0
		for _, b in ipairs(fighters) do
			if a.Base ~= b.Base and a.Pos:DistToSqr(b.Pos) <= r2 and hostile(a.Base, b.Base) then score = score + 1 end
		end
		if score > 0 then scored[#scored + 1] = { Ent = a.Ent, Pos = a.Pos, Score = score } end
	end
	table.sort(scored, function(x, y) return x.Score > y.Score end)
	local spots = {}
	for _, cand in ipairs(scored) do
		local apart = true
		for _, spot in ipairs(spots) do if spot.Pos:DistToSqr(cand.Pos) <= r2 then apart = false break end end
		if apart then spots[#spots + 1] = cand end
		if #spots >= W.SPOTS then break end
	end
	return spots
end

-- Every live TW fighter: vehicles (their baseplate), soldiers and legion units.
local function Fighters()
	local out = {}
	for _, unit in ipairs(TW.Units and TW.Units.All() or {}) do
		if unit.Alive and IsValid(unit.Baseplate) and unit.Base then out[#out + 1] = { Ent = unit.Baseplate, Pos = unit.Baseplate:GetPos(), Base = unit.Base } end
	end
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
		for _, npc in ipairs(squad.Members) do
			if IsValid(npc) and npc:Health() > 0 then out[#out + 1] = { Ent = npc, Pos = npc:GetPos(), Base = squad.Base } end
		end
	end
	for base, list in pairs(TW.Legion and TW.Legion.Units or {}) do
		for _, ent in ipairs(list) do if IsValid(ent) then out[#out + 1] = { Ent = ent, Pos = ent:GetPos(), Base = base } end end
	end
	return out
end

local function Hostile(a, b) return a ~= b and (not TW.BasesHostile or TW.BasesHostile(a, b)) end

--- The busiest fight ({ Ent, Pos, Score }), then every spot, among Fighters (default: every live TW fighter), judged on at most SAMPLE of
--- them spread evenly, so a timer can ask often; nil when nobody is fighting.
function W.Busiest(fighters, hostile)
	fighters = fighters or Fighters()
	local step, sample = math.max(1, math.ceil(#fighters / W.SAMPLE)), {}
	for i = 1, #fighters, step do sample[#sample + 1] = fighters[i] end
	local spots = W.Spots(sample, hostile or Hostile)
	return spots[1], spots
end

function W.Start(ply)
	if W.State[ply] then return end
	W.State[ply] = { Pos = ply:GetPos(), Ang = ply:EyeAngles(), Spot = 0 }
	ply:Spectate(OBS_MODE_ROAMING)
	ply:ChatPrint("[TW] Watching. tw_watch next follows a fight, tw_watch stop returns you here.")
end

function W.Stop(ply)
	local state = W.State[ply]
	if not state then return end
	W.State[ply] = nil
	ply:UnSpectate()
	ply:Spawn()
	ply:SetPos(state.Pos)
	ply:SetEyeAngles(state.Ang)
end

--- Follows the next fight (best first, round in turn); a free camera when nothing is being fought.
function W.Next(ply)
	W.Start(ply)
	local state = W.State[ply]
	local spots = W.Spots(Fighters(), Hostile)
	if #spots == 0 then
		ply:Spectate(OBS_MODE_ROAMING)
		ply:ChatPrint("[TW] No fighting right now: free camera.")
		return
	end
	state.Spot = state.Spot % #spots + 1
	local spot = spots[state.Spot]
	ply:Spectate(OBS_MODE_CHASE)
	ply:SpectateEntity(spot.Ent)
	ply:ChatPrint(string.format("[TW] Fight %d of %d: %d enemies close.", state.Spot, #spots, spot.Score))
end

-- Any spawn ends watching (the gamemode's own respawn too), so no stale watch puts a player back somewhere later.
hook.Add("PlayerSpawn", "TW_WatchEnd", function(ply) W.State[ply] = nil end)

concommand.Add("tw_watch", function(ply, _, args)
	if not IsValid(ply) or not TW.Allowed(ply, "edit") then return end
	local word = args[1]
	if word == "next" then W.Next(ply)
	elseif word == "stop" or (word == nil and W.State[ply]) then W.Stop(ply)
	else W.Start(ply) end
end, nil, "Dev: watch the war: tw_watch (free camera, again to stop), tw_watch next (follow the next fight), tw_watch stop")

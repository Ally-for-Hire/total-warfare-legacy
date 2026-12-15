-- The twin-war recorder (dev/tools/speed.py copies it into its own server clone; never part of the mod). A bot presses
-- "Start a war" once the map is ready, the time scale is set at that moment, and everything is counted in game time, so a
-- war at 1x and the same war faster can be compared line by line. -> data/tw_speed/result.json
if not SERVER then return end
local DIR = "tw_speed"
file.CreateDir(DIR)
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
local SPEED, DURATION, SEED = Job.speed or 1, Job.duration or 600, Job.seed or 1
math.randomseed(SEED)

local Out = { speed = SPEED, seed = SEED, map = game.GetMap(), firsts = {}, supply = {}, vehicles = {}, squads = {}, dead = {},
	wrecks = {}, takes = {}, rows = {}, errors = {}, jobs_slow = {} }
local Start, StartReal, Done
local Ticks, LastReal, Gaps, Peak, Stalls, HeapPeak = 0, nil, {}, 0, 0, 0
local Purse = {}

local function Now() return CurTime() - Start end
local function First(name) if Start and not Out.firsts[name] then Out.firsts[name] = math.Round(Now(), 1) end end
local function Side(base) return IsValid(base) and base.GetFactionName and base:GetFactionName() or "?" end
local function Add(t, key, n) t[key] = (t[key] or 0) + (n or 1) end
local function SideOfEnt(e)
	if not IsValid(e) then return nil end
	if e.TW_Squad and IsValid(e.TW_Squad.Base) then return Side(e.TW_Squad.Base), e.TW_Squad.Base end
	if e.TW_Unit and IsValid(e.TW_Unit.Base) then return Side(e.TW_Unit.Base), e.TW_Unit.Base end
	local owner = e.GetOwner and e:GetOwner()
	if IsValid(owner) and owner ~= e and owner.TW_Squad and IsValid(owner.TW_Squad.Base) then return Side(owner.TW_Squad.Base), owner.TW_Squad.Base end
end

hook.Add("OnLuaError", "TWSpeed", function(err, _, stack)
	local key = tostring(err) .. (stack and stack[1] and (" @ " .. tostring(stack[1].File) .. ":" .. tostring(stack[1].Line)) or "")
	Out.errors[key:sub(1, 300)] = (Out.errors[key:sub(1, 300)] or 0) + 1
end)
hook.Add("EntityTakeDamage", "TWSpeed", function(target, dmg)
	if not Start or Out.firsts.hit then return end
	local a, b = SideOfEnt(dmg:GetAttacker()), SideOfEnt(target)
	if a and b and a ~= b then First("hit") end
end)
hook.Add("TW_NPCKilled", "TWSpeed", function(npc)
	if not Start then return end
	local side = SideOfEnt(npc)
	if side then First("kill") Add(Out.dead, side) end
end)
hook.Add("TW_UnitDied", "TWSpeed", function(unit) if Start and unit then First("wreck") Add(Out.wrecks, Side(unit.Base)) end end)
hook.Add("TW_UnitReady", "TWSpeed", function(unit) if Start and unit then First("vehicle") Add(Out.vehicles, Side(unit.Base)) end end)
hook.Add("TW_SquadSpawned", "TWSpeed", function(squad) if Start and squad then First("squad") Add(Out.squads, Side(squad.Base)) end end)
hook.Add("TW_RegionTaken", "TWSpeed", function(_, base) if Start then Add(Out.takes, Side(base)) end end)
-- the opening claim of neutral ground happens in the first second; a capture is ground taken from somebody
hook.Add("TW_RegionLost", "TWSpeed", function() if Start then First("capture") end end)
hook.Add("TW_DayEnded", "TWSpeed", function(winner) First("end") Out.winner = tostring(winner) end)

local function Shares()
	local out = {}
	for _, base in ipairs(TW.ActiveBases()) do
		out[Side(base)] = TW.Sectors and TW.Sectors.Share and math.Round(TW.Sectors.Share(base), 3) or 0
	end
	return out
end

local function Totals(t)
	local n = 0
	for _, v in pairs(t) do n = n + v end
	return n
end

local function Percentile(p)
	local total, run = 0, 0
	for _, n in pairs(Gaps) do total = total + n end
	for ms = 0, 1000 do
		run = run + (Gaps[ms] or 0)
		if run >= total * p then return ms end
	end
	return 1000
end

local function Finish(why)
	if Done then return end
	Done = true
	game.SetTimeScale(1)
	Out.why, Out.seconds = why, Start and Now() or 0
	Out.real = StartReal and SysTime() - StartReal or 0
	Out.game_per_real = Out.real > 0 and Out.seconds / Out.real or 0
	Out.ticks, Out.gap_p99, Out.gap_peak, Out.stalls, Out.heap_mb = Ticks, Start and Percentile(0.99) or 0, Peak, Stalls, HeapPeak / 1024
	if Start then Out.shares = Shares() end
	for _, slow in ipairs(TW and TW.JobSlow or {}) do Out.jobs_slow[#Out.jobs_slow + 1] = slow end
	if not Out.winner and Out.shares then
		local best, share = "none", 0
		for side, v in pairs(Out.shares) do if v > share then best, share = side, v end end
		Out.leader = best
	end
	file.Write(DIR .. "/result.json", util.TableToJSON(Out, true))
	file.Write(DIR .. "/done.txt", why)
end

hook.Add("Tick", "TWSpeed", function()
	if not Start or Done then return end
	local now = SysTime()
	Ticks = Ticks + 1
	if LastReal then
		local ms = (now - LastReal) * 1000
		local bin = math.min(math.floor(ms), 1000)
		Gaps[bin] = (Gaps[bin] or 0) + 1
		if ms > Peak then Peak = ms end
		if ms > 100 then Stalls = Stalls + 1 end
	end
	LastReal = now
end)

local function Sample()
	-- supply earned: every rise of a side's purse (income, salvage, plunder), sampled twice a game second
	for _, base in ipairs(TW.ActiveBases()) do
		local side, points = Side(base), base:GetPoints()
		if Purse[side] and points > Purse[side] then Add(Out.supply, side, points - Purse[side]) end
		Purse[side] = points
	end
	HeapPeak = math.max(HeapPeak, collectgarbage("count"))
	local t = Now()
	if t >= (#Out.rows + 1) * 60 then
		Out.rows[#Out.rows + 1] = { t = math.Round(t), shares = Shares(), dead = Totals(Out.dead), wrecks = Totals(Out.wrecks),
			vehicles = Totals(Out.vehicles), squads = Totals(Out.squads), supply = Totals(Out.supply), sys = math.Round(SysTime() - StartReal, 1) }
		local buying = {}
		for _, base in ipairs(TW.ActiveBases()) do
			local state = base.TWState or {}
			buying[#buying + 1] = { side = base:GetFactionName(), purse = math.floor(base:GetPoints()), why = state.ProduceWhy, pending = state.Pending, error = state.LastError }
		end
		Out.rows[#Out.rows].buying = buying
		Out.rows[#Out.rows].fleet = { none = TW.Quota.NoVehicles(), cap = TW.Quota.GlobalCap(), drivable = TW.MapVehicles, scale = TW.MapScale, active = TW.ActiveBases()[1] and TW.ActiveBases()[1]:GetBaseActive(), designing = TW.JobRunning("foundry_v2"), library = table.Count(TW.Vehicles.Library) }
		file.Write(DIR .. "/progress.txt", string.format("war %.0f", t))
	end
	if t >= DURATION then Finish("duration") end
end

local function Begin()
	local bot = player.GetBots()[1]
	if not IsValid(bot) then return Finish("no bot") end
	math.randomseed(SEED)
	bot:SetNoTarget(true)
	bot:Spectate(OBS_MODE_ROAMING)
	local made = TW.War.Start(bot, { sides = 2 })
	if not made or #TW.ActiveBases() < 2 then return Finish("war did not start") end
	Start, StartReal = CurTime(), SysTime()
	game.SetTimeScale(SPEED)
	for _, base in ipairs(TW.ActiveBases()) do Purse[Side(base)] = base:GetPoints() end
	timer.Create("TWSpeedSample", 0.5, 0, function()
		local ok, err = pcall(Sample)
		if not ok then Out.errors["probe: " .. tostring(err)] = 1 Finish("probe error") end
	end)
	file.Write(DIR .. "/started.txt", "1")
end

hook.Add("InitPostEntity", "TWSpeed", function()
	-- as the other harnesses do: the spectator is a bot, so no human is required, and vehicle pastes get room
	RunConsoleCommand("tw_min_players", "0")
	for _, kind in ipairs({ "props", "sents", "constraints", "ropes", "wheels", "thrusters", "vehicles" }) do RunConsoleCommand("sbox_max" .. kind, "100000") end
	local waited = 0
	timer.Create("TWSpeedBoot", 1, 0, function()
		waited = waited + 1
		file.Write(DIR .. "/progress.txt", "boot " .. waited)
		if not (TW and TW.War and TW.Nav) then return end
		if not IsValid(player.GetBots()[1]) then
			if waited > 3 and waited % 5 == 4 then RunConsoleCommand("bot") end
			return
		end
		-- war starts once the map's preload jobs are done, so no run begins with a different backlog; tank designs run on into
		-- the war here as in a player's game
		local busy = false
		for _, preload in ipairs(TW.PRELOADS or {}) do if preload[1] ~= "foundry_v2" and TW.Jobs[preload[1]] then busy = true end end
		Out.boot = waited
		if waited < 60 or (busy and waited < 600) or (not TW.Nav.Ready and waited < 600) then return end
		timer.Remove("TWSpeedBoot")
		Begin()
	end)
end)

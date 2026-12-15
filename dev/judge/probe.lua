-- The judge's recorder. run.py copies this into its own server clone; it is never part of the mod, and builders do not
-- edit it. It starts a war the way a player does, then records what the engine says happened: shots and what they hit,
-- where everyone was, hitches and errors. It trusts nothing the mod logs about itself.
if not SERVER then return end
local DIR = "tw_judge"
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
local DURATION, SIDES, SEED = Job.duration or 600, Job.sides or 2, Job.seed or 1
local SAMPLE, MAXSHOTS, BULLETHITCH = 5, 200000, 0.05
local Shots, Pending, Lines, Errors, Hitches, Frames = 0, {}, {}, {}, {}, 0
local Start, Last, Done
local StartReal
local Scatters = 0
local Wounds = 0 -- every bullet wound on a living body, matched to a shot or not: the cross-check on hits

file.CreateDir(DIR)
local function Out(name, row) file.Append(DIR .. "/" .. name, row .. "\n") end
local function Beat(text) file.Write(DIR .. "/progress.txt", text) end

local function Err(msg)
	msg = tostring(msg)
	Errors[msg] = (Errors[msg] or 0) + 1
end
hook.Add("OnLuaError", "TWJudge", function(err, realm, stack) Err(err .. (stack and stack[1] and (" @ " .. tostring(stack[1].File) .. ":" .. tostring(stack[1].Line)) or "")) end)

local function Living(e) return e:IsPlayer() or e:IsNPC() or e:IsNextBot() end

-- The body aimed at: the nearest one the aim line passes, by the smallest miss angle.
local W = Vector(8, 8, 8)
local function AimedAt(shooter, src, dir)
	local best, bestMiss, bestDist
	for _, e in ipairs(ents.FindAlongRay(src, src + dir * 8192, -W, W)) do
		if e ~= shooter and IsValid(e) and Living(e) and e:Health() > 0 then
			local rel = e:WorldSpaceCenter() - src
			local dist, ahead = rel:Length(), rel:Dot(dir)
			if ahead > 1 then
				local mins, maxs = e:WorldSpaceAABB()
				local miss = math.max(0, (rel - dir * ahead):Length() - (maxs.x - mins.x) * 0.5) / dist
				if not best or miss < bestMiss or (miss == bestMiss and dist < bestDist) then best, bestMiss, bestDist = e, miss, dist end
			end
		end
	end
	return best
end

local function Close()
	local waiting = Pending
	Pending = {}
	for _, r in ipairs(waiting) do
		Lines[#Lines + 1] = string.format("%.2f\t%s\t%.0f\t%.2f\t%.4f\t%d\t%d", r.t, r.who, r.range, r.seen, r.p, r.hit and 1 or 0, r.struck and 1 or 0)
	end
end

local Latest -- the shot the hooks just recorded, for the trace callback
local function Shot(ent, data)
	Latest = nil
	if Shots >= MAXSHOTS or not Start or not data.Src or not data.Dir or not IsValid(ent) then return end
	local shooter = IsValid(data.Attacker) and data.Attacker or ent
	if not Living(shooter) then shooter = shooter:GetOwner() end
	if not IsValid(shooter) or not Living(shooter) then return end
	local dir = (shooter.TW_AimDir or data.Dir):GetNormalized() -- under SourceTV the soldier draws his own spread (tw_soldier.lua)
	local own = shooter.TW_AimSpread
	local target = AimedAt(shooter, data.Src, dir)
	if not target then return end
	local p, seen = -1, -1 -- -1 = the mod offers no prediction
	if TW.Predict and TW.Predict.Hit then
		local ok, a, b = pcall(TW.Predict.Hit, data.Src, dir, own or data.Spread and data.Spread.x or 0, own or data.Spread and data.Spread.y or 0, data.Num or 1, target, shooter)
		if ok then p, seen = tonumber(a) or -1, tonumber(b) or -1 else Err("Predict.Hit: " .. tostring(a)) end
	end
	Shots = Shots + 1
	if #Pending == 0 then timer.Simple(0, Close) end
	Latest = { t = CurTime() - Start, who = shooter:GetClass(), shooter = shooter, target = target,
		range = data.Src:Distance(target:WorldSpaceCenter()), seen = seen, p = p }
	Pending[#Pending + 1] = Latest
end

-- Second witness for a hit, independent of damage: where the engine's own bullet trace lands. Runs after every hook.
local function Traced()
	local base = GAMEMODE.EntityFireBullets
	GAMEMODE.EntityFireBullets = function(gm, ent, data)
		local ret, rec, old = base(gm, ent, data), Latest, data.Callback
		Latest = nil
		if ret == false or not rec then return ret end
		local man = rec.shooter
		local aim, spread = (man.TW_AimDir or data.Dir):GetNormalized(), man.TW_AimSpread or data.Spread and data.Spread.x or 0
		data.Callback = function(attacker, tr, dmg)
			if Scatters < 400 and spread > 0 and tr.Normal then -- proof the engine scatters: offset inside the cone
				Scatters = Scatters + 1
				local off = (tr.Normal - aim) / spread
				Out("scatter.txt", string.format("%.3f\t%.3f", off:Dot(aim:Angle():Right()), off:Dot(aim:Angle():Up())))
			end
			if tr.Entity == rec.target then rec.struck = true end
			if old then return old(attacker, tr, dmg) end
		end
		return true
	end
end

local function Damaged(target, dmg)
	if not dmg:IsBulletDamage() then return end
	if Living(target) then Wounds = Wounds + 1 end
	local attacker = dmg:GetAttacker()
	for _, r in ipairs(Pending) do
		if r.target == target and r.shooter == attacker then r.hit = true end
	end
end

-- Ground truth for who is where: every living non-player body and every ACF engine (one per vehicle).
local function Sample()
	local t = CurTime() - Start
	local rows = {}
	for _, e in ipairs(ents.GetAll()) do
		local kind = (e:IsNPC() or e:IsNextBot()) and e:Health() > 0 and "body" or (e:GetClass() == "acf_engine" and "vehicle")
		if kind then
			local p = e:GetPos()
			local wet = kind == "body" and bit.band(util.PointContents(p + Vector(0, 0, 16)), CONTENTS_WATER) ~= 0
			rows[#rows + 1] = string.format("%.0f\t%s\t%d\t%d\t%d\t%d\t%d\t%s", t, kind, e:EntIndex(), p.x, p.y, p.z, wet and 1 or 0, e:GetClass())
		end
	end
	if #rows > 0 then Out("positions.txt", table.concat(rows, "\n")) end
	local purse = {} -- per base: time, base, points, vehicle price it saves for, held for its first vehicle, works fund
	for _, b in ipairs(ents.FindByClass("tw_base")) do
		local state = b.TWState or {}
		purse[#purse + 1] = string.format("%.0f\t%d\t%d\t%d\t%d\t%d", t, b:EntIndex(), b:GetPoints(), state.SavingFor or 0, state.VehicleReserve or 0, state.WorksFund or 0)
	end
	if #purse > 0 then Out("purse.txt", table.concat(purse, "\n")) end
	if #Lines > 0 then Out("shots.txt", table.concat(Lines, "\n")) Lines = {} end
	if TW.Live and TW.Live.World and math.floor(t) % 30 < SAMPLE then
		local ok, world = pcall(TW.Live.World)
		if ok then Out("world.txt", util.TableToJSON(world)) else Err("Live.World: " .. tostring(world)) end
	end
	Beat(string.format("war %.0f s, %d shots", t, Shots))
end

local function Finish(why)
	if Done then return end
	Done = true
	timer.Remove("TWJudgeSample")
	hook.Remove("EntityFireBullets", "TWJudge")
	hook.Remove("EntityTakeDamage", "TWJudge")
	if Start then Close() Sample() end
	table.sort(Hitches, function(a, b) return a > b end)
	file.Write(DIR .. "/summary.json", util.TableToJSON({ why = why, map = game.GetMap(), seed = SEED, sides = SIDES,
		seconds = Start and CurTime() - Start or 0, timescale = Job.timescale or 1,
		game_per_real = Start and (CurTime() - Start) / math.max(SysTime() - StartReal, 0.001) or 0, frames = Frames, hitches = #Hitches, worst_ms = (Hitches[1] or 0) * 1000,
		shots = Shots, bullet_wounds = Wounds, errors = Errors, nav = TW and TW.Nav and tostring(TW.Nav.Source) }, true))
	file.Write(DIR .. "/done.txt", why)
end

hook.Add("Think", "TWJudge", function()
	local now = SysTime()
	if Start and Last then
		Frames = Frames + 1
		if now - Last > BULLETHITCH and #Hitches < 100000 then Hitches[#Hitches + 1] = now - Last end
	end
	Last = now
end)

local function Go()
	math.randomseed(SEED)
	RunConsoleCommand("tw_min_players", "0") -- the owner is always on when playing; bases buy only with someone on
	util.PrecacheModel("models/player/kleiner.mdl") -- the bot's model: loading it inside its join froze the war start 7 s
	local bot = player.CreateNextBot("Judge")
	if not IsValid(bot) then return Finish("no bot") end
	local spawns = ents.FindByClass("info_player_*")
	if #spawns > 0 then bot:SetPos(spawns[math.random(#spawns)]:GetPos() + Vector(0, 0, 8)) end
	timer.Simple(1, function()
		math.randomseed(SEED) -- base placement repeats with the seed as far as nothing else draws first
		local ok, made = pcall(TW.War.Start, bot, { sides = SIDES })
		if not ok or not made then Err("War.Start: " .. tostring(made)) return Finish("war did not start") end
		if IsValid(bot) then bot:Kick("war started") end -- nobody is in the war: it must run on its own
		Start, StartReal = CurTime(), SysTime()
		hook.Add("EntityFireBullets", "TWJudge", Shot)
		Traced()
		-- A frozen frame names its own Lua line. Count hooks do not fire inside compiled traces, so silence proves nothing.
		debug.sethook(function()
			if Last and SysTime() - Last > 20 then
				file.Write(DIR .. "/hang_lua.txt", debug.traceback())
				debug.sethook()
			end
		end, "", 100000)
		hook.Add("EntityTakeDamage", "TWJudge", Damaged)
		timer.Create("TWJudgeSample", SAMPLE, 0, function()
			Sample()
			if CurTime() - Start >= DURATION then Finish("full duration") end
		end)
	end)
end

hook.Add("InitPostEntity", "TWJudge", function()
	local tries = 0
	Beat("waiting for the mod and its navigation")
	timer.Create("TWJudgeWait", 2, 0, function()
		tries = tries + 1
		Beat("waiting for navigation " .. tries)
		if TW and TW.War and TW.Nav then
			if TW.Nav.Ready then timer.Remove("TWJudgeWait") return Go() end
			if not TW.JobRunning("nav_build") then TW.Nav.Build() end
		end
		if tries > 150 then timer.Remove("TWJudgeWait") Finish("navigation never ready") end
	end)
end)

-- The judge's recorder for War A (WAR-PLACE, WAR-PRUNE, W2). war_a.py copies this into its own server clone in place
-- of probe.lua; it is never part of the mod and builders do not edit it. It starts a war the way probe.lua does and
-- writes what the economy did (bank, saving, purchases, what each side faced), what the war plan was, which place rows
-- existed, and how many orders the old code gave. Files in data/tw_judge: war_a.txt (econ), place.txt (rows and
-- plans), orders.json (order counts), summary.json, done.txt. It reads the mod's tables only; the one thing it ever
-- changes is TW.Place.Write when the job says "noplace" (the arm that shows the old orders without place writing).
if not SERVER then return end
local DIR = "tw_judge"
local Job = util.JSONToTable(file.Read(DIR .. "/job.txt", "DATA") or "") or {}
local DURATION, SIDES, SEED = Job.duration or 420, Job.sides or 2, Job.seed or 1
local SAMPLE = 2
local Start, StartReal, Done
local Errors, Orders = {}, {}
local Held = {} -- per base entindex: the unit and squad ids seen so far, to name a purchase when it first appears

file.CreateDir(DIR)
local function Out(name, row) file.Append(DIR .. "/" .. name, row .. "\n") end
local function Beat(text) file.Write(DIR .. "/progress.txt", text) end
local function Err(msg) msg = tostring(msg) Errors[msg] = (Errors[msg] or 0) + 1 end
hook.Add("OnLuaError", "TWJudgeA", function(err, realm, stack) Err(err .. (stack and stack[1] and (" @ " .. tostring(stack[1].File) .. ":" .. tostring(stack[1].Line)) or "")) end)

local function Num(v) return type(v) == "number" and v == v and math.abs(v) ~= math.huge and v or nil end

-- Order counts of the old code, by entry point and type. Wrapped, never altered: the original's results go back as they came.
local function Count(where, kind) local k = where .. ":" .. tostring(kind) Orders[k] = (Orders[k] or 0) + 1 end
local function WrapOrders()
	local A = TW.Army
	if A and A.Give and not A.__judge then
		local give = A.Give
		A.Give = function(unit, order, ...) Count("army", order and order.Type) return give(unit, order, ...) end
		A.__judge = true
	end
	local R = TW.Ripple
	if R and R.Order and not R.__judge then
		local order = R.Order
		R.Order = function(unit, give, ...) Count("ripple", give and give.Type) return order(unit, give, ...) end
		R.__judge = true
	end
	local W = TW.Warplan
	if W and W.Directive and not W.__judge then
		local directive = W.Directive
		W.Directive = function(...)
			local pos, kind = directive(...)
			if pos then Count("plan", kind) end
			return pos, kind
		end
		W.__judge = true
	end
end

local function Cell(pos)
	if not pos then return nil end
	local at = TW.Know and TW.Know.CellAt -- the cell scheme place rows use (TW.General.Wish.Cell)
	if not at then return nil end
	local ok, c = pcall(at, pos.x, pos.y, pos.z)
	return ok and Num(c) or nil
end

local function Side(base) return tostring(TW.SideKey(base)) end -- the alliance key (econ grouping)
local function Name(base) return base:GetFactionName() end -- the name place value is written under

local function UnitsOf(base)
	local out = {}
	for _, u in ipairs(TW.Units.ForBase(base)) do
		local e = u.Entry
		out[#out + 1] = { id = u.Id, ent = e and tostring(e.ID or e.Name) or "?", role = e and TW.Vehicles.Role(e) or "?", price = e and TW.Vehicles.Price(e) or 0, alive = u.Alive and true or false }
	end
	return out
end

local function SquadsOf(base)
	local rifle, at, men, kinds, work, captive = 0, 0, 0, {}, 0, 0
	for _, s in ipairs(TW.Infantry.Squads) do
		if s.Base == base then
			if s.Work then work = work + #(s.Members or {}) elseif s.Captive then captive = captive + #(s.Members or {}) end
		end
	end
	for _, s in ipairs(TW.Infantry.ForBase(base)) do
		if not (s.Captive or s.Work) then
			if s.Role == "at" then at = at + 1 else rifle = rifle + 1 end
			men = men + #(s.Members or {})
		end
	end
	return { rifle = rifle, at = at, men = men, kind = TW.Infantry.KindFor(base), cap = TW.Infantry.RifleCap(base), short = TW.Infantry.Short(base) and true or false,
		work = work, captive = captive, room = TW.Infantry.Room and TW.Infantry.Room(base, 6), npcs = TW.Infantry.NPCCount(), npccap = TW.Infantry.NPCCap(), next = base.TWState and base.TWState.NextSquad, now = CurTime(),
		armor = TW.Infantry.ArmorKnown and TW.Infantry.ArmorKnown(base, CurTime()) and true or false }
end

local function Econ(t)
	local stats = TW.Commander and TW.Commander.GeneralStats and TW.Commander.GeneralStats() or {}
	for _, base in ipairs(TW.ActiveBases()) do
		local s = base.TWState or {}
		local gs = stats[base:GetFactionName()] or {}
		local f = TW.FactionData and TW.FactionData.OfBase and TW.FactionData.OfBase(base)
		local ok, row = pcall(function()
			return {
				t = Num(t), b = base:GetPersistID(), ent = base:GetPersistID(), side = Side(base), faction = base:GetFactionName(), look = f and f.Look,
				pts = Num(base:GetPoints()), cap = TW.CV.SupplyCap:GetFloat(), income = Num(TW.BaseIncome(base)), upkeep = Num(TW.BaseUpkeep and TW.BaseUpkeep(base) or 0),
				saving = Num(s.SavingFor), reserve = Num(s.VehicleReserve), works = Num(s.WorksFund), why = s.ProduceWhy, pending = s.Pending,
				capNow = base:GetCapNow(), none = TW.Quota.NoVehicles() and true or false, active = base:GetBaseActive() and true or false,
				want = gs.want, vs = gs.vs, plan = gs.plan, units = UnitsOf(base), inf = SquadsOf(base), purse = base.TWPurse,
			}
		end)
		if ok then Out("war_a.txt", util.TableToJSON(row)) else Err("Econ: " .. tostring(row)) end
	end
end

-- What the war plan and the place rows were, bounded: at most 400 rows a dump.
local function Place(t)
	local plans = {}
	local W = TW.Warplan
	for key, plan in pairs(W and W.Plans or {}) do
		local squads = {}
		for _, base in ipairs(plan.Sides or {}) do
			if IsValid(base) then
				for _, sq in ipairs(TW.Infantry.ForBase(base)) do
					if sq.Pos and not (sq.Captive or sq.Work) then
						squads[#squads + 1] = { side = Name(base), id = sq.Id, x = sq.Pos.x, y = sq.Pos.y, d = sq.Pos:Distance(plan.Target.Pos), roll = sq.PactRoll }
					end
				end
			end
		end
		local tp = plan.Target and plan.Target.Pos
		plans[#plans + 1] = { key = tostring(key), style = plan.Style, start = Num(plan.Start), untilT = Num(plan.Until), far = Num(plan.Far), men = plan.Men,
			tx = tp and tp.x, ty = tp and tp.y, tz = tp and tp.z, cell = Cell(tp), second = plan.Second and plan.Second.Pos and Cell(plan.Second.Pos), squads = squads,
			sides = (function() local o = {} for _, b in ipairs(plan.Sides or {}) do if IsValid(b) then o[#o + 1] = Name(b) end end return o end)() }
	end
	local homes = {}
	for _, base in ipairs(TW.ActiveBases()) do homes[Name(base)] = Cell(base:GetPos()) end
	local memo = {}
	for key, m in pairs(W and W.Memo or {}) do memo[tostring(key)] = { failed = m.Failed ~= nil, rest = Num(m.RestUntil) } end
	local rows, counts, n = {}, {}, 0
	local P = TW.Place
	for side, s in pairs(P and P.Rows or {}) do
		counts[side] = s.n
		for cell, list in pairs(s.cells or {}) do
			for _, r in ipairs(list) do
				n = n + 1
				if n <= 400 then rows[#rows + 1] = { side, cell, r.V, r.From, r.To } end
			end
		end
	end
	local wish = {}
	for side, writers in pairs(TW.General and TW.General.Wish and TW.General.Wish.Of or {}) do
		wish[side] = {}
		for who, list in pairs(writers) do
			local cells = {}
			for _, r in ipairs(list) do cells[#cells + 1] = r.Cell end
			wish[side][type(who) == "string" and who or "general"] = cells
		end
	end
	Out("place.txt", util.TableToJSON({ wish = wish, t = Num(t), now = CurTime(), has = P and true or false, writer = P and P.Write and true or false, counts = counts, rows = rows, nrows = n, plans = plans, homes = homes, memo = memo, max = P and P.MAX_ROWS }))
end

local function Sample()
	local t = CurTime() - Start
	WrapOrders() -- a hot reload or a late load may replace the tables: wrap again, once each
	Econ(t)
	Place(t)
	Beat(string.format("war %.0f s", t))
end

local function Finish(why)
	if Done then return end
	Done = true
	timer.Remove("TWJudgeASample")
	if Start then Sample() end
	file.Write(DIR .. "/orders.json", util.TableToJSON(Orders, true))
	local writes = TW.Place and TW.Place.__judgeWrites or 0
	file.Write(DIR .. "/summary.json", util.TableToJSON({ why = why, map = game.GetMap(), seed = SEED, sides = SIDES, noplace = Job.noplace and true or false, acf = ACF ~= nil,
		seconds = Start and CurTime() - Start or 0, timescale = Job.timescale or 1, game_per_real = Start and (CurTime() - Start) / math.max(SysTime() - StartReal, 0.001) or 0,
		writes_refused_by_judge = writes, tw_speed = (GetConVar("tw_speed") and GetConVar("tw_speed"):GetString()) or "none", timescale_now = game.GetTimeScale(), speed_file = TW.SPEED_MAX and true or false, errors = Errors, nav = TW and TW.Nav and tostring(TW.Nav.Source) }, true))
	file.Write(DIR .. "/done.txt", why)
end

local function Go()
	math.randomseed(SEED)
	RunConsoleCommand("tw_min_players", "0") -- the owner is always on when playing; bases buy only with someone on
	util.PrecacheModel("models/player/kleiner.mdl")
	local bot = player.CreateNextBot("Judge")
	if not IsValid(bot) then return Finish("no bot") end
	local spawns = ents.FindByClass("info_player_*")
	if #spawns > 0 then bot:SetPos(spawns[math.random(#spawns)]:GetPos() + Vector(0, 0, 8)) end
	timer.Simple(1, function()
		math.randomseed(SEED)
		if Job.noplace and TW.Place and TW.Place.Write then -- the arm without place writing: the old orders alone
			TW.Place.__judgeWrites = 0
			TW.Place.Write = function() TW.Place.__judgeWrites = TW.Place.__judgeWrites + 1 return false end
		end
		WrapOrders()
		local ok, made = pcall(TW.War.Start, bot, { sides = SIDES })
		if not ok or not made then Err("War.Start: " .. tostring(made)) return Finish("war did not start") end
		if IsValid(bot) then bot:Kick("war started") end
		Start, StartReal = CurTime(), SysTime()
		timer.Create("TWJudgeASample", SAMPLE, 0, function()
			local alive, why = pcall(Sample)
			if not alive then Err("Sample: " .. tostring(why)) end
			if CurTime() - Start >= DURATION then Finish("full duration") end
		end)
	end)
end

hook.Add("InitPostEntity", "TWJudgeA", function()
	local tries = 0
	Beat("waiting for the mod and its navigation")
	timer.Create("TWJudgeAWait", 2, 0, function()
		tries = tries + 1
		Beat("waiting for navigation " .. tries)
		if TW and TW.War and TW.Nav then
			if TW.Nav.Ready then timer.Remove("TWJudgeAWait") return Go() end
			if not TW.JobRunning("nav_build") then TW.Nav.Build() end
		end
		if tries > 150 then timer.Remove("TWJudgeAWait") Finish("navigation never ready") end
	end)
end)

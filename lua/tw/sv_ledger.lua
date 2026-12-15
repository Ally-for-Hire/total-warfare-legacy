-- The equipment ledger: every roster entry (key "provider:entry") keeps a record, overall and per map: fielded, lost, the
-- value of what it destroyed and the value it lost. The headline number is cost exchange (value destroyed per value lost).
-- Prices come from results: an entry from an unknown mod starts at the rough price its caller gives, and the ledger moves
-- it, slowly and bounded, toward what it has earned, so something that wins more than it costs gets dearer until it does
-- not. No hand balancing and no config file: an overpowered unit prices itself out. Confidence is evidence, never a timer:
-- few fielded means the price stays near its start, and all counts decay a little each load so old results fade.
-- Event adapters (sv_acf_ledger.lua for vehicles, the NPC adapter at the bottom) feed it; nothing here names a mod.
TW = TW or {}
TW.Ledger = TW.Ledger or { Rec = {} }
local L = TW.Ledger
L.PRIOR_VALUE = 200     -- pseudo value on each side of the exchange ratio: a first loss or kill cannot swing a price
L.PRIOR_N = 8           -- fielded count at which confidence is one half
L.MIN_MULT, L.MAX_MULT = 0.5, 3
L.DECAY = 0.97          -- kept on every load: results older than ~30 loads count for little
L.PATH = "tw_bases/ledger.json"

local function Blank() return { Fielded = 0, Lost = 0, LostValue = 0, Kills = 0, KillValue = 0, Maps = {} } end

--- The record of a key (created on first use).
function L.Get(key)
	local rec = L.Rec[key]
	if not rec then rec = Blank() L.Rec[key] = rec end
	return rec
end

local function MapRec(rec, map)
	map = map or "?"
	local m = rec.Maps[map]
	if not m then m = { Fielded = 0, Lost = 0, LostValue = 0, Kills = 0, KillValue = 0 } rec.Maps[map] = m end
	return m
end

local function Mapname() return game and game.GetMap and game.GetMap() or "?" end

--- An entry was fielded.
function L.Fielded(key)
	local rec = L.Get(key)
	rec.Fielded = rec.Fielded + 1
	MapRec(rec, Mapname()).Fielded = MapRec(rec, Mapname()).Fielded + 1
end

--- A unit of `victimKey` (worth victimCost) died, killed by a unit of `killerKey` (nil when nothing is known: the victim
--- still counts as a loss).
function L.Died(victimKey, victimCost, killerKey)
	local value = math.max(victimCost or 0, 0)
	local v = L.Get(victimKey)
	v.Lost, v.LostValue = v.Lost + 1, v.LostValue + value
	local vm = MapRec(v, Mapname())
	vm.Lost, vm.LostValue = vm.Lost + 1, vm.LostValue + value
	if killerKey then
		local k = L.Get(killerKey)
		k.Kills, k.KillValue = k.Kills + 1, k.KillValue + value
		local km = MapRec(k, Mapname())
		km.Kills, km.KillValue = km.Kills + 1, km.KillValue + value
	end
end

--- Value destroyed per value lost, with a prior so little evidence stays near 1.
function L.Exchange(key)
	local rec = L.Rec[key]
	if not rec then return 1 end
	return (rec.KillValue + L.PRIOR_VALUE) / (rec.LostValue + L.PRIOR_VALUE)
end

--- 0..1: how sure the numbers are (fielded / (fielded + PRIOR_N)).
function L.Confidence(key)
	local rec = L.Rec[key]
	local n = rec and rec.Fielded or 0
	return n / (n + L.PRIOR_N)
end

--- The price multiplier the record has earned: the square root of the exchange (a unit twice as efficient costs about 1.4
--- times as much), bounded, and pulled toward 1 by how little is known.
function L.Mult(key)
	local want = math.Clamp(math.sqrt(L.Exchange(key)), L.MIN_MULT, L.MAX_MULT)
	return 1 + L.Confidence(key) * (want - 1)
end

--- A start price moved by results.
function L.Price(key, start) return math.max(1, math.floor(start * L.Mult(key) + 0.5)) end

--- Keys by exchange, best first: { Key, Exchange, Confidence, Fielded }.
function L.Rank()
	local out = {}
	for key, rec in pairs(L.Rec) do out[#out + 1] = { Key = key, Exchange = L.Exchange(key), Confidence = L.Confidence(key), Fielded = rec.Fielded } end
	table.sort(out, function(a, b) if a.Exchange ~= b.Exchange then return a.Exchange > b.Exchange end return a.Key < b.Key end)
	return out
end

--- Fades every count (old results matter less). Called once on load.
function L.Fade(keep)
	for _, rec in pairs(L.Rec) do
		for _, bucket in ipairs({ rec, unpack((function() local t = {} for _, m in pairs(rec.Maps) do t[#t + 1] = m end return t end)()) }) do
			for _, field in ipairs({ "Fielded", "Lost", "LostValue", "Kills", "KillValue" }) do bucket[field] = bucket[field] * keep end
		end
	end
end

--- Writes the ledger (called now and then, and at shutdown).
function L.Save()
	if not (file and file.Write and util and util.TableToJSON) then return false end
	file.CreateDir("tw_bases")
	file.Write(L.PATH, util.TableToJSON(L.Rec))
	return true
end

--- Reads the ledger (untrusted file: numbers only, bounded count), fades it, replaces the records. Returns how many keys.
function L.Load()
	if not (file and file.Exists and file.Exists(L.PATH, "DATA")) then return 0 end
	local text = file.Read(L.PATH, "DATA")
	local data = type(text) == "string" and #text < 4000000 and util.JSONToTable(text) or nil
	if type(data) ~= "table" then return 0 end
	local count = 0
	local function Num(v) return (type(v) == "number" and v == v and v >= 0 and v < 1e9) and v or 0 end
	for key, rec in pairs(data) do
		if type(key) == "string" and #key <= 80 and type(rec) == "table" and count < 5000 then
			local fresh = Blank()
			for _, field in ipairs({ "Fielded", "Lost", "LostValue", "Kills", "KillValue" }) do fresh[field] = Num(rec[field]) end
			for map, m in pairs(type(rec.Maps) == "table" and rec.Maps or {}) do
				if type(map) == "string" and type(m) == "table" then
					local mm = {}
					for _, field in ipairs({ "Fielded", "Lost", "LostValue", "Kills", "KillValue" }) do mm[field] = Num(m[field]) end
					fresh.Maps[map:sub(1, 60)] = mm
				end
			end
			L.Rec[key] = fresh
			count = count + 1
		end
	end
	L.Fade(L.DECAY)
	return count
end

-- The debrief (TOTAL_WARFARE.md section 5): what the ledger gained since the last snapshot, in a few lines: how much was
-- fielded, lost and killed, the best and the worst equipment by that day's exchange (value destroyed per value lost,
-- with the same prior as prices so one lucky kill does not top it), and the busiest killer. Shown at the day's end
-- (TW_DayEnded) and by `tw_debrief`; then the snapshot moves on.
local FIELDS = { "Fielded", "Lost", "LostValue", "Kills", "KillValue" }

--- A copy of every record's counts.
function L.Snapshot()
	local out = {}
	for key, rec in pairs(L.Rec) do
		local copy = {}
		for _, field in ipairs(FIELDS) do copy[field] = rec[field] end
		out[key] = copy
	end
	return out
end

--- Lines describing the change since Before (a Snapshot). NameOf(key) gives a readable name. Empty when nothing happened.
function L.Debrief(before, nameOf)
	local rows, total = {}, { Fielded = 0, Lost = 0, Kills = 0 }
	for key, rec in pairs(L.Rec) do
		local old, row = before[key] or {}, { Key = key }
		for _, field in ipairs(FIELDS) do row[field] = math.max(0, math.floor((rec[field] or 0) - (old[field] or 0) + 0.5)) end
		if row.Fielded + row.Lost + row.Kills > 0 then
			row.Exchange = (row.KillValue + L.PRIOR_VALUE) / (row.LostValue + L.PRIOR_VALUE)
			rows[#rows + 1] = row
			for field in pairs(total) do total[field] = total[field] + row[field] end
		end
	end
	if #rows == 0 then return {} end
	table.sort(rows, function(a, b) if a.Exchange ~= b.Exchange then return a.Exchange > b.Exchange end return a.Key < b.Key end)
	local lines = { string.format("Debrief: %d fielded, %d lost, %d kills across %d kinds of equipment.", total.Fielded, total.Lost, total.Kills, #rows) }
	local best, worst = rows[1], rows[#rows]
	if best.KillValue > 0 then
		lines[#lines + 1] = string.format("Best: %s destroyed %d worth for %d lost (%d kills).", nameOf(best.Key), best.KillValue, best.LostValue, best.Kills)
	end
	if worst ~= best and worst.LostValue > 0 then
		lines[#lines + 1] = string.format("Worst: %s lost %d worth for %d destroyed.", nameOf(worst.Key), worst.LostValue, worst.KillValue)
	end
	local busiest = rows[1]
	for _, row in ipairs(rows) do if row.Kills > busiest.Kills then busiest = row end end
	if busiest ~= best and busiest.Kills > 0 then lines[#lines + 1] = string.format("Most kills: %s with %d.", nameOf(busiest.Key), busiest.Kills) end
	return lines
end

--- A ledger key as a player reads it: a vehicle's library name, a soldier kind, else the entry itself.
function L.NameOf(key)
	local _, entry = tostring(key):match("^([%w_]+):(.+)$")
	local library = TW.Vehicles and TW.Vehicles.Library
	local vehicle = entry and library and library[entry]
	if vehicle and vehicle.Name then return vehicle.Name end
	return entry or tostring(key)
end

--- Prints (and with Notify, tells everyone) the debrief since the last one, then starts the next.
function L.ShowDebrief(notify)
	local lines = L.Debrief(L.Since or {}, L.NameOf)
	if #lines == 0 then lines = { "Debrief: nothing was fielded, lost or killed since the last one." } end
	for _, line in ipairs(lines) do
		TW.Print("[TW] " .. line)
		if notify and TW.Notify then TW.Notify(line, Color(230, 220, 170)) end
	end
	L.Since = L.Snapshot()
	return lines
end

-- Adapter for legion NPCs: a dead legion or soldier unit is a loss of its key and, when another legion unit or soldier
-- killed it, a kill for that one. Cost is the legion's price (soldiers: their squad price share).
local function KeyOf(ent)
	if not IsValid(ent) then return nil end
	if ent.TW_Legion and ent.TW_Provider then return ent.TW_Provider .. ":" .. tostring(ent.TW_Entry) end
	local squad = ent.TW_Squad
	if squad and squad.Kind then return "soldier:" .. squad.Kind end
	return nil
end
L.KeyOf = KeyOf

hook.Add("TW_NPCKilled", "TW_Ledger", function(npc, attacker)
	local victim = KeyOf(npc)
	if not victim then return end
	local cost = TW.Legion and TW.Legion.PRICE or 40
	L.Died(victim, cost, KeyOf(attacker))
end)

hook.Add("TW_LegionFielded", "TW_Ledger", function(unit)
	local key = KeyOf(unit)
	if key then L.Fielded(key) end
end)

if file and file.Exists then L.Load() end
L.Since = L.Since or L.Snapshot() -- the first debrief covers this session
if hook and hook.Add then hook.Add("TW_DayEnded", "TW_Debrief", function() L.ShowDebrief(true) end) end
if concommand and concommand.Add then
	concommand.Add("tw_debrief", function(ply)
		if IsValid(ply) and not ply:IsAdmin() then return end
		L.ShowDebrief(false)
	end, nil, "Print what was fielded, lost and killed since the last debrief, with the best and worst equipment.")
end
if timer and timer.Create then timer.Create("TW_LedgerSave", 120, 0, L.Save) end
hook.Add("ShutDown", "TW_LedgerSave", L.Save)

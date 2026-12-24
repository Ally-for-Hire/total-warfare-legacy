-- One signal {kind, place, strength}: it lands on the ground (sv_field.lua: fading weights on map cells), one channel per
-- kind and maker, and whoever stands there can feel it. A kind is one row (S.Kind): how far it reaches, how fast it fades,
-- who feels it, what makes it and what it is worth to a man in the points his mind weighs everything in, so a new kind
-- changes what men choose without saying what they should do. The mod's own rows are in sv_senses.lua.
-- Each patch tells the dispatcher once ("signal", sv_cascade.lua), however many land on it. Nothing runs between them.
if not SERVER then return end

TW.Signal = TW.Signal or {}
local S, F, C = TW.Signal, TW.Field, TW.Cascade
local pairs, IsValid, Vector, huge, min, max = pairs, IsValid, Vector, math.huge, math.min, math.max

S.GAP, S.REACH, S.MOST = 0.1, 4000, 100 -- s before a patch tells of the same maker again; u and points no row goes past
S.ANYONE = S.ANYONE or {} -- the maker of what nobody made: everyone feels it
S.Ids = S.Ids or setmetatable({}, { __mode = "k" })
S.Makers, S.Count, S.Kinds = S.Makers or {}, S.Count or 0, S.Kinds or {}

--- A kind of signal. Row: Reach (u) and Half (s to halve), and any of
---   From   "theirs" (default: made by whoever is against you), "ours" (by your own side) or "all"
---   Slope  true: weaker with distance, so it has a direction
---   Gap    s in which one side's signals on one patch count once (what comes in bursts)
---   Worth  points a man gives to standing in it, a unit of strength (negative: keeps out)
---   Pull   points a man gives to going to its source, a unit of strength
---   Call   how much sooner a squad with nothing to do looks there, a unit of strength
---          (each of the three may be fn(man, felt) -> all of it at that strength; Call is asked with no man)
---   Toll   what a unit of strength adds to a route's cost there, 1 being as much again as the ground itself (a number)
---   Wakes  true: worth deciding about with no enemy known
---   On     { [hook] = fn(...) -> pos, strength, by, from } (nil pos: nothing happened)
---   Every, Find   s, and fn(emit) that calls emit(pos, strength, by) for each source that is there now
--- A bad row is refused with the reason. The same name again replaces it.
function S.Kind(name, row)
	local function Num(v, most) return type(v) == "number" and v > 0 and v <= most end
	if type(name) ~= "string" or name == "" or name:find(":", 1, true) or type(row) ~= "table" then return nil, "a kind is a name and a row" end
	if F.Half[name] and not S.Kinds[name] then return nil, name .. " is a channel of the field already" end
	if not (Num(row.Reach, S.REACH) and Num(row.Half, 600)) then return nil, name .. ": Reach is 1 to " .. S.REACH .. " u, Half up to 600 s" end
	if row.Find and not (Num(row.Every, 60) and row.Every >= 0.1 and type(row.Find) == "function") then return nil, name .. ": Find is a function asked every 0.1 to 60 s" end
	if row.Toll and not Num(row.Toll, S.MOST) then return nil, name .. ": Toll is a number up to " .. S.MOST end
	S.Kinds[name], F.Half[name] = row, row.Half
	for event, read in pairs(row.On or {}) do
		hook.Add(event, "TW_Signal_" .. name, function(...)
			C.Try("signal " .. name, function(...)
				local pos, strength, by, from = read(...)
				if pos then S.Send(name, pos, strength or 1, by, from, CurTime()) end
			end, ...)
		end)
	end
	if row.Find then
		local each = 1 - 0.5 ^ (row.Every / row.Half) -- a source that lasts is felt at its own strength, however often it is asked
		timer.Create("TW_Signal_" .. name, row.Every, 0, function()
			row.Here = {}
			C.Try("signal " .. name, row.Find, function(pos, strength, by)
				row.Here[#row.Here + 1] = { Pos = pos, Strength = strength or 1 }
				S.Send(name, pos, (strength or 1) * each, by, nil, CurTime())
			end)
		end)
	end
	return row
end
S.Kind("fire", { Reach = 300, Half = 1.5 })

--- Something of `kind` at `pos`. by: the entity that made it (nil: nobody); from: where it was made, for those who act
--- on it.
function S.Send(kind, pos, strength, by, from, now)
	local row = S.Kinds[kind]
	local side = by and (by.TW_Unit and by.TW_Unit.Base or by.TW_Squad and by.TW_Squad.Base or by.TW_IsBase and by or nil)
	local who = side or by or S.ANYONE
	local id = S.Ids[who]
	if not id then
		S.Count = S.Count + 1
		id, S.Ids[who] = S.Count, S.Count
	end
	S.Makers[kind] = S.Makers[kind] or {}
	local maker = S.Makers[kind][id] or { Who = who, Side = side ~= nil, Told = {}, Ch = kind .. ":" .. id }
	S.Makers[kind][id], maker.At = maker, now
	local patch = F.Key(pos.x, pos.y)
	if row.Gap and now - (maker.Told[patch] or -huge) < row.Gap then return end
	F.Deposit(maker.Ch, pos.x, pos.y, strength, row.Reach, now, row.Slope)
	if now - (maker.Told[patch] or -huge) >= S.GAP then
		maker.Told[patch] = now
		C.Raise("signal", { Kind = kind, Pos = Vector(pos.x, pos.y, pos.z), By = by, From = from and Vector(from.x, from.y, from.z) })
	end
end

local function Feels(row, maker, base)
	if maker.Who == S.ANYONE or row.From == "all" then return true end
	if row.From == "ours" then return maker.Who == base or not maker.Side and IsValid(maker.Who) and maker.Who:IsPlayer() and TW.PlayerBase(maker.Who) == base end
	if maker.Side then return TW.BasesHostile(maker.Who, base) end
	return not (IsValid(maker.Who) and TW.Friendly(maker.Who, base))
end

--- How much of `kind` `base` feels at `pos` now (row.From: whose).
function S.At(kind, pos, base, now)
	local makers, total = S.Makers[kind], 0
	if not makers then return 0 end
	local row = S.Kinds[kind]
	local gone = row.Half * 6
	for id, maker in pairs(makers) do
		if now - maker.At > gone then
			makers[id], F.Ch[maker.Ch] = nil, nil -- faded: nothing is left of it
		elseif Feels(row, maker, base) then
			total = total + F.At(maker.Ch, pos.x, pos.y, now)
		end
	end
	return total
end

--- Whether a signal of `kind` sent at `source` reached the ground `pos` stands on (the cells F.Deposit fills).
function S.Covers(kind, source, pos)
	if F.Key(source.x, source.y) == F.Key(pos.x, pos.y) then return true end
	local cell, reach = F.CELL, S.Kinds[kind].Reach
	local x, y = (math.floor(pos.x / cell) + 0.5) * cell - source.x, (math.floor(pos.y / cell) + 0.5) * cell - source.y
	return x * x + y * y <= reach * reach
end

--- What a row's `term` ("Worth", "Pull", "Call") is to `man` who feels it at strength `felt`.
function S.Of(row, term, man, felt)
	local v = row[term]
	if type(v) == "function" then
		local ok, points = pcall(v, man, felt)
		if not ok then C.Try("signal " .. term, error, points) end -- reported; to him it is worth nothing
		v = ok and points
	else
		v = v and v * felt
	end
	return type(v) == "number" and v == v and v or 0
end

--- What everything felt at `pos` comes to in `term`, within S.MOST either way.
function S.Value(term, pos, base, now, man)
	local sum = 0
	for kind, row in pairs(S.Kinds) do
		if row[term] and S.Makers[kind] then
			local felt = S.At(kind, pos, base, now)
			if felt > 0 then sum = sum + S.Of(row, term, man, felt) end
		end
	end
	return min(max(sum, -S.MOST), S.MOST)
end

--- Hands Add(channel table, Toll) every channel of a kind with a Toll that `base` feels (F.Tolls).
function S.Tolls(base, now, add)
	for kind, row in pairs(S.Kinds) do
		for _, maker in pairs(row.Toll and S.Makers[kind] or {}) do
			if now - maker.At <= row.Half * 6 and Feels(row, maker, base) then add(F.Ch[maker.Ch], row.Toll) end
		end
	end
end

--- The sources in reach that `man` would go to: { { Pos, Gain }, ... }; the farther, the less. One that is worth more to a
--- squadmate is left to him.
function S.Pulls(man, from)
	local out = {}
	for _, row in pairs(S.Kinds) do
		for _, here in ipairs(row.Pull and row.Here or {}) do
			local function Gain(who, at)
				local near = 1 - at:Distance(here.Pos) / row.Reach
				return near > 0 and min(S.Of(row, "Pull", who, here.Strength * near), S.MOST) or 0
			end
			local gain = Gain(man, from)
			for _, mate in ipairs(gain > 0 and man.TW_Squad and man.TW_Squad.Members or {}) do
				if mate ~= man and IsValid(mate) and mate:Health() > 0 and not mate.TW_Down and Gain(mate, mate:GetPos()) > gain then gain = 0 break end
			end
			if gain > 0 then out[#out + 1] = { Pos = here.Pos, Gain = gain } end
		end
	end
	return out
end

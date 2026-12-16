-- One signal {kind, place, strength}: it lands on the ground (sv_field.lua: fading weights on map cells), one channel per
-- kind and maker, and whoever stands there can feel it. A kind is one row: how far it reaches and how fast it fades.
-- Each patch tells the dispatcher once ("signal", sv_cascade.lua), however many land on it. Nothing runs between them.
if not SERVER then return end

TW.Signal = TW.Signal or {}
local S, F, C = TW.Signal, TW.Field, TW.Cascade
local pairs, IsValid, Vector, huge = pairs, IsValid, Vector, math.huge

S.Kinds = { fire = { Reach = 300, Half = 1.5 } } -- u, s
S.GAP = 0.1 -- s before a patch tells of the same maker again
S.ANYONE = S.ANYONE or {} -- the maker of what nobody made: everyone feels it
S.Ids = S.Ids or setmetatable({}, { __mode = "k" })
S.Makers, S.Count = S.Makers or {}, S.Count or 0
for kind, row in pairs(S.Kinds) do F.Half[kind] = row.Half end

--- Something of `kind` at `pos`. by: the entity that made it (nil: nobody); from: where it was made, for those who act
--- on it.
function S.Send(kind, pos, strength, by, from, now)
	local row = S.Kinds[kind]
	local side = by and (by.TW_Unit and by.TW_Unit.Base or by.TW_Squad and by.TW_Squad.Base)
	local who = side or by or S.ANYONE
	local id = S.Ids[who]
	if not id then
		S.Count = S.Count + 1
		id, S.Ids[who] = S.Count, S.Count
	end
	S.Makers[kind] = S.Makers[kind] or {}
	local maker = S.Makers[kind][id] or { Who = who, Side = side ~= nil, Told = {} }
	S.Makers[kind][id], maker.At = maker, now
	local channel = kind .. ":" .. id
	F.Deposit(channel, pos.x, pos.y, strength, row.Reach, now)
	local patch = F.Key(pos.x, pos.y)
	if now - (maker.Told[patch] or -huge) >= S.GAP then
		maker.Told[patch] = now
		C.Raise("signal", { Kind = kind, Pos = Vector(pos.x, pos.y, pos.z), By = by, From = from and Vector(from.x, from.y, from.z) })
	end
end

local function Against(maker, base)
	if maker.Who == S.ANYONE then return true end
	if maker.Side then return TW.BasesHostile(maker.Who, base) end
	return not (IsValid(maker.Who) and TW.Friendly(maker.Who, base))
end

--- How much of `kind` from anyone against `base` is felt at `pos` now.
function S.At(kind, pos, base, now)
	local makers, total = S.Makers[kind], 0
	if not makers then return 0 end
	local gone = S.Kinds[kind].Half * 6
	for id, maker in pairs(makers) do
		if now - maker.At > gone then
			makers[id], F.Ch[kind .. ":" .. id] = nil, nil -- faded: nothing is left of it
		elseif Against(maker, base) then
			total = total + F.At(kind .. ":" .. id, pos.x, pos.y, now)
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

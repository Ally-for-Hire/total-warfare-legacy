-- Folk: the rank and file are someone. Each soldier who matters to a story gets a name, a buddy (a squadmate near him)
-- and a short record, kept on the soldier. Made when first needed, from what the war already reports; nothing is
-- spawned or moved, and nothing here draws. The name is generated, not typed (a few sounds put together).

TW = TW or {}
TW.Folk = TW.Folk or {}
local F = TW.Folk
local IsValid, CurTime, math = IsValid, CurTime, math

local ONSET = { "b", "br", "c", "d", "dr", "f", "g", "gr", "h", "j", "k", "l", "m", "n", "p", "r", "s", "st", "t", "tr", "v", "w", "z", "sh", "ch" }
local VOWEL = { "a", "e", "i", "o", "u", "a", "e", "o", "ai", "ei", "ou" }
local CODA = { "", "", "n", "r", "l", "s", "k", "t", "m", "nd", "rk" }

--- A name of two or three sounds, from Rand(n) (math.random by default). The same Rand gives the same name.
function F.Name(rand)
	rand = rand or math.random
	local out = {}
	for i = 1, 2 + rand(0, 1) do
		out[#out + 1] = ONSET[rand(#ONSET)] .. VOWEL[rand(#VOWEL)] .. (i == 1 and CODA[rand(#CODA)] or "")
	end
	local name = table.concat(out)
	return name:sub(1, 1):upper() .. name:sub(2)
end

--- The nearest living squadmate of Ent (Dying, who is just falling, still counts), or nil.
local function Buddy(ent, dying)
	local squad, best, bestD = ent.TW_Squad, nil, math.huge
	if not squad then return nil end
	for _, m in ipairs(squad.Members) do
		if m ~= ent and IsValid(m) and (m == dying or m:Health() > 0) then
			local d = m:GetPos():DistToSqr(ent:GetPos())
			if d < bestD then best, bestD = m, d end
		end
	end
	return best
end

--- Ent's folk record, made now if he has none: { Name, Buddy, Kills, Downed, Saves }.
function F.Of(ent, dying)
	local rec = ent.TW_Folk
	if not rec then
		rec = { Name = F.Name(), Buddy = Buddy(ent, dying), Kills = 0, Downed = 0, Saves = 0 }
		ent.TW_Folk = rec
	elseif rec.Buddy and not (IsValid(rec.Buddy) and rec.Buddy:Health() > 0) then
		rec.Buddy = nil
	end
	return rec
end

--- A man's buddy fell: he keeps the loss (Lost counts them, GriefAt is when the last one fell).
function F.Grieve(npc, now)
	local squad = npc.TW_Squad
	if not squad then return end
	for _, m in ipairs(squad.Members) do if IsValid(m) and not m.TW_Folk then F.Of(m, npc) end end -- the bonds exist before one is cut
	for _, m in ipairs(squad.Members) do
		local rec = m ~= npc and IsValid(m) and m.TW_Folk
		if rec and rec.Buddy == npc then rec.Lost, rec.GriefAt, rec.Buddy = (rec.Lost or 0) + 1, now, nil end
	end
end

--- Credit for a kill: the soldier who made it, when it was a soldier; grief for whoever lost a buddy.
hook.Add("TW_NPCKilled", "TW_Folk", function(npc, attacker)
	if IsValid(attacker) and attacker:GetClass() == "tw_soldier" then F.Of(attacker).Kills = F.Of(attacker).Kills + 1 end
end)

-- Tales: the war's own events, told as stories. Each detector listens to what the war already reports (a death, a
-- vehicle killed by men on foot, a downed man pulled up) and files a moment with the battle cam (Cam.Moment), so the
-- camera goes to it; nothing spawns, moves or draws here. Names come from sv_folk.lua. tw_drama 0: none.
-- Kinds: last (the one survivor of a squad of four or more), tank (men on foot kill a vehicle), rescue (a downed man
-- pulled up by a squadmate).

TW = TW or {}
TW.Tales = TW.Tales or {}
local T = TW.Tales
local IsValid, CurTime, math = IsValid, CurTime, math

T.PEAK, T.GAP_S = 4, 12 -- men a squad must have had for its last man to be a tale; s between two tales of one kind
T.GAP_KIND = { last = 90 } -- s between tales of a kind that needs longer than GAP_S
T.LIFE = { last = 40, tank = 25, rescue = 20 }
T.SCORE = { last = 170, tank = 150, rescue = 130 }
T.Count, T.At = T.Count or {}, T.At or {}

--- Whether a squad that has Alive men left, having had Peak, and has not been told yet, has a last man.
function T.LastMan(alive, peak, told, lost) return alive == 1 and peak >= T.PEAK and not told and (lost or 0) >= 1 end

--- Files a tale of Kind at Pos with Title and Sub for the camera; false when it is too soon after the last of its kind.
function T.File(kind, key, pos, title, sub, base, ent)
	local cam, now = TW.Cam, CurTime()
	if not (cam and cam.Moment and TW.Drama and TW.Drama.On()) then return false end
	if now - (T.At[kind] or -1e9) < (T.GAP_KIND[kind] or T.GAP_S) then return false end
	T.At[kind] = now
	T.Count[kind] = (T.Count[kind] or 0) + 1
	local _, color = cam.SideOf(base)
	cam.Moment(cam.KIND.Fight, key, T.SCORE[kind], pos, title, sub, color, ent, T.LIFE[kind])
	return true
end

local function Living(squad, skip)
	local out = {}
	for _, m in ipairs(squad.Members) do if m ~= skip and IsValid(m) and m:Health() > 0 then out[#out + 1] = m end end
	return out
end

hook.Add("TW_NPCKilled", "TW_Tales", function(npc)
	local squad = npc.TW_Squad
	if not squad or npc.Arch then return end -- creatures and hordes have no last man
	TW.Folk.Grieve(npc, CurTime())
	local alive = Living(squad, npc)
	squad.TW_Peak = math.max(squad.TW_Peak or 0, #alive + 1)
	local man = alive[1]
	if man and T.LastMan(#alive, squad.TW_Peak, squad.TW_TaleDone, TW.Folk.Of(man).Lost) then
		squad.TW_TaleDone = true
		T.File("last", "tale:last:" .. tostring(squad.Id), man:GetPos(), "Last man standing", TW.Folk.Of(man).Name, squad.Base, man)
	end
end)

hook.Add("TW_ATKill", "TW_Tales", function(unit)
	local by = unit.InfHitBy
	local id = type(by) == "string" and tonumber(by:sub(2))
	local squad
	for _, s in ipairs(TW.Infantry and TW.Infantry.All and TW.Infantry.All() or {}) do if s.Id == id then squad = s break end end
	local lead = squad and (IsValid(squad.Officer) and squad.Officer or Living(squad)[1])
	if not (lead and unit.Pos) then return end
	T.File("tank", "tale:tank:" .. tostring(unit.Id), unit.Pos, "Tank killers", TW.Folk.Of(lead).Name .. "'s squad", squad.Base, lead)
end)

hook.Add("TW_Rescued", "TW_Tales", function(npc, helper)
	if not (IsValid(npc) and IsValid(helper)) then return end
	local down, aid = TW.Folk.Of(npc), TW.Folk.Of(helper)
	down.Downed, aid.Saves = down.Downed + 1, aid.Saves + 1
	local squad = helper.TW_Squad
	T.File("rescue", "tale:rescue:" .. tostring(npc:EntIndex()), npc:GetPos(), "Pulled to safety", aid.Name .. " and " .. down.Name,
		squad and squad.Base, helper)
end)

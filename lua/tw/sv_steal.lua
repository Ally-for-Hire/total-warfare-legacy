-- Vehicle theft (sh_presets.lua side Thieves): such a side's squads steal enemy vehicles that stand still unguarded.
-- Every EVERY s a thieving side with no theft under way sends one free squad of at least MIN_MEN men (not escorting,
-- riding, captive, bailed, broken or on another errand) after the nearest stealable vehicle within SEEK_R of it: an
-- enemy TW vehicle (never a player's own, Inserted) moving slower than STILL_SPEED, with no target in sight, not hit
-- for CALM_S s, and no squad of its owner within GUARD_R. Once MIN_MEN of the squad stand within GRAB_R of it for GRAB_S
-- s, still unguarded and still, it changes sides where it stands: its new side's flag and paint, a fresh order from its
-- new general, and the thieves as its escort. On the way its crew may see them and fight: the theft is dropped when
-- the vehicle drives off, gains a guard or dies, the squad is lost, or it takes longer than GIVE_UP s. TW_UnitStolen(unit, from, to) runs after each theft.

TW = TW or {}
TW.Steal = TW.Steal or {}
local St = TW.Steal

St.EVERY, St.MIN_MEN, St.SEEK_R, St.GUARD_R, St.GRAB_R = 2, 2, 3000, 600, 260
St.STILL_SPEED, St.CALM_S, St.GRAB_S, St.GIVE_UP = 60, 10, 8, 120
St.Jobs = St.Jobs or {} -- [thief base] = { Squad, Unit, Until, Since }

--- Whether a squad of side Owner stands within GUARD_R of Pos (Squads: the war's squads).
function St.Guarded(pos, owner, squads)
	local rangeSqr = St.GUARD_R * St.GUARD_R
	for _, squad in ipairs(squads) do
		if squad.Base == owner and squad.Pos and not squad.Captive and #squad.Members > 0 and squad.Pos:DistToSqr(pos) <= rangeSqr then return true end
	end
	return false
end

--- Whether side Thief can steal Unit at Now. Hostile(a, b) says two bases are at war. Started: a theft under way, which
--- a crew that has seen or hit the thieves does not stop.
function St.Stealable(unit, thief, now, squads, hostile, started)
	if not (unit.Alive and unit.Activated and unit.Pos and not unit.Inserted and IsValid(unit.Base)) then return false end
	if unit.Base == thief or not hostile(thief, unit.Base) then return false end
	local vel = unit.Vel
	if vel and vel.x * vel.x + vel.y * vel.y > St.STILL_SPEED * St.STILL_SPEED then return false end
	if not started and (unit.Target and unit.Target.Visible or now - (unit.LastHit or 0) < St.CALM_S) then return false end
	return not St.Guarded(unit.Pos, unit.Base, squads)
end

--- Whether Squad is free to go stealing at Now.
function St.Free(squad, now)
	return #squad.Members >= St.MIN_MEN and squad.Pos ~= nil and (squad.Errand or 0) <= now and (squad.BrokenUntil or 0) <= now
		and (squad.StageUntil or 0) <= now
		and not (squad.Escort or squad.EscortPly or squad.Riding or squad.Captive or squad.Bailed or squad.Swarm or squad.Tech or squad.Garrison)
end

--- The stealable vehicle nearest Squad within SEEK_R, or nil.
function St.Pick(squad, units, now, squads, hostile)
	local best, bestSqr = nil, St.SEEK_R * St.SEEK_R
	for _, unit in ipairs(units) do
		if unit.Pos then
			local distSqr = unit.Pos:DistToSqr(squad.Pos)
			if distSqr < bestSqr and St.Stealable(unit, squad.Base, now, squads, hostile) then best, bestSqr = unit, distSqr end
		end
	end
	return best
end

--- How many of Squad's men stand within GRAB_R of Pos.
function St.Near(squad, pos)
	local count, rangeSqr = 0, St.GRAB_R * St.GRAB_R
	for _, member in ipairs(squad.Members) do
		if IsValid(member) and member:GetPos():DistToSqr(pos) <= rangeSqr then count = count + 1 end
	end
	return count
end

--- Unit changes to side Thief where it stands; Squad (optional) becomes its escort.
function St.Take(unit, thief, squad)
	local from = unit.Base
	unit.Base, unit.Errand, unit.Target, unit.WingPly, unit.HoldPos, unit.SpotTarget = thief, nil, nil, nil, nil, nil
	unit:SetOrder(nil, true) -- its new general gives it work
	for _, ent in ipairs(unit.Ents or {}) do
		if IsValid(ent) and ent:GetClass() == "acf_baseplate" then ent:SetNW2Entity("TW_FlagBase", thief) end -- the flag's colour (sh_bare.lua)
	end
	if TW.Units.Livery then TW.Units.Livery(unit) end -- its new side's paint, over the original colours
	if squad then TW.Infantry.Attach(squad, unit) end
	local name = tostring(unit.Entry and unit.Entry.Name or "vehicle")
	if TW.NotifySide then
		TW.NotifySide(thief, "Our men stole a " .. name .. " from " .. (IsValid(from) and from:GetFactionName() or "the enemy") .. ". It fights for us now.", Color(130, 230, 140))
		if IsValid(from) then TW.NotifySide(from, thief:GetFactionName() .. " stole one of our vehicles (" .. name .. "). Guard the ones that stand still.", Color(255, 110, 90)) end
	end
	hook.Run("TW_UnitStolen", unit, from, thief)
end

local function Drop(thief, job)
	St.Jobs[thief] = nil
	local squad = job.Squad
	squad.Errand = nil
	if squad.Order and squad.Order.Steal then squad.Order = nil end -- back to its general
end

--- One theft's pass at Now: walk the squad on, take the vehicle once held long enough, or give it up.
function St.Work(thief, job, now, squads, hostile)
	local squad, unit = job.Squad, job.Unit
	if #squad.Members == 0 or squad.Base ~= thief or now > job.Until or not St.Stealable(unit, thief, now, squads, hostile, true) then return Drop(thief, job) end
	squad.Errand = now + St.EVERY * 3
	local order = squad.Order
	if not (order and order.Steal == unit and order.Pos:DistToSqr(unit.Pos) < 200 * 200) then
		TW.Infantry.SetOrder(squad, { Type = "sweep", Pos = Vector(unit.Pos.x, unit.Pos.y, unit.Pos.z), Steal = unit }, now)
	end
	if St.Near(squad, unit.Pos) >= St.MIN_MEN then
		job.Since = job.Since or now
		if now - job.Since >= St.GRAB_S then
			Drop(thief, job)
			St.Take(unit, thief, squad)
		end
	else
		job.Since = nil
	end
end

--- One pass at Now over every thieving side: a theft under way is worked; else one starts when a squad has a mark.
function St.Tick(now)
	local units, squads, hostile = TW.Units.All(), TW.Infantry and TW.Infantry.Squads or {}, TW.BasesHostile
	for _, thief in ipairs(TW.ActiveBases()) do
		local trait = thief.TW_Preset
		if trait and trait.Thieves and not thief.TW_FallAt then
			local job = St.Jobs[thief]
			if job then St.Work(thief, job, now, squads, hostile) else
				for _, squad in ipairs(squads) do
					local unit = squad.Base == thief and St.Free(squad, now) and St.Pick(squad, units, now, squads, hostile)
					if unit then
						St.Jobs[thief] = { Squad = squad, Unit = unit, Until = now + St.GIVE_UP }
						St.Work(thief, St.Jobs[thief], now, squads, hostile)
						break
					end
				end
			end
		end
	end
end

if hook and hook.Add then hook.Add("TW_BaseRemoved", "TW_Steal", function(base) St.Jobs[base] = nil end) end
if timer and timer.Create then
	timer.Create("TW_Steal", St.EVERY, 0, function()
		if TW.CV.Enabled:GetBool() then St.Tick(CurTime()) end
	end)
end

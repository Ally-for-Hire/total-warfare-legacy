-- Live smoke of the player layer (dev only, never shipped): `lua_openscript pb/dev/smoke_features.lua` on the server.
-- First run with no war: starts a 2-side war and puts the first human on a side. Later runs: exercise each player
-- feature once inside pcall and write what happened to data/pb_live/features.json (errors are data, never fatal).
local out, ply = { At = CurTime(), Map = game.GetMap(), Steps = {} }, player.GetHumans()[1]
local function Step(name, fn)
	local ok, firstResult, secondResult = pcall(fn)
	out.Steps[#out.Steps + 1] = { Name = name, OK = ok, A = ok and tostring(firstResult) or nil, B = ok and tostring(secondResult) or nil, Err = not ok and tostring(firstResult) or nil }
end
local function EnemyOf(mine)
	for _, unit in ipairs(PB.Units.All()) do
		if unit.Alive and IsValid(unit.Base) and PB.BasesHostile(unit.Base, mine) and unit.Pos then return unit end
	end
end

local bases = PB.ActiveBases()
out.Bases, out.Units, out.Squads, out.Player = #bases, PB.Units.Count(), #(PB.Infantry.All() or {}), IsValid(ply) and ply:Nick() or "none"
if #bases < 2 then
	Step("war_start", function() PB.War.Start(ply, { sides = 2 }) return #PB.ActiveBases() end)
	if IsValid(ply) then Step("join", function() ply.PB_FactionID = PB.ActiveBases()[1]:GetPersistID() return PB.PlayerBase(ply) end) end
else
	local mine = IsValid(ply) and PB.PlayerBase(ply)
	if IsValid(ply) and not IsValid(mine) then ply.PB_FactionID = bases[1]:GetPersistID() mine = bases[1] end
	out.Side = IsValid(mine) and mine:GetFactionName() or "none"
	local now = CurTime()
	Step("career_award", function()
		local promo = PB.Campaign.Award(ply, "v")
		return ply:GetNW2String("PB_Title") .. " score " .. ply:GetNW2Int("PB_Score") .. " next " .. ply:GetNW2Int("PB_NextAt"), promo
	end)
	Step("streak", function() for _ = 1, 3 do PB.Campaign.Streak(ply) end return ply:GetNW2Int("PB_Streak"), ply:GetNW2Int("PB_Free") end)
	Step("strike_smoke", function()
		local enemy = EnemyOf(mine)
		return PB.Strike.PlayerCall(ply, "smoke", enemy and enemy.Pos or ply:GetPos() + ply:GetForward() * 1500, now)
	end)
	Step("spot", function()
		local enemy = EnemyOf(mine)
		if not enemy then return false, "no enemy unit" end
		ply:SetEyeAngles((enemy.Pos + Vector(0, 0, 60) - ply:GetShootPos()):Angle())
		local ok, result = PB.Escort.Spot(ply, now + 100)
		return ok, ok and ("spotted " .. tostring(result.Role) .. " until " .. tostring(result.SpotUntil)) or result
	end)
	Step("wingman", function() local ok, result = PB.Escort.Wing(ply) return ok, ok and (tostring(result.Role) .. " order " .. tostring(result.Order and result.Order.Type)) or result end)
	Step("escort", function() return PB.Escort.Request(ply) end)
	Step("contract_offer", function() PB.Contract.NextAt = 0 return ply:GetNW2Vector("PB_Contract") end)
	Step("drop", function()
		local zone = PB.War.Hot or ents.FindByClass("pb_zone")[1]
		if not IsValid(zone) then return false, "no zone" end
		PB.Drop.Spawn(zone)
		local count = 0
		for _, runner in pairs(PB.Drop.Runners) do if runner.Errand then count = count + 1 end end
		return tostring(PB.Drop.Ground) .. " crate " .. tostring(IsValid(PB.Drop.Crate)), count .. " runner(s)"
	end)
	Step("forts", function()
		local count = 0
		for _, ent in ipairs(ents.FindByClass("prop_physics")) do if ent:GetNW2Bool("PB_Fort") then count = count + 1 end end
		return count
	end)
	Step("mines", function() return #PB.Fort.Mines .. " laid", #PB.Fort.Known .. " known fields" end)
	Step("wrecks", function() return #PB.Drop.Wrecks .. " wrecks to salvage" end)
	Step("enlisted", function()
		local count = 0
		for _, design in pairs(PB.Vehicles.Library) do if design.EnlistedBy then count = count + 1 end end
		return count .. " enlisted designs"
	end)
	Step("officers", function()
		local count, broken = 0, nil
		for _, squad in ipairs(PB.Infantry.All()) do
			if IsValid(squad.Officer) then count = count + 1 if not broken then PB.Infantry.Break(squad, now) broken = squad.BrokenUntil end end
		end
		return count, broken
	end)
	Step("alarm", function() PB.Strike.Defend(now) return ply:GetNW2Float("PB_Alarm") end)
	Step("blast_wreck", function()
		for _, ent in ipairs(ents.FindByClass("prop_physics")) do
			if ent:GetNW2Bool("PB_Fort") then PB.Blast(ent:GetPos(), 6) return "blasted fort at " .. tostring(ent:GetPos()) end
		end
		return "no fort"
	end)
	Step("medic", function() ply:SetHealth(50) return PB.Resupply.Medic(ply, now + 100) end)
	Step("frag", function()
		local squad = PB.Infantry.Squads[1]
		local member = squad and squad.Members[1]
		if not IsValid(member) then return false, "no squad" end
		return PB.Infantry.Throw(member, member:GetPos() + member:GetForward() * 400, true), tostring(member:GetPos())
	end)
	Step("vet_squad", function()
		local squad = PB.Infantry.Squads[1]
		if not squad then return false, "no squad" end
		PB.Infantry.CreditKill(squad) PB.Infantry.CreditKill(squad)
		return "vet " .. tostring(squad.Vet), squad.Kills .. " kills"
	end)
	Step("merge", function() return #PB.Infantry.MergePlan(PB.Infantry.Squads) .. " pairs to merge" end)
	Step("orders", function()
		local enemy = EnemyOf(mine)
		if not enemy then return false, "no enemy unit" end
		return #PB.Escort.OrdersReveal(PB.Units.All(), enemy.Base, enemy.Pos) .. " forces an officer there would give away"
	end)
	Step("report", function() local report = PB.Campaign.Report(PB.Campaign.Today) return report and report.Name, report and report.Score end)
end
file.CreateDir("pb_live")
file.Write("pb_live/features.json", util.TableToJSON(out, true))
print("[PB smoke] wrote pb_live/features.json: " .. #out.Steps .. " steps")

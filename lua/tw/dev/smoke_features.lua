-- Live smoke of the player layer (dev only, never shipped): `lua_openscript tw/dev/smoke_features.lua` on the server.
-- First run with no war: starts a 2-side war and puts the first human on a side. Later runs: exercise each player
-- feature once inside pcall and write what happened to data/tw_live/features.json (errors are data, never fatal).
local out, ply = { At = CurTime(), Map = game.GetMap(), Steps = {} }, player.GetHumans()[1]
local function Step(name, fn)
	local ok, firstResult, secondResult = pcall(fn)
	out.Steps[#out.Steps + 1] = { Name = name, OK = ok, A = ok and tostring(firstResult) or nil, B = ok and tostring(secondResult) or nil, Err = not ok and tostring(firstResult) or nil }
end
local function EnemyOf(mine)
	for _, unit in ipairs(TW.Units.All()) do
		if unit.Alive and IsValid(unit.Base) and TW.BasesHostile(unit.Base, mine) and unit.Pos then return unit end
	end
end

local bases = TW.ActiveBases()
out.Bases, out.Units, out.Squads, out.Player = #bases, TW.Units.Count(), #(TW.Infantry.All() or {}), IsValid(ply) and ply:Nick() or "none"
if #bases < 2 then
	Step("war_start", function() TW.War.Start(ply, { sides = 2 }) return #TW.ActiveBases() end)
	if IsValid(ply) then Step("join", function() ply.TW_FactionID = TW.ActiveBases()[1]:GetPersistID() return TW.PlayerBase(ply) end) end
else
	local mine = IsValid(ply) and TW.PlayerBase(ply)
	if IsValid(ply) and not IsValid(mine) then ply.TW_FactionID = bases[1]:GetPersistID() mine = bases[1] end
	out.Side = IsValid(mine) and mine:GetFactionName() or "none"
	local now = CurTime()
	Step("career_award", function()
		local promo = TW.Campaign.Award(ply, "v")
		return ply:GetNW2String("TW_Title") .. " score " .. ply:GetNW2Int("TW_Score") .. " next " .. ply:GetNW2Int("TW_NextAt"), promo
	end)
	Step("streak", function() for _ = 1, 3 do TW.Campaign.Streak(ply) end return ply:GetNW2Int("TW_Streak"), ply:GetNW2Int("TW_Free") end)
	Step("strike_smoke", function()
		local enemy = EnemyOf(mine)
		return TW.Strike.PlayerCall(ply, "smoke", enemy and enemy.Pos or ply:GetPos() + ply:GetForward() * 1500, now)
	end)
	Step("spot", function()
		local enemy = EnemyOf(mine)
		if not enemy then return false, "no enemy unit" end
		ply:SetEyeAngles((enemy.Pos + Vector(0, 0, 60) - ply:GetShootPos()):Angle())
		local ok, result = TW.Escort.Spot(ply, now + 100)
		return ok, ok and ("spotted " .. tostring(result.Role) .. " until " .. tostring(result.SpotUntil)) or result
	end)
	Step("wingman", function() local ok, result = TW.Escort.Wing(ply) return ok, ok and (tostring(result.Role) .. " order " .. tostring(result.Order and result.Order.Type)) or result end)
	Step("escort", function() return TW.Escort.Request(ply) end)
	Step("contract_offer", function() TW.Contract.NextAt = 0 return ply:GetNW2Vector("TW_Contract") end)
	Step("drop", function()
		local zone = TW.Regions and TW.Regions.All()[1]
		if not IsValid(zone) then return false, "no zone" end
		TW.Drop.Spawn(zone)
		local count = 0
		for _, runner in pairs(TW.Drop.Runners) do if runner.Errand then count = count + 1 end end
		return tostring(TW.Drop.Ground) .. " crate " .. tostring(IsValid(TW.Drop.Crate)), count .. " runner(s)"
	end)
	Step("forts", function()
		local count = 0
		for _, ent in ipairs(ents.FindByClass("prop_physics")) do if ent:GetNW2Bool("TW_Fort") then count = count + 1 end end
		return count
	end)
	Step("mines", function() return #TW.Fort.Mines .. " laid", #TW.Fort.Known .. " known fields" end)
	Step("wrecks", function() return #TW.Drop.Wrecks .. " wrecks to salvage" end)
	Step("enlisted", function()
		local count = 0
		for _, design in pairs(TW.Vehicles.Library) do if design.EnlistedBy then count = count + 1 end end
		return count .. " enlisted designs"
	end)
	Step("officers", function()
		local count, broken = 0, nil
		for _, squad in ipairs(TW.Infantry.All()) do
			if IsValid(squad.Officer) then count = count + 1 if not broken then TW.Infantry.Break(squad, now) broken = squad.BrokenUntil end end
		end
		return count, broken
	end)
	Step("alarm", function() TW.Strike.Defend(now) return ply:GetNW2Float("TW_Alarm") end)
	Step("blast_wreck", function()
		for _, ent in ipairs(ents.FindByClass("prop_physics")) do
			if ent:GetNW2Bool("TW_Fort") then TW.Blast(ent:GetPos(), 6) return "blasted fort at " .. tostring(ent:GetPos()) end
		end
		return "no fort"
	end)
	Step("medic", function() ply:SetHealth(50) return TW.Resupply.Medic(ply, now + 100) end)
	Step("frag", function()
		local squad = TW.Infantry.Squads[1]
		local member = squad and squad.Members[1]
		if not IsValid(member) then return false, "no squad" end
		return TW.Infantry.Throw(member, member:GetPos() + member:GetForward() * 400, true), tostring(member:GetPos())
	end)
	Step("vet_squad", function()
		local squad = TW.Infantry.Squads[1]
		if not squad then return false, "no squad" end
		TW.Infantry.CreditKill(squad) TW.Infantry.CreditKill(squad)
		return "vet " .. tostring(squad.Vet), squad.Kills .. " kills"
	end)
	Step("merge", function() return #TW.Infantry.MergePlan(TW.Infantry.Squads) .. " pairs to merge" end)
	Step("orders", function()
		local enemy = EnemyOf(mine)
		if not enemy then return false, "no enemy unit" end
		return #TW.Escort.OrdersReveal(TW.Units.All(), enemy.Base, enemy.Pos) .. " forces an officer there would give away"
	end)
	Step("report", function() local report = TW.Campaign.Report(TW.Campaign.Today) return report and report.Name, report and report.Score end)
end
file.CreateDir("tw_live")
file.Write("tw_live/features.json", util.TableToJSON(out, true))
print("[TW smoke] wrote tw_live/features.json: " .. #out.Steps .. " steps")

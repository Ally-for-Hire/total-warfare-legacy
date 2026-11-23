-- Live smoke of the player layer (dev only, never shipped): `lua_openscript pb/dev/smoke_features.lua` on the server.
-- First run with no war: starts a 2-side war and puts the first human on a side. Later runs: exercise each player
-- feature once inside pcall and write what happened to data/pb_live/features.json (errors are data, never fatal).
local out, ply = { At = CurTime(), Map = game.GetMap(), Steps = {} }, player.GetHumans()[1]
local function Step(name, fn)
	local ok, a, b = pcall(fn)
	out.Steps[#out.Steps + 1] = { Name = name, OK = ok, A = ok and tostring(a) or nil, B = ok and tostring(b) or nil, Err = not ok and tostring(a) or nil }
end
local function EnemyOf(mine)
	for _, u in ipairs(PB.Units.All()) do
		if u.Alive and IsValid(u.Base) and PB.BasesHostile(u.Base, mine) and u.Pos then return u end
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
		local e = EnemyOf(mine)
		return PB.Strike.PlayerCall(ply, "smoke", e and e.Pos or ply:GetPos() + ply:GetForward() * 1500, now)
	end)
	Step("spot", function()
		local e = EnemyOf(mine)
		if not e then return false, "no enemy unit" end
		ply:SetEyeAngles((e.Pos + Vector(0, 0, 60) - ply:GetShootPos()):Angle())
		local ok, r = PB.Escort.Spot(ply, now + 100)
		return ok, ok and ("spotted " .. tostring(r.Role) .. " until " .. tostring(r.SpotUntil)) or r
	end)
	Step("wingman", function() local ok, r = PB.Escort.Wing(ply) return ok, ok and (tostring(r.Role) .. " order " .. tostring(r.Order and r.Order.Type)) or r end)
	Step("escort", function() return PB.Escort.Request(ply) end)
	Step("contract_offer", function() PB.Contract.NextAt = 0 return ply:GetNW2Vector("PB_Contract") end)
	Step("drop", function()
		local z = PB.War.Hot or ents.FindByClass("pb_zone")[1]
		if not IsValid(z) then return false, "no zone" end
		PB.Drop.Spawn(z)
		local n = 0
		for _, u in pairs(PB.Drop.Runners) do if u.Errand then n = n + 1 end end
		return tostring(PB.Drop.Ground) .. " crate " .. tostring(IsValid(PB.Drop.Crate)), n .. " runner(s)"
	end)
	Step("forts", function()
		local n = 0
		for _, e in ipairs(ents.FindByClass("prop_physics")) do if e:GetNW2Bool("PB_Fort") then n = n + 1 end end
		return n
	end)
	Step("mines", function() return #PB.Fort.Mines .. " laid", #PB.Fort.Known .. " known fields" end)
	Step("wrecks", function() return #PB.Drop.Wrecks .. " wrecks to salvage" end)
	Step("enlisted", function()
		local n = 0
		for _, e in pairs(PB.Vehicles.Library) do if e.EnlistedBy then n = n + 1 end end
		return n .. " enlisted designs"
	end)
	Step("officers", function()
		local n, broken = 0, nil
		for _, s in ipairs(PB.Infantry.All()) do
			if IsValid(s.Officer) then n = n + 1 if not broken then PB.Infantry.Break(s, now) broken = s.BrokenUntil end end
		end
		return n, broken
	end)
	Step("alarm", function() PB.Strike.Defend(now) return ply:GetNW2Float("PB_Alarm") end)
	Step("blast_wreck", function()
		for _, e in ipairs(ents.FindByClass("prop_physics")) do
			if e:GetNW2Bool("PB_Fort") then PB.Blast(e:GetPos(), 6) return "blasted fort at " .. tostring(e:GetPos()) end
		end
		return "no fort"
	end)
	Step("medic", function() ply:SetHealth(50) return PB.Resupply.Medic(ply, now + 100) end)
	Step("frag", function()
		local s = PB.Infantry.Squads[1]
		local n = s and s.Members[1]
		if not IsValid(n) then return false, "no squad" end
		return PB.Infantry.Throw(n, n:GetPos() + n:GetForward() * 400, true), tostring(n:GetPos())
	end)
	Step("vet_squad", function()
		local s = PB.Infantry.Squads[1]
		if not s then return false, "no squad" end
		PB.Infantry.CreditKill(s) PB.Infantry.CreditKill(s)
		return "vet " .. tostring(s.Vet), s.Kills .. " kills"
	end)
	Step("merge", function() return #PB.Infantry.MergePlan(PB.Infantry.Squads) .. " pairs to merge" end)
	Step("orders", function()
		local e = EnemyOf(mine)
		if not e then return false, "no enemy unit" end
		return #PB.Escort.OrdersReveal(PB.Units.All(), e.Base, e.Pos) .. " forces an officer there would give away"
	end)
	Step("report", function() local b = PB.Campaign.Report(PB.Campaign.Today) return b and b.Name, b and b.Score end)
end
file.CreateDir("pb_live")
file.Write("pb_live/features.json", util.TableToJSON(out, true))
print("[PB smoke] wrote pb_live/features.json: " .. #out.Steps .. " steps")

-- General vehicle design, the layer above requirements: who is building (money, people, factories, land, where they
-- expect to fight, what they fear) and what job they need done. Every requirement comes out of those, with its reason.
-- No vehicle and no real country is named. Pure Lua.
TW = TW or {}
local Maker = TW.VehMaker or {}
TW.VehMaker = Maker

local max, min = math.max, math.min

--- Maker fields, each 0..1 unless said: money, people (soldiers to spare), care (what a crew's life is worth to them),
--- soft (how soft the ground is), hills, roads (how good), far (how far from home they fight), bridges (tonnes the
--- weakest one takes), width (metres their railways pass), enemy ("tankgun", "autocannon" or "hmg").
function Maker.Brief(maker, job)
	local why = {}
	local function Why(text) why[#why + 1] = text end
	local money, enemy = maker.money, maker.enemy
	local req = { goal = job .. " for " .. maker.name, money = money, maxWidth = maker.width, obscurants = money >= 0.25,
		clearance = 0.43 + 0.07 * maker.soft, depression = math.floor(4 + 6 * maker.hills + 0.5),
		groundPressure = math.floor(105 - 30 * maker.soft + 0.5), ground = "soft",
		daysOut = 1 + math.floor(3 * maker.far + 0.5), why = why }
	local shortCrew = maker.people < 0.5
	if money < 0.35 then req.industry = "cast" Why("little money: cast what can be cast") end
	if maker.hills > 0.5 then Why("hilly land: the gun must aim well down over a crest") end
	local function Wheels()
		if maker.roads >= 0.7 and maker.soft < 0.5 then
			req.ground = "road"
			Why("good roads and firm ground: wheels drive there themselves")
			return true
		end
	end
	local function Turret(loaderSaves)
		if loaderSaves and (shortCrew or maker.bridges < 52) then
			req.turretCrew, req.loader = 2, "auto"
			Why(shortCrew and "short of soldiers: a machine loads the gun" or "weak bridges: a machine loader shrinks the turret")
		else
			req.turretCrew, req.loader = 3, "man"
		end
	end
	if job == "tank" then
		req.gun = (shortCrew or maker.bridges < 52) and "cannon125" or "cannon120"
		req.rounds, req.coax, req.arc = 42, true, 60
		req.frontThreat = enemy
		req.sideThreat = enemy == "tankgun" and "autocannon" or "hmg"
		req.powerPerTonne = 13 + math.floor(11 * money * (0.5 + 0.5 * maker.far) + 0.5)
		req.maxMass = maker.bridges < 70 and maker.bridges or nil
		req.hunterKiller = money >= 0.8
		req.upgraded = money >= 0.45 and money < 0.8
		Turret(true)
		-- a country that fights on its own doorstep and cannot replace crews puts the engine in front of them
		if maker.care >= 0.9 and maker.far < 0.3 then
			req.rearDoor, req.turretCrew, req.loader = true, 3, "man"
			Why("every crew counts and home is close: the engine goes in front of them, with a door at the back")
		elseif maker.far < 0.3 and money < 0.5 and maker.care < 0.9 then
			req.mount, req.turretCrew, req.loader, req.coax = "casemate", 2, "man", false
			Why("defending home on little money: no turret, just the gun in the hull")
		end
	elseif job == "carrier" then
		req.frontThreat = money >= 0.5 and "autocannon" or "hmg"
		req.sideThreat = "hmg"
		req.dismounts = shortCrew and 7 or 9
		req.powerPerTonne = 15 + math.floor(5 * money + 0.5)
		if money >= 0.55 and enemy ~= "hmg" then
			req.gun, req.rounds, req.coax = "auto30", 400, true
			req.turretCrew, req.loader = shortCrew and 0 or 2, "auto"
			Why("can afford a cannon: the carrier fights beside its soldiers")
		else
			req.gun, req.rounds, req.turretCrew = "hmg127", 400, 0
			Why("the carrier only delivers: a machine gun is enough")
		end
		Wheels()
	elseif job == "gunline" then
		req.gun, req.rounds, req.rearDoor = "howitzer155", 40, true
		req.frontThreat, req.sideThreat = "hmg", "rifle"
		req.turretCrew, req.loader = shortCrew and 2 or 3, shortCrew and "auto" or "man"
		req.powerPerTonne = 13 + math.floor(5 * money + 0.5)
		req.depression = 3
		Why("it fires from far behind: armour only against shell splinters, a door to feed it shells")
		Wheels()
	else -- "scout"
		req.gun, req.rounds, req.turretCrew, req.hullCrew = "hmg127", 300, 0, 3
		req.frontThreat, req.sideThreat = money >= 0.5 and "hmg" or "rifle", "rifle"
		req.powerPerTonne = 18 + math.floor(8 * money + 0.5)
		req.maxWidth = min(maker.width, 2.6)
		Why("it looks and leaves: small, quick, thinly armoured")
		Wheels()
	end
	return req
end

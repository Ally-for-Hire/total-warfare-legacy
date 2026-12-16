-- Requirement sets for dev/tools/vehgen/veh.lua. Only needs and a maker's habits: nothing here names a layout.
local B = {}
local function Brief(order, name, t) B[name] = t order[#order + 1] = name end
local O = {}

Brief(O, "duel", { goal = "Win a tank duel and keep the crew alive", gun = "cannon120", rounds = 42, turretCrew = 3, loader = "man",
	frontThreat = "tankgun", sideThreat = "autocannon", depression = 9, powerPerTonne = 19, groundPressure = 85, ground = "soft",
	maxWidth = 3.75, clearance = 0.5, obscurants = true, hunterKiller = true, coax = true, daysOut = 3, industry = "welded" })
Brief(O, "massarmy", { goal = "Many cheap, low tanks that cross any bridge", gun = "cannon125", rounds = 44, turretCrew = 2,
	loader = "auto", frontThreat = "tankgun", sideThreat = "autocannon", depression = 5, powerPerTonne = 15, groundPressure = 90,
	ground = "soft", maxWidth = 3.6, clearance = 0.43, maxMass = 48, obscurants = true, coax = true, daysOut = 1, industry = "cast", money = 0.3 })
Brief(O, "crewfirst", { goal = "Never lose a crew; reload under armour from the rear", gun = "cannon120", rounds = 48, turretCrew = 3,
	loader = "man", rearDoor = true, frontThreat = "tankgun", sideThreat = "autocannon", depression = 8, powerPerTonne = 17,
	groundPressure = 95, ground = "soft", maxWidth = 3.75, clearance = 0.5, obscurants = true, coax = true, daysOut = 4, industry = "wedge" })
Brief(O, "nobodyupstairs", { goal = "Three crew side by side under the thickest armour, nobody in the turret", gun = "cannon125",
	rounds = 40, turretCrew = 0, hullCrew = 3, frontThreat = "tankgun", sideThreat = "autocannon", depression = 6, powerPerTonne = 21,
	groundPressure = 90, ground = "soft", maxWidth = 3.7, clearance = 0.5, obscurants = true, coax = true, daysOut = 2 })
Brief(O, "ambusher", { goal = "Kill tanks from a prepared position for the least money", gun = "cannon120", rounds = 40, turretCrew = 2,
	mount = "casemate", loader = "man", frontThreat = "tankgun", sideThreat = "hmg", depression = 6, powerPerTonne = 15,
	groundPressure = 90, ground = "soft", maxWidth = 3.5, clearance = 0.42, obscurants = true, daysOut = 2 })
Brief(O, "fightingcarrier", { goal = "Carry a squad with the tanks and fight beside them", gun = "auto30", rounds = 400, turretCrew = 2,
	loader = "auto", dismounts = 7, frontThreat = "autocannon", sideThreat = "hmg", depression = 7, powerPerTonne = 19,
	groundPressure = 75, ground = "soft", maxWidth = 3.4, clearance = 0.45, obscurants = true, coax = true, daysOut = 3 })
Brief(O, "artillery", { goal = "Throw heavy shells far and leave before the reply", gun = "howitzer155", rounds = 40, turretCrew = 3,
	loader = "man", rearDoor = true, frontThreat = "hmg", sideThreat = "rifle", depression = 3, powerPerTonne = 15,
	groundPressure = 95, ground = "soft", maxWidth = 3.6, clearance = 0.44, obscurants = true, daysOut = 2 })
Brief(O, "roadgun", { goal = "Rush a tank gun across a country by road", gun = "cannon120", rounds = 30, turretCrew = 3, loader = "man",
	frontThreat = "autocannon", sideThreat = "hmg", depression = 7, powerPerTonne = 19, ground = "road", maxWidth = 3.0,
	clearance = 0.48, obscurants = true, coax = true, daysOut = 2 })
Brief(O, "roadtroops", { goal = "Move a section far by road under small-arms and shell fire", gun = "hmg127", rounds = 400,
	turretCrew = 0, dismounts = 8, frontThreat = "autocannon", sideThreat = "hmg", depression = 8, powerPerTonne = 16,
	ground = "road", maxWidth = 3.0, clearance = 0.5, obscurants = true, daysOut = 3 })
Brief(O, "scout", { goal = "See first, report and get away", gun = "hmg127", rounds = 300, turretCrew = 0, hullCrew = 3,
	frontThreat = "hmg", sideThreat = "rifle", depression = 10, powerPerTonne = 24, ground = "road", maxWidth = 2.5,
	clearance = 0.42, daysOut = 4 })

-- two briefs a decade and a budget apart: the same machine must give two very different tanks
Brief(O, "richandheavy", { goal = "Money and bridges are no limit: hit first, move fast, keep four men alive", gun = "cannon120",
	rounds = 40, turretCrew = 3, loader = "man", money = 1.0, arc = 60, frontThreat = "tankgun", sideThreat = "autocannon",
	depression = 10, powerPerTonne = 24, groundPressure = 100, ground = "soft", maxWidth = 3.66, clearance = 0.48,
	obscurants = true, hunterKiller = true, coax = true, daysOut = 4 })
Brief(O, "tightandmodern", { goal = "Match it at 55 tonnes with three men and an older factory", gun = "cannon125", rounds = 41,
	turretCrew = 2, loader = "auto", money = 0.65, arc = 60, upgraded = true, frontThreat = "tankgun", sideThreat = "autocannon",
	depression = 5, powerPerTonne = 21, groundPressure = 92, ground = "soft", maxWidth = 3.5, clearance = 0.47, maxMass = 56,
	obscurants = true, hunterKiller = true, coax = true, daysOut = 2 })

return B, O

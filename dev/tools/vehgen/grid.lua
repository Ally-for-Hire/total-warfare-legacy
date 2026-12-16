-- Every maker with every job: `luajit dev/tools/vehgen/veh.lua <out.json> grid` builds them all.
local MAKERS = {
	{ name = "Rich, fights far away", money = 1, people = 0.7, care = 0.8, soft = 0.5, hills = 0.8, roads = 0.5, far = 1,
		bridges = 80, width = 3.7, enemy = "tankgun" },
	{ name = "Huge army, little money", money = 0.3, people = 0.9, care = 0.3, soft = 0.8, hills = 0.2, roads = 0.3,
		far = 0.5, bridges = 48, width = 3.6, enemy = "tankgun" },
	{ name = "Small, defends home", money = 0.7, people = 0.2, care = 1, soft = 0.3, hills = 0.9, roads = 0.6, far = 0.1,
		bridges = 70, width = 3.7, enemy = "tankgun" },
	{ name = "Middle power, long roads", money = 0.6, people = 0.4, care = 0.7, soft = 0.3, hills = 0.4, roads = 0.9,
		far = 0.8, bridges = 55, width = 3.4, enemy = "tankgun" },
	{ name = "Poor, guards its border", money = 0.4, people = 0.6, care = 0.5, soft = 0.6, hills = 0.3, roads = 0.4,
		far = 0.1, bridges = 50, width = 3.4, enemy = "autocannon" },
}
local JOBS = { "tank", "carrier", "gunline", "scout" }

local B, O = {}, {}
for _, maker in ipairs(MAKERS) do
	for _, job in ipairs(JOBS) do
		local name = maker.name .. " | " .. job
		B[name] = TW.VehMaker.Brief(maker, job)
		O[#O + 1] = name
	end
end
return B, O

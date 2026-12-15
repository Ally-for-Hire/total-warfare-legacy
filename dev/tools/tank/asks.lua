-- Variety: the same ask three times, then random asks drawn from wide but real requirement ranges.
--   luajit dev/tools/tank/tank.lua out.json dev/tools/tank/asks.lua
local briefs = dofile("dev/tools/tank/briefs.lua")
local asks = {}
for i = 1, 3 do
	local a = {}
	for k, v in pairs(briefs[1]) do a[k] = v end
	a.name, a.seed = "Abrams brief, asked again (" .. i .. ")", i
	asks[#asks + 1] = a
end
math.randomseed(7)
local function Pick(list) return list[math.random(#list)] end
local function Between(a, b) return a + (b - a) * math.random() end
for i = 1, 7 do
	local front = Pick({ 0, 0.02, 0.1, 0.3, 0.5, 0.7 })
	local gun = Pick({ false, 0.0127, 0.03, 0.105, 0.125 })
	local a = {
		front = front, side = front > 0 and math.max(0.008, front * Between(0.08, 0.2)) or 0, top = front * 0.06, rod = Between(0, 1),
		arc = gun and Pick({ 60, 90, 360 }) or 0, gun = gun or nil, depression = math.floor(Between(4, 11)), rounds = gun and (gun > 0.05 and 40 or 600) or nil,
		crew = math.random(2, 4), speed = math.floor(Between(45, 100)), range = math.floor(Between(300, 800)), soil = Pick({ 80, 100, 200, 450 }),
		width = Between(2.4, 3.7), money = Between(0.1, 1), people = Between(0.2, 1), plate = Between(0.02, 0.35), gain = Between(1, 1.9),
		guess = 8 + front * 80, worth = { mass = Between(0.2, 1.2), size = Between(0.5, 10), life = Between(1, 15) }, seed = i,
	}
	if math.random() < 0.4 then a.troops = math.random(4, 9) elseif front == 0 and math.random() < 0.6 then a.cargo, a.load = Between(4, 14), Between(1, 6) end
	a.name = string.format("Random ask %d", i)
	a.fights = string.format("%s armour, %s, %s, %d km/h, soil %d kPa, %.1f m wide", front == 0 and "no" or string.format("%.0f mm", front * 1000),
		gun and string.format("%.0f mm gun", gun * 1000) or "no gun", a.troops and (a.troops .. " soldiers") or a.cargo and string.format("%.0f m3 cargo", a.cargo) or "no load",
		a.speed, a.soil, a.width)
	asks[#asks + 1] = a
end
return asks

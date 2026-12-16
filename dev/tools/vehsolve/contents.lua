-- What has to be inside a turret, at its real size, and the ways of placing it. y = 0 is the turret ring (the hull
-- roof); below it is the basket inside the hull. A box is { x0, x1, y0, y1, z0, z1, what = ..., who = ... }.
local Contents = {}

local max, min, rad, sin, tan = math.max, math.min, math.rad, math.sin, math.tan

Contents.GUN = {
	-- back: trunnion to breech face; half: breech half width; round: length of the longest piece handled
	[120] = { back = 1.05, recoil = 0.37, half = 0.27, round = 0.99, perRound = 0.021, long = 7.1 },
	[125] = { back = 0.95, recoil = 0.32, half = 0.26, round = 0.69, perRound = 0.019, long = 6.9 },
	-- belt fed: no loader, nothing handled; tube, long: barrel radius and length from the pivot's mount
	[30] = { back = 0.62, recoil = 0.05, half = 0.16, round = 0.29, belt = true, tube = 0.04, long = 3.0 },
}

local function Box(what, who, x0, x1, y0, y1, z0, z1) return { x0, x1, y0, y1, z0, z1, what = what, who = who } end

--- Arrangements: who sits up in the turret and where the rounds wait. Cost is the technology it takes (0..1).
Contents.ARRANGEMENTS = {
	{ id = "three crew, loader, rounds behind", up = 3, store = "rack", cost = 0 },
	{ id = "two crew, loading carousel under them", up = 2, store = "carousel", cost = 0.25 },
	{ id = "two crew, loading magazine behind", up = 2, store = "magazine", cost = 0.6 },
	{ id = "nobody up, carousel under the gun", up = 0, store = "carousel", cost = 0.8 },
	{ id = "nobody up, magazine behind the gun", up = 0, store = "magazine", cost = 0.85 },
	{ id = "two crew, belt-fed gun", up = 2, store = "belt", cost = 0 },
}

--- Side view first: how high the gun sits and where things stand along the turret; then across.
function Contents.Place(arr, req)
	local gun = Contents.GUN[req.gun]
	-- the gun must dip over a hull roof reaching about 3.2 m ahead of its pivot: that alone sets how high it sits
	local ty = 3.2 * tan(rad(req.depression))
	local zt = 0.65
	local boxes = {}
	local function Add(...) boxes[#boxes + 1] = Box(...) end
	local rise = gun.back * sin(rad(req.depression))
	Add("breech", "gun", -gun.half, gun.half, ty - 0.24, ty + 0.22 + rise, zt - gun.back, zt + 0.1)
	Add("recoil", "gun", -gun.half * 0.7, gun.half * 0.7, ty - 0.18, ty + 0.18, zt - gun.back - gun.recoil, zt - gun.back)
	local floor = arr.store == "carousel" and -0.55 or -1.1
	if arr.store == "carousel" then Add("carousel", "ammo", -1.05, 1.05, -1.1, -0.57, -1.05, 1.05) end
	local seat = floor + 0.15
	local rear = zt - gun.back - gun.recoil
	local x = gun.half + 0.05
	if arr.up == 3 then
		Add("gunner", "crew", -x - 0.55, -x, seat, seat + 1.05, 0.0, 0.62)
		Add("commander", "crew", -x - 0.55, -x, seat + 0.3, seat + 1.3, -0.72, -0.05)
		Add("loader, standing", "crew", x, x + 0.8, floor, floor + 1.72, -0.75, 0.35)
		rear = min(rear, -0.75)
	elseif arr.up == 2 then
		Add("gunner", "crew", -x - 0.55, -x, seat, seat + 1.08, -0.3, 0.4)
		Add("commander", "crew", x, x + 0.55, seat, seat + 1.12, -0.45, 0.25)
		rear = min(rear, -0.45)
	end
	if arr.store == "rack" or arr.store == "magazine" then
		-- one layer of rounds lying nose-forward, as many across as the ready count needs
		local across = arr.store == "rack" and 9 or 11
		local w = across * 0.17 / 2
		local layers = max(1, math.ceil((arr.store == "rack" and 17 or 22) / across))
		Add(arr.store == "rack" and "ready rounds" or "loading magazine", "ammo", -w, w, 0.04, 0.04 + layers * 0.19 + (arr.store == "magazine" and 0.12 or 0),
			rear - 0.1 - gun.round - 0.1, rear - 0.1)
	end
	return boxes, ty, zt, gun
end

return Contents

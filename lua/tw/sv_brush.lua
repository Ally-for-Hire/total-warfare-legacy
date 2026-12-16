-- Concealment: what a soldier can spot through the map's brush and fog. The map file's static props that are bushes,
-- reeds or trees fill a grid once; a sight line through them shortens how far a man is noticed, and fog thick enough to
-- hide the world hides men too. Spotting only: no trace, bullet or cover test reads this. A map with neither costs one test.
TW = TW or {}
local B = TW.Brush or {}
TW.Brush = B

local CurTime, IsValid, Vector = CurTime, IsValid, Vector
local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local CELL, TALL, TREE_TALL = 128, 120, 90
-- A man is noticed through brush within OPEN / (1 + thickness), never closer than NEAR; one who just fired (FLASH s)
-- gives himself away; one already being watched is held to HOLD times that.
local OPEN, NEAR, FLASH, HOLD, REMEMBER = 2400, 300, 2, 1.6, 4
local STEPS, CELL_MAX, MAX_PROPS, DENSE_AT = 24, 2, 65536, 150
B.NEAR = NEAR

local THICK = { "bush", "bulrush", "reed", "shrub", "fern", "hedge", "cattail", "tallgrass", "tall_grass" }
local TREES = { "tree", "sosna", "topol", "pine", "birch", "willow" }
local NEVER = { "skybox", "card", "stump", "dead", "log" }

local function Has(name, words)
	for i = 1, #words do if string.find(name, words[i], 1, true) then return true end end
	return false
end

--- How much a map model hides: 1 brush, 0.35 a tree (trunk and low limbs), 0 anything else.
function B.Weight(model)
	local name = string.lower(string.match(model or "", "([^/\\]+)%.mdl$") or "")
	if Has(name, NEVER) then return 0 end
	if Has(name, THICK) then return 1 end
	if Has(name, TREES) then return 0.35 end
	return 0
end

function B.Reset()
	B.Cells, B.Count, B.Fog, B.Loaded = {}, 0, nil, false
end

local function Key(x, y) return (floor(x / CELL) + 2048) * 4096 + floor(y / CELL) + 2048 end

function B.Add(x, y, z, weight)
	if weight <= 0 then return end
	local key = Key(x, y)
	local cell = B.Cells[key]
	local top = z + (weight >= 1 and TALL or TREE_TALL)
	if not cell then
		cell = { D = 0, Low = z, Top = top, X = (floor(x / CELL) + 0.5) * CELL, Y = (floor(y / CELL) + 0.5) * CELL }
		B.Cells[key] = cell
	end
	cell.D, cell.Low, cell.Top = min(CELL_MAX, cell.D + weight), min(cell.Low, z), max(cell.Top, top)
	B.Count = B.Count + 1
end

--- The distance the map's fog hides everything at, from its entity text: nil without a fog that goes solid.
function B.FogOf(text)
	for block in string.gmatch(text or "", "%b{}") do
		if string.find(block, '"env_fog_controller"', 1, true) and string.match(block, '"fogenable"%s+"1"') then
			local far = tonumber(string.match(block, '"fogend"%s+"([%d%.]+)"') or "")
			local solid = tonumber(string.match(block, '"fogmaxdensity"%s+"([%d%.]+)"') or "") or 1
			if far and far >= 500 and solid >= 0.8 then return far end
		end
	end
end

-- Static props (game lump "sprp"): a model name table, a leaf table, then fixed-size entries that start with the
-- origin and carry the model index 24 bytes in. A compressed lump is left alone.
local function ReadProps(f)
	f:Seek(8 + 35 * 16)
	local ofs = f:ReadLong()
	if not ofs or ofs <= 0 then return end
	f:Seek(ofs)
	local lumps = f:ReadLong() or 0
	local at, len
	for i = 0, min(lumps, 16) - 1 do
		f:Seek(ofs + 4 + i * 16)
		local id = f:Read(4)
		f:ReadUShort() f:ReadUShort()
		local where, size = f:ReadLong(), f:ReadLong()
		if id == "prps" then at, len = where, size end
	end
	if not at or len < 12 then return end
	f:Seek(at)
	local models = f:ReadLong() or 0
	if models <= 0 or models > 4096 then return end
	local weights = {}
	for i = 0, models - 1 do weights[i] = B.Weight(string.match(f:Read(128) or "", "^%Z*")) end
	local leaves = f:ReadLong() or 0
	if leaves < 0 or leaves * 2 > len then return end
	f:Skip(leaves * 2)
	local props = f:ReadLong() or 0
	if props <= 0 or props > MAX_PROPS then return end
	local first = f:Tell()
	local size = floor((at + len - first) / props)
	if size < 26 then return end
	for i = 0, props - 1 do
		f:Seek(first + i * size)
		local x, y, z = f:ReadFloat(), f:ReadFloat(), f:ReadFloat()
		f:Skip(12)
		local weight = weights[f:ReadUShort() or -1]
		if weight and weight > 0 then B.Add(x, y, z, weight) end
	end
end

--- Reads the map once (first use).
function B.Load()
	B.Reset()
	B.Loaded = true
	local f = file and file.Open and file.Open("maps/" .. game.GetMap() .. ".bsp", "rb", "GAME")
	if not f then return end
	f:Seek(8)
	local ofs, len = f:ReadLong(), f:ReadLong()
	if ofs and len and ofs > 0 and len > 0 and len < 16 * 1024 * 1024 then
		f:Seek(ofs)
		B.Fog = B.FogOf(f:Read(len))
	end
	ReadProps(f)
	f:Close()
end

--- A map with enough brush to fight from.
function B.Dense()
	if not B.Loaded then B.Load() end
	return B.Count >= DENSE_AT
end

--- How much brush lies on the line from the eye to the aim point (the target's own clump counts half again).
function B.Thickness(eye, aim, dist)
	local dx, dy, dz = eye.x - aim.x, eye.y - aim.y, eye.z - aim.z
	local cells, total, last = B.Cells, 0, nil
	-- From the target back toward the eye, one cell a step; the viewer's own clump is looked out of.
	for i = 0, min(STEPS, floor(max(0, dist - CELL) / CELL)) do
		local t = i * CELL / max(dist, 1)
		local cell = cells[Key(aim.x + dx * t, aim.y + dy * t)]
		local z = aim.z + dz * t
		if cell and cell ~= last and z >= cell.Low - 40 and z <= cell.Top then
			total = total + cell.D * (i == 0 and 1.5 or 1)
			last = cell
		end
	end
	return total
end

--- True when Viewer cannot make out Target at Aim for the brush or fog between. Men and players on foot hide in
--- brush; a vehicle does not. Creatures hunt by smell: no fog, and brush counts half.
function B.Hides(viewer, target, aim, now)
	if not B.Loaded then B.Load() end
	if B.Count == 0 and not B.Fog then return false end
	local eye = viewer:GetPos()
	local dx, dy = aim.x - eye.x, aim.y - eye.y
	local dist = sqrt(dx * dx + dy * dy)
	if dist <= NEAR then return false end
	local smells = viewer.Arch ~= nil
	if B.Fog and not smells and dist > B.Fog then return true end
	if B.Count == 0 or not (target.TW_Squad or target:IsPlayer() or target:IsNPC()) then return false end
	if target:IsPlayer() and target:InVehicle() then return false end
	if now - (target.TW_Flash or -1e9) < FLASH then return false end
	local thick = B.Thickness(Vector(eye.x, eye.y, eye.z + 60), aim, dist)
	if thick <= 0 then return false end
	local reach = max(NEAR, OPEN / (1 + thick))
	if smells then reach = reach * 2 end
	if viewer.TW_Saw == target and now - (viewer.TW_SawAt or -1e9) < REMEMBER then reach = reach * HOLD end
	return dist > reach
end

--- The thickest brush within Radius of At (a place to break off into), or nil.
function B.Spot(at, radius)
	if not B.Loaded then B.Load() end
	local best, bestScore
	local span = floor(radius / CELL)
	for ix = -span, span do
		for iy = -span, span do
			local cell = B.Cells[Key(at.x + ix * CELL, at.y + iy * CELL)]
			if cell and cell.Low < at.z + 200 and cell.Top > at.z - 200 then
				local score = cell.D - (ix * ix + iy * iy) / (span * span + 1)
				if not bestScore or score > bestScore then best, bestScore = cell, score end
			end
		end
	end
	return best and Vector(best.X, best.Y, best.Low) or nil
end

B.Reset()

-- A muzzle flash shows through the leaves. Reads only: returning nothing leaves the bullets as they were.
hook.Add("EntityFireBullets", "TW_Brush", function(ent)
	if IsValid(ent) then ent.TW_Flash = CurTime() end
end)

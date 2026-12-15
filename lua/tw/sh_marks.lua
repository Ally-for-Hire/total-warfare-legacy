-- Markings (FACTIONS.md F8): hull numbers and the faction's insignia, drawn by the client (cl_marks.lua) flat on the
-- plates, after the style prototype (dev/prototypes/tank_style_generator.html). No entities and nothing for ACF to hit:
-- the server finds the anchors once per design by casting rays at the plates (turret sides, glacis, rear plate), and
-- each look entity (sent_prop2mesh) carries its part's anchors as the "tw_marks" entity modifier. The modifier stores
-- them in a networked string, so late joiners and saved dupes keep them.
-- Marks.Find runs on the server (it needs sv_kit.lua); Encode and Parse are shared.
TW = TW or {}
local Marks = {}
TW.Marks = Marks

local max, min, floor = math.max, math.min, math.floor

local FAR = 400 -- rays start this far out
local GLACIS_STEP = 3 -- the glacis is found by down rays this far apart, marched back from the nose
local CHALK = "e9e6dc" -- tier 0: a number chalked on bare steel
-- The livery's marking colour, second colour and insignia, by the prototype's palettes.
Marks.LIVERY = {
	woodland = { mark = "f2f0e4", accent = "c9c3a0", insignia = "diamond" },
	steppe = { mark = "f4e9c8", accent = "b33a2a", insignia = "hex" },
	desert = { mark = "1f1d18", accent = "2b2b2b", insignia = "chevron" },
	winter = { mark = "22262a", accent = "c2372f", insignia = "ring" },
	overwatch = { mark = "8fd0ff", accent = "3c8cff", insignia = "hex" },
	metro = { mark = "e9eef2", accent = "4a6c8c", insignia = "ring" },
	scrap = { mark = "f0a040", accent = "e8e2c8", insignia = "chevron" },
}
Marks.KINDS = { number = "n", chalk = "c", insignia = "i" }

--- The hull number of a design: three digits from its seed.
-- A marking is drawn by how tall it is on screen, never by a distance: full from FADE_FULL pixels, fading to nothing at
-- FADE_GONE, too small to see, so skipping it never shows.
local FADE_FULL, FADE_GONE = 2.5, 1

--- The opacity (0-1) of a marking Size units tall at Dist units, seen with a view of Focal pixels (screen pixels a unit
--- spans at 1 unit away).
function Marks.Fade(size, dist, focal)
	local pixels = size * focal / math.max(dist, 1)
	return math.max(0, math.min(1, (pixels - FADE_GONE) / (FADE_FULL - FADE_GONE)))
end

function Marks.Number(seed) return tostring(100 + floor(seed * 337) % 900) end

--- The markings of a design (Style.Shape shape at tier, Plates.Mesh plates): { livery, { part, kind, pos, normal, size,
--- text } },
--- pos on the plate and normal out of it, both in the dupe's frame. A ray that misses, or lands on the wrong part or
--- facing, leaves that marking off.
function Marks.Find(shape, tier, plates, liveryName, seed)
	local cast, toDupe = TW.Kit.PlateCaster(plates), TW.Slabs.ToDupe
	local turret, number = shape.T, Marks.Number(seed)
	local found = { livery = liveryName }
	-- facing(normal) says whether the plate faces the way this marking wants
	local function Mark(kind, text, size, from, dir, part, facing)
		local dist, normal, hitPart = cast(from, dir)
		if not dist or hitPart ~= part or not facing(normal) then return end
		local pos = { x = from.x + dir.x * dist, y = from.y + dir.y * dist, z = from.z + dir.z * dist }
		found[#found + 1] = { part = part, kind = kind, pos = toDupe(pos), normal = toDupe(normal), size = size, text = text }
	end
	local function Sideways(side) return function(n) return n.x * side > 0.6 end end

	local sideY = shape.TurY + turret.h * 0.52
	local length = turret.zf - turret.zr
	local numberSize = min(13, turret.h * 0.5)
	local numberKind = tier == 0 and "chalk" or "number"
	for _, side in ipairs({ -1, 1 }) do
		local numberZ = turret.dome and turret.zc or turret.zr + length * 0.3
		Mark(numberKind, number, numberSize, { x = side * FAR, y = sideY, z = numberZ }, { x = -side, y = 0, z = 0 }, "turret",
			Sideways(side))
		if tier >= 2 then
			local insignia = (Marks.LIVERY[liveryName] or Marks.LIVERY.woodland).insignia
			if turret.dome then -- a round turret has no flat side: the insignia goes on the hull side above the track
				local hullY = (shape.guard + shape.Hy) / 2
				Mark("insignia", insignia, min(14, (shape.Hy - shape.guard) * 0.9), { x = side * FAR, y = hullY, z = shape.z0 + (shape.z1 - shape.z0) * 0.3 },
					{ x = -side, y = 0, z = 0 }, "hull", Sideways(side))
			else
				Mark("insignia", insignia, min(13, turret.h * 0.5), { x = side * FAR, y = sideY, z = turret.zr + length * 0.68 },
					{ x = -side, y = 0, z = 0 }, "turret", Sideways(side))
			end
		end
	end
	if tier >= 1 then
		local glacisX, down = shape.W * 0.45, { x = 0, y = -1, z = 0 }
		local function OnGlacis(n) return n.z > 0.1 end
		-- the glacis: the first run of forward-facing hull plate seen from above, from the nose back
		local noseZ, backZ
		for z = shape.z1 - 1, shape.roofZ, -GLACIS_STEP do
			local dist, normal, part = cast({ x = glacisX, y = FAR, z = z }, down)
			if dist and part == "hull" and OnGlacis(normal) then
				noseZ, backZ = noseZ or z, z
			elseif noseZ then
				break
			end
		end
		if noseZ then Mark("number", number, 8, { x = glacisX, y = FAR, z = (noseZ + backZ) / 2 }, down, "hull", OnGlacis) end
		Mark("number", number, 9, { x = 0, y = (shape.guard + shape.Hy) / 2, z = -FAR }, { x = 0, y = 0, z = 1 }, "hull",
			function(n) return n.z < -0.5 end)
	end
	return found
end

local function Round(v) return floor(v * 10 + 0.5) / 10 end

--- One look entity's markings (a Marks.Find list) as its networked string: "mark accent;kind,x,y,z,nx,ny,nz,size,text;...", positions
--- relative to the entity's origin (its angles are zero). Colours are hex; tier 0 marks in chalk.
function Marks.Encode(marks, origin)
	local livery = Marks.LIVERY[marks.livery] or Marks.LIVERY.woodland
	local out = { livery.mark .. " " .. livery.accent }
	for _, mark in ipairs(marks) do
		local p, n = mark.pos, mark.normal
		out[#out + 1] = string.format("%s,%s,%s,%s,%.2f,%.2f,%.2f,%s,%s", Marks.KINDS[mark.kind], Round(p.x - origin.x),
			Round(p.y - origin.y), Round(p.z - origin.z), n.x, n.y, n.z, Round(mark.size), mark.text)
	end
	return table.concat(out, ";")
end

local function Colour(hex)
	local value = tonumber(hex, 16) or 0xffffff
	return { r = floor(value / 65536) % 256, g = floor(value / 256) % 256, b = value % 256 }
end

--- The networked string back: { mark = {r,g,b}, accent = {r,g,b}, chalk = {r,g,b}, list = { { kind, pos, normal, size,
--- text } } } with kind a Marks.KINDS letter. Nil for an empty or broken string.
function Marks.Parse(text)
	local head, rest = (text or ""):match("^(%x+ %x+);(.+)$")
	if not head then return nil end
	local markHex, accentHex = head:match("(%x+) (%x+)")
	local parsed = { mark = Colour(markHex), accent = Colour(accentHex), chalk = Colour(CHALK), list = {} }
	for entry in rest:gmatch("[^;]+") do
		local kind, x, y, z, nx, ny, nz, size, label = entry:match("^(%a),([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),([^,]+),(.+)$")
		if kind then
			parsed.list[#parsed.list + 1] = { kind = kind, pos = { x = tonumber(x), y = tonumber(y), z = tonumber(z) },
				normal = { x = tonumber(nx), y = tonumber(ny), z = tonumber(nz) }, size = max(1, tonumber(size) or 1), text = label }
		end
	end
	return #parsed.list > 0 and parsed or nil
end

-- Pasting a look entity with markings stores them where the client reads them.
if SERVER and duplicator and duplicator.RegisterEntityModifier then
	duplicator.RegisterEntityModifier("tw_marks", function(_, ent, data)
		if IsValid(ent) and type(data) == "table" and type(data.text) == "string" then
			ent:SetNW2String("tw_marks", data.text)
			duplicator.StoreEntityModifier(ent, "tw_marks", data)
		end
	end)
end

-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- The dress's skin (TW.Dress, sv_dress.lua): raised panels on a drawn shell's large faces. Pure Lua, in the
-- generator's frame (x across, y up, z forward, inches); bodies are { name, faces = { { corners, normal, paint,
-- chamfer } } } as Dress.Shell makes.
TW = TW or {}
local Dress = TW.Dress
if not Dress then return end

local min = math.min

Dress.PANEL_RAISE = 0.5 -- how far a panel stands out of its face
local PANEL_INSET = 3 -- a panel's edge in from its face's edge
local PANEL_AREA = { 4000, 2000, 1000 } -- by tier 1-3: the least face area (square inches) that carries a panel

local function Dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function Sub(a, b) return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z } end
local function Cross(a, b) return { x = a.y * b.z - a.z * b.y, y = a.z * b.x - a.x * b.z, z = a.x * b.y - a.y * b.x } end

local function Centre(corners)
	local c = { x = 0, y = 0, z = 0 }
	for _, p in ipairs(corners) do c.x, c.y, c.z = c.x + p.x / #corners, c.y + p.y / #corners, c.z + p.z / #corners end
	return c
end

local function Area(corners)
	local sum = { x = 0, y = 0, z = 0 }
	for i = 2, #corners - 1 do
		local n = Cross(Sub(corners[i], corners[1]), Sub(corners[i + 1], corners[1]))
		sum.x, sum.y, sum.z = sum.x + n.x, sum.y + n.y, sum.z + n.z
	end
	return math.sqrt(Dot(sum, sum)) / 2
end

--- Raised panels on the bodies' large faces: for each face that is not a chamfer and has at least the tier's
--- PANEL_AREA, a plate PANEL_INSET in from its edges standing PANEL_RAISE out, in the face's paint. Each panel carries
--- part (its body's) and on (its body). Returns the panels; none at tier 0.
function Dress.Panels(bodies, tier)
	local least, panels = PANEL_AREA[min(tier, #PANEL_AREA)], {}
	if not least or tier < 1 then return panels end
	for _, body in ipairs(bodies) do
		local part = body.part or TW.Slabs.PartOf(body.name)
		for _, face in ipairs(body.faces) do
			if TW.Yield then TW.Yield() end -- inside a build job: pause here when the slice is spent (no frame hitch)
			if not face.chamfer and Area(face.corners) >= least then
				local n, centre = face.normal, Centre(face.corners)
				local d = Dot(n, face.corners[1])
				local planes = { { n = n, d = d + Dress.PANEL_RAISE }, { n = { x = -n.x, y = -n.y, z = -n.z }, d = -d } }
				local box = { x0 = math.huge, x1 = -math.huge, y0 = math.huge, y1 = -math.huge, z0 = math.huge, z1 = -math.huge }
				for i, a in ipairs(face.corners) do
					local b = face.corners[i % #face.corners + 1]
					local out = Cross(Sub(b, a), n)
					if Dot(out, Sub(centre, a)) > 0 then out = { x = -out.x, y = -out.y, z = -out.z } end
					local plane = TW.Plates.Plane(out, a)
					plane.d = plane.d - PANEL_INSET
					planes[#planes + 1] = plane
					box.x0, box.x1 = min(box.x0, a.x - 1), math.max(box.x1, a.x + 1)
					box.y0, box.y1 = min(box.y0, a.y - 1), math.max(box.y1, a.y + 1)
					box.z0, box.z1 = min(box.z0, a.z - 1), math.max(box.z1, a.z + 1)
				end
				local panel = TW.Plates.Convex("panel", planes, box)
				if panel then
					for _, f in ipairs(panel.faces) do f.paint = face.paint end
					panel.part, panel.on, panels[#panels + 1] = part, body, panel
				end
			end
		end
	end
	return panels
end

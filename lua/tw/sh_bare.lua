-- Scope: part of the procedural vehicle generator, which serves ACF-3 only and is not a flagship feature (dev/docs/VEHICLE_GEN.md, "Scope").
-- Bare vehicles: a generated vehicle carries nothing that has no purpose. Its armour is what is seen (no paint, no
-- material of its own), and one thing flies over it: its side's flag, the only colour on it. The flag is drawn by
-- each client above the baseplate; it is no entity, so it has no collision, no ACF armour and no mass.
-- The dupe marks both (sv_slabs.lua armour: "tw_bare", sv_chassis.lua baseplate: "tw_flag"); the unit names its side
-- (TW_FlagBase), whose base colour is the faction's colour (sh_factions.lua Color). A base out of a client's sight has no
-- colour there, so the plate carries a copy (TW_FlagColor). Both are set by sv_unit_spawn.lua Units.SetFlag.

if SERVER then
	if duplicator and duplicator.RegisterEntityModifier then
		duplicator.RegisterEntityModifier("tw_bare", function(_, ent)
			if IsValid(ent) then ent:SetNW2Bool("TW_Bare", true) end
		end)
		duplicator.RegisterEntityModifier("tw_flag", function(_, ent)
			if IsValid(ent) then ent:SetNW2Bool("TW_Flag", true) end
		end)
	end
	return
end

local BARE = Material("hunter/myplastic") -- what a stock primitive draws in; a Starfall prop's default is a wireframe
local TILE = 1 / 48 -- the texture repeats every 48 u
local POLE, CLOTH_W, CLOTH_H = 190, 56, 34 -- u: pole top above the baseplate, flag size
local WIND = Vector(-1, 0.3, 0):GetNormalized() -- one wind for every flag
local Flags = setmetatable({}, { __mode = "k" }) -- [baseplate] = true

TW = TW or {}

--- Triangles with a direction and a texture place for each face, from a physics object's convex meshes (which carry
--- only positions: drawn as they are, a plate has nothing for the light to shade).
function TW.SolidTris(convexes)
	local out = {}
	for _, convex in ipairs(convexes) do
		local centre = Vector(0, 0, 0)
		for _, v in ipairs(convex) do centre = centre + v.pos end
		centre = centre / math.max(#convex, 1)
		for i = 1, #convex - 2, 3 do
			local a, b, c = convex[i].pos, convex[i + 1].pos, convex[i + 2].pos
			local n = (b - a):Cross(c - a)
			if n:LengthSqr() > 1e-6 then
				n = n:GetNormalized()
				-- a convex piece: outward is away from its middle. The engine draws the side the corners run clockwise on.
				if n:Dot(a - centre) > 0 then b, c = c, b else n = -n end
				local x, y, z = math.abs(n.x), math.abs(n.y), math.abs(n.z)
				for _, p in ipairs({ a, b, c }) do
					local u, v = p.x, p.y
					if x >= y and x >= z then u, v = p.y, p.z elseif y >= z then u, v = p.x, p.z end
					out[#out + 1] = { pos = p, normal = n, u = u * TILE, v = v * TILE, userdata = { 1, 0, 0, 1 } }
				end
			end
		end
	end
	return out
end

-- Gives a marked plate its solid mesh (starfall_prop cl_init.lua draws custom_mesh in the entity's Material). Its own
-- mesh arrives over the network, so a plate with none yet is left for the next look.
local function Dress(ent)
	if ent.TW_Solid and ent.custom_mesh == ent.TW_Solid and ent.Material == BARE then return end
	local phys = ent:GetPhysicsObject()
	if not IsValid(phys) then return end
	local tris = TW.SolidTris(phys:GetMeshConvexes() or {})
	if #tris < 3 then return end
	local mesh = Mesh(BARE)
	mesh:BuildFromTriangles(tris)
	if ent.TW_Solid then ent.TW_Solid.mesh:Destroy() end
	ent.TW_Solid = { mesh = mesh }
	ent.custom_mesh, ent.Material = ent.TW_Solid, BARE
	ent:CallOnRemove("TW_Solid", function(e) timer.Simple(0, function() if not IsValid(e) then mesh:Destroy() end end) end)
end

-- Looked for, not told once: a mark can arrive before the plate's mesh, and a plate that left view comes back bare.
hook.Remove("EntityNetworkedVarChanged", "TW_Bare")
timer.Create("TW_Bare", 0.5, 0, function()
	for _, ent in ipairs(ents.FindByClass("starfall_prop")) do
		if ent:GetNW2Bool("TW_Bare") and ent.GetRenderMesh then Dress(ent) end
	end
	for _, plate in ipairs(ents.FindByClass("acf_baseplate")) do
		if plate:GetNW2Bool("TW_Flag") then Flags[plate] = true end
	end
end)

local WHITE = Color(255, 255, 255)
local Carried = Color(255, 255, 255)
local function Colour(plate)
	local base = plate:GetNW2Entity("TW_FlagBase")
	if IsValid(base) then return base:GetColor() end
	local c = plate:GetNW2Vector("TW_FlagColor", vector_origin)
	if c.x + c.y + c.z <= 0 then return WHITE end
	Carried.r, Carried.g, Carried.b = c.x, c.y, c.z
	return Carried
end
local function Cloth(top, colour, now, seed)
	local up = Vector(0, 0, 1)
	local side = WIND:Cross(up)
	local wave = math.sin(now * 3 + seed) * 5
	local mid = top + WIND * (CLOTH_W / 2) - up * (CLOTH_H / 2) + side * wave * 0.3
	render.DrawQuadEasy(mid, side, CLOTH_W, CLOTH_H, colour, 0)
	render.DrawQuadEasy(mid, -side, CLOTH_W, CLOTH_H, colour, 0)
end

hook.Add("PostDrawTranslucentRenderables", "TW_Flags", function(depth, sky)
	if depth or sky or not next(Flags) then return end
	render.SetColorMaterial()
	local now = CurTime()
	for plate in pairs(Flags) do
		if not IsValid(plate) then
			Flags[plate] = nil
		elseif not plate:IsDormant() then
			local foot = plate:GetPos()
			local top = foot + Vector(0, 0, POLE)
			render.DrawBeam(foot, top, 1.5, 0, 1, WHITE)
			Cloth(top, Colour(plate), now, plate:EntIndex())
		end
	end
end)

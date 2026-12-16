-- A structure (lua/tw/sv_structure.lua) in the world: one frozen physics object whose convexes are its standing pieces,
-- so a building or a wall line is one entity however many pieces it has. Collisions use the convexes themselves
-- (custom collisions), so a trace through a gap between pieces passes. The client gets a snapshot, not the pieces:
-- the kit kind, the stage and which pieces are broken (network vars). It rebuilds the same pieces from the shared kit
-- template (sv_kits.lua, sv_structure.lua load on both sides), draws the standing ones as one mesh (an unfinished
-- building also stands in a scaffold, cl_structure_life.lua), and gives itself the same collisions so a player walking
-- into a wall is not corrected by the server.
AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Structure"
ENT.Spawnable = false
ENT.RenderGroup = RENDERGROUP_OPAQUE

function ENT:SetupDataTables()
	self:NetworkVar("String", 0, "Kind")
	self:NetworkVar("Int", 0, "Stage")
	self:NetworkVar("Int", 1, "BrokenLo") -- pieces 1..32 with no HP left
	self:NetworkVar("Int", 2, "BrokenHi") -- pieces 33..64
	self:NetworkVar("Float", 0, "Drop") -- the kit's plinth depth (sv_kits.lua K.Def)
	self:NetworkVar("String", 1, "Style") -- the side's way of building (sv_kits.lua K.STYLES), "" for the plain kit
	self:NetworkVar("Int", 3, "Seed") -- varies a style's build per building
end

-- The ground under a structure (TW.Structure.SeatPieces): Probe(x, y) in its own frame -> the world floor's height there
-- above its origin, or nil. Brushes only, so the server and every client read the same ground and seat the same.
local GroundTr = { mask = MASK_SOLID_BRUSHONLY }
local function GroundProbe(ent)
	local origin = ent:GetPos()
	return function(x, y)
		local at = ent:LocalToWorld(Vector(x, y, 0))
		GroundTr.start, GroundTr.endpos = Vector(at.x, at.y, origin.z + 96), Vector(at.x, at.y, origin.z - 640)
		local tr = util.TraceLine(GroundTr)
		if tr.Hit and not tr.StartSolid then return tr.HitPos.z - origin.z end
	end
end

-- What the server did with a structure's ground (TW_Ghost: its slab is a ghost; TW_Seated: its groups were seated). The
-- client copies exactly that, so a building raised before ground seating keeps one floor on both sides (no prediction
-- fight, which feels like sliding).
local function MarkGround(ent, st)
	ent:SetNW2Bool("TW_Ghost", st.Pieces[1] ~= nil and st.Pieces[1].Ghost == true)
	ent:SetNW2Bool("TW_Seated", st.Seats ~= nil and next(st.Seats) ~= nil)
end
if SERVER then
	for _, ent in ipairs(ents.FindByClass("tw_structure")) do if ent.TW_Structure then MarkGround(ent, ent.TW_Structure) end end
end

if CLIENT then
	local Solid = CreateMaterial("tw_structure_solid", "UnlitGeneric", { ["$basetexture"] = "color/white", ["$vertexcolor"] = 1, ["$nocull"] = 1 })
	-- Paint by the stage a piece rises at: foundation, frame, walls, roof. Faces are shaded by their normal (a fixed sun)
	-- and by the map's light where they stand, baked once per snapshot so a building in shade is not lit like noon.
	local PAINT = { [2] = { 150, 150, 145 }, [3] = { 120, 85, 55 }, [4] = { 205, 195, 170 }, [5] = { 135, 60, 45 } }
	local LIGHT_FLOOR = 0.15 -- nothing goes black
	local LIGHT_NUDGE = 4 -- sample this far outside the face, not inside the piece
	-- Each face: its shade, its four corners as signs on (x, y, z) and its normal: top, bottom, +x, -x, +y, -y.
	local FACES = {
		{ 1.00, { { -1, -1, 1 }, { 1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 } }, { 0, 0, 1 } },
		{ 0.45, { { -1, -1, -1 }, { -1, 1, -1 }, { 1, 1, -1 }, { 1, -1, -1 } }, { 0, 0, -1 } },
		{ 0.80, { { 1, -1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { 1, -1, 1 } }, { 1, 0, 0 } },
		{ 0.65, { { -1, -1, -1 }, { -1, -1, 1 }, { -1, 1, 1 }, { -1, 1, -1 } }, { -1, 0, 0 } },
		{ 0.90, { { -1, 1, -1 }, { -1, 1, 1 }, { 1, 1, 1 }, { 1, 1, -1 } }, { 0, 1, 0 } },
		{ 0.55, { { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 } }, { 0, -1, 0 } },
	}
	local UV = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }

	-- The map's static light at a world position as 0..1 per channel. Static only: a muzzle flash at rebuild time must
	-- not be baked in. The light is linear and the world is drawn overbright with gamma, so match that (the ACF-3
	-- Effects.GetLitColor pattern, acf/core/utilities/effects/effects_cl.lua).
	local function LightAt(pos)
		local l = render.GetLightColor(pos) + render.GetAmbientLightColor()
		local function Channel(v) return math.Clamp((math.max(v, 0) * 2) ^ (1 / 2.2), LIGHT_FLOOR, 1) end
		return Channel(l.x), Channel(l.y), Channel(l.z)
	end

	-- Surfaces: a texture list (sv_kits.lua K.Tex) resolves to an unlit material on the first stock texture that exists;
	-- none: plain paint. Texture coordinates run at world scale (TEX_UNITS per tile), so panels keep their size on any
	-- piece. Textured faces keep the baked light and a light tint of the side's paint.
	local TEX_UNITS = 128
	local Mats = {}
	local function MatFor(list)
		if not list then return nil end
		local key = table.concat(list, "|")
		if Mats[key] ~= nil then return Mats[key] or nil end
		for _, name in ipairs(list) do
			local source = Material(name)
			local tex = source and not source:IsError() and source:GetTexture("$basetexture")
			if tex and not tex:IsError() then
				local mat = CreateMaterial("tw_st_" .. util.CRC(name), "UnlitGeneric", { ["$basetexture"] = "color/white", ["$vertexcolor"] = 1, ["$nocull"] = 1 })
				mat:SetTexture("$basetexture", tex)
				Mats[key] = mat
				return mat
			end
		end
		Mats[key] = false
	end

	-- Pieces grouped by surface, one mesh each: { { Mesh, Mat }, ... }. Faces buried in or pressed against another piece
	-- are left out and a face flush with an earlier piece's is drawn a little out past it (TW.Structure.Faces), so no two
	-- faces share a depth: no z-fighting. FACES is in TW.Structure.FACE_AXIS order.
	local function BuildSurfaces(ent, pieces)
		local hidden, push = TW.Structure.Faces(pieces)
		local groups, order = {}, {}
		for i, p in ipairs(pieces) do
			local mat = MatFor(p.Tex) or Solid
			if not groups[mat] then groups[mat] = {} order[#order + 1] = mat end
			table.insert(groups[mat], i)
		end
		local out = {}
		for _, mat in ipairs(order) do
			local list, textured = groups[mat], mat ~= Solid
			local quads = 0
			for _, i in ipairs(list) do for f = 1, #FACES do if not hidden[i][f] then quads = quads + 1 end end end
			if quads > 0 then
				local m = Mesh()
				mesh.Begin(m, MATERIAL_QUADS, quads)
				for _, i in ipairs(list) do
					local p = pieces[i]
					local paint = p.Paint or PAINT[p.Stage] or PAINT[2]
					local tr, tg, tb = paint[1], paint[2], paint[3]
					if textured then tr, tg, tb = 150 + tr * 0.41, 150 + tg * 0.41, 150 + tb * 0.41 end
					for f, face in ipairs(FACES) do
						if not hidden[i][f] then
							local n, lift = face[3], push[i][f] or 0
							local lr, lg, lb = LightAt(ent:LocalToWorld(Vector(p.X + n[1] * (p.HX + LIGHT_NUDGE),
								p.Y + n[2] * (p.HY + LIGHT_NUDGE), p.Z + n[3] * (p.HZ + LIGHT_NUDGE))))
							local shade = face[1]
							for k, s in ipairs(face[2]) do
								local x, y, z = p.X + s[1] * p.HX + n[1] * lift, p.Y + s[2] * p.HY + n[2] * lift, p.Z + s[3] * p.HZ + n[3] * lift
								mesh.Position(Vector(x, y, z))
								mesh.Color(tr * shade * lr, tg * shade * lg, tb * shade * lb, 255)
								if not textured then
									mesh.TexCoord(0, UV[k][1], UV[k][2])
								elseif n[3] ~= 0 then
									mesh.TexCoord(0, x / TEX_UNITS, y / TEX_UNITS)
								elseif n[1] ~= 0 then
									mesh.TexCoord(0, y / TEX_UNITS, -z / TEX_UNITS)
								else
									mesh.TexCoord(0, x / TEX_UNITS, -z / TEX_UNITS)
								end
								mesh.AdvanceVertex()
							end
						end
					end
				end
				mesh.End()
				out[#out + 1] = { Mesh = m, Mat = mat }
			end
		end
		return out
	end

	function ENT:TW_Clear()
		if istable(self.TW_Solid) then for _, part in ipairs(self.TW_Solid) do part.Mesh:Destroy() end elseif self.TW_Solid then self.TW_Solid:Destroy() end
		for _, prop in ipairs(self.TW_Dress or {}) do if IsValid(prop) then prop:Remove() end end
		self.TW_Solid, self.TW_Seen, self.TW_Dress = nil, nil, nil
	end

	-- The side spreads over the ground round what it builds: stock models from its style's Dress, more as the building rises, each traced down onto the ground. Client
	-- only: no physics, no network, gone with the building. Ordered sides ring the building squarely; others scatter.
	local DRESS = { [3] = 2, [4] = 4, [5] = 8 } -- props by stage: frame, walls, done
	-- A model the client can draw. util.IsValidModel is false on a client for a stock model nothing has loaded yet (for example
	-- cargo_container01, oildrum001), so it is precached first when its file exists.
	-- Asked once per model: file.Exists searches every mounted addon and can take many milliseconds a call.
	local Known = {}
	local function Have(path)
		local have = Known[path]
		if have ~= nil then return have end
		have = file.Exists(path, "GAME")
		if have then
			util.PrecacheModel(path)
			have = util.IsValidModel(path)
		end
		Known[path] = have
		return have
	end
	local DressTr = { mask = MASK_SOLID_BRUSHONLY }
	function ENT:TW_DressUp(st)
		local kits = TW.Kits
		local style = st.Style and kits.STYLES and kits.STYLES[st.Style]
		local count = DRESS[st.Stage] or 0
		if not (style and style.Dress and kits.Roll) or count == 0 then return end
		if kits.Field and kits.Field(st.Style, st.Kind, st.Seed) then return end -- a field build places its own decor
		local _, _, hx, hy = TW.Structure.Footprint(st)
		local seed, list = st.Seed or 0, {}
		for k = 1, count do
			local roll = kits.Roll(seed, 200 + k)
			local a = style.Ordered and (k - 1) * 2 * math.pi / count or roll * 2 * math.pi
			local dx, dy = math.cos(a), math.sin(a)
			local edge = 1 / math.max(math.abs(dx) / hx, math.abs(dy) / hy) -- from the centre to the footprint's edge
			local out = edge + (style.Ordered and 56 or 40 + 120 * kits.Roll(seed, 300 + k))
			local at = self:LocalToWorld(Vector(dx * out, dy * out, 0))
			DressTr.start, DressTr.endpos = at + Vector(0, 0, 96), at - Vector(0, 0, 512)
			local tr = util.TraceLine(DressTr)
			local model = style.Dress[1 + math.floor(kits.Roll(seed, 400 + k) * #style.Dress)]
			if tr.Hit and tr.HitNormal.z > 0.7 and Have(model) then
				local prop = ClientsideModel(model, RENDERGROUP_OPAQUE)
				if IsValid(prop) then
					local yaw = style.Ordered and self:GetAngles().y + math.deg(a) + 90 or roll * 360
					prop:SetAngles(Angle(0, yaw, style.Ordered and 0 or (kits.Roll(seed, 500 + k) - 0.5) * 12))
					prop:SetPos(tr.HitPos - Vector(0, 0, prop:OBBMins().z)) -- standing on the ground, not sunk to its centre
					list[#list + 1] = prop
				end
			end
		end
		for _, prop in ipairs(list) do self.TW_Dress[#self.TW_Dress + 1] = prop end
	end


	-- Skin (sv_kits.lua K.Slots): stock models standing in for the box pieces. A "box" slot stretches a model to its
	-- wall tile; a "uniform" slot scales one evenly so its longest side is Size, standing on the slot's Z. The first
	-- candidate that exists is used; a slot with none leaves its piece drawn as the textured box. Client only.
	local SKIN_VERSION = 15 -- raise when the skin's look changes, so standing buildings redraw
	local function ModelOf(slot)
		for _, name in ipairs(slot.Models) do
			local path = "models/" .. name .. ".mdl"
			if Have(path) then return path end
		end
	end

	-- A loose prop of a field build (a wreck, a crate, the builder's yard) leans with the ground under it, at most
	-- LOOSE_TILT degrees, dug in so no corner floats. Returns its base height, pitch and roll.
	local LOOSE_TILT = 12
	local function SeatLoose(slot, probe)
		local h, a = slot.Size / 2, math.rad(slot.Yaw)
		local c, s, z = math.cos(a), math.sin(a), {}
		for i, k in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
			z[i] = probe(slot.X + (k[1] * c - k[2] * s) * h, slot.Y + (k[1] * s + k[2] * c) * h)
		end
		local dz, pitch, roll = TW.Structure.Seat(z[1], z[2], z[3], z[4], h, h, LOOSE_TILT)
		return dz + slot.Z - TW.Kits.SLAB, pitch, roll
	end

	local function Fit(ent, slot, path, z, pitch, roll)
		local prop = ClientsideModel(path, RENDERGROUP_OPAQUE)
		if not IsValid(prop) then return nil end
		local mn, mx = prop:GetModelBounds()
		local sx, sy, sz = math.max(mx.x - mn.x, 1), math.max(mx.y - mn.y, 1), math.max(mx.z - mn.z, 1)
		local yaw, scale = slot.Yaw, nil
		if slot.Fit == "uniform" then
			local k = slot.Size / math.max(sx, sy, sz)
			scale = Vector(k, k, k)
		elseif sx >= sy then
			scale = Vector(slot.L / sx, slot.D / sy, slot.H / sz)
		else
			scale = Vector(slot.D / sx, slot.L / sy, slot.H / sz)
			yaw = yaw - 90
		end
		local m = Matrix()
		m:Scale(scale)
		prop:EnableMatrix("RenderMultiply", m)
		local ang = Angle(pitch, ent:GetAngles().y + yaw, roll)
		local c = Vector((mn.x + mx.x) / 2 * scale.x, (mn.y + mx.y) / 2 * scale.y, slot.Fit == "uniform" and mn.z * scale.z or (mn.z + mx.z) / 2 * scale.z)
		c:Rotate(ang)
		prop:SetPos(ent:LocalToWorld(Vector(slot.X, slot.Y, z)) - c)
		prop:SetAngles(ang)
		prop:SetRenderBounds(Vector(mn.x * scale.x, mn.y * scale.y, mn.z * scale.z), Vector(mx.x * scale.x, mx.y * scale.y, mx.z * scale.z))
		return prop
	end

	-- Resolves St's slots: returns the set of piece indices a model now draws, and spawns the props that stand at St.Stage.
	function ENT:TW_Skin(st)
		local covered, list = {}, {}
		local kits = TW.Kits
		if not (kits and kits.Slots) then return covered end
		local field, seats, probe = st.Pieces[1] and st.Pieces[1].Ghost, st.Seats or {}, GroundProbe(self) -- a field build stands on the ground
		for _, slot in ipairs(kits.Slots(st)) do
			local path = ModelOf(slot)
			if path then
				if slot.Piece then covered[slot.Piece] = true end
				local piece = slot.Piece and st.Pieces[slot.Piece]
				local standing = st.Stage >= slot.Stage and st.Stage <= (slot.Until or st.Stage) and (not piece or piece.HP > 0)
				local z, pitch, roll = slot.Z + (slot.Group and seats[slot.Group] or 0), 0, 0
				if field and slot.Fit == "uniform" and not (slot.Group and seats[slot.Group]) and standing then z, pitch, roll = SeatLoose(slot, probe) end
				local prop = standing and Fit(self, slot, path, z, pitch, roll)
				if prop then list[#list + 1] = prop end
			end
		end
		for _, prop in ipairs(list) do self.TW_Dress[#self.TW_Dress + 1] = prop end
		return covered
	end

	-- The structure the snapshot describes, in the entity's own frame, or nil for an unknown kind. Every networked value
	-- is checked: the kind must be a shipped kit, the stage is clamped to a standing one.
	local function FromSnapshot(kind, stage, lo, hi, drop, style, seed, ent)
		local kits, structure = TW.Kits, TW.Structure
		if not (kits and structure and kits.Templates[kind]) then return nil end
		local st = structure.New(kits.Def(kind, 0, 0, 0, 0, nil, drop, style, seed))
		if not st then return nil end
		if st.Pieces[1] and not ent:GetNW2Bool("TW_Ghost") then st.Pieces[1].Ghost = nil end -- as the server did (MarkGround)
		if ent:GetNW2Bool("TW_Seated") then structure.SeatPieces(st, GroundProbe(ent), kits.SLAB) end
		if kits.Paint then -- the side's colours and surfaces, per piece (client only: nothing else reads them)
			for i, p in ipairs(st.Pieces) do
				p.Paint = kits.Paint(st.Style, i, p.Stage, st.Seed)
				p.Tex = kits.Tex and kits.Tex(st.Style, i, p.Stage, st.Seed)
			end
		end
		st.Stage = math.Clamp(math.floor(tonumber(stage) or 1), 1, #structure.STAGES)
		structure.SetBroken(st, lo, hi)
		return st
	end

	--- Rebuilds the meshes and the collisions when the snapshot changed since the last look.
	function ENT:TW_Look()
		if self.TW_Solid and not istable(self.TW_Solid) then -- one mesh from before surfaces (a Lua refresh): build again
			self.TW_Solid:Destroy()
			self.TW_Solid, self.TW_Seen = nil, nil
		end
		local kind, stage, lo, hi = self:GetKind(), self:GetStage(), self:GetBrokenLo(), self:GetBrokenHi()
		local drop = self.GetDrop and self:GetDrop() or 0 -- a structure from before the plinth has no Drop var
		local style, seed = self.GetStyle and self:GetStyle() or "", self.GetSeed and self:GetSeed() or 0
		local seen = self.TW_Seen
		local ghost, seated = self:GetNW2Bool("TW_Ghost"), self:GetNW2Bool("TW_Seated")
		if seen and seen[1] == kind and seen[2] == stage and seen[3] == lo and seen[4] == hi and seen[5] == drop
			and seen[6] == style and seen[7] == seed and seen[8] == SKIN_VERSION and seen[9] == ghost and seen[10] == seated then return end
		if not (TW.Kits and TW.Structure) then return end -- mid refresh: look again next frame, remember nothing
		self:TW_Clear()
		self.TW_Seen = { kind, stage, lo, hi, drop, style, seed, SKIN_VERSION, ghost, seated }
		local st = FromSnapshot(kind, stage, lo, hi, drop, style ~= "" and style or nil, seed, self)
		if not st then self:PhysicsDestroy() return end -- an unknown kind: nothing drawn, nothing to walk into
		self.TW_Dress = {}
		local covered = self:TW_Skin(st)
		local solid = {}
		for i, p in ipairs(st.Pieces) do
			if p.Stage <= st.Stage and p.HP > 0 and not covered[i] and not p.Ghost then solid[#solid + 1] = p end
		end
		self.TW_Solid = BuildSurfaces(self, solid)
		self:TW_DressUp(st)
		local cx, cy, hx, hy, _, z0, z1 = TW.Structure.Footprint(st)
		self:SetRenderBounds(Vector(cx - hx, cy - hy, z0), Vector(cx + hx, cy + hy, z1))
		local hulls = TW.Structure.Hulls(st)
		if #hulls == 0 then self:PhysicsDestroy() return end
		local convexes = {}
		for i, hull in ipairs(hulls) do
			local box = {}
			for k, v in ipairs(hull) do box[k] = Vector(v.x, v.y, v.z) end
			convexes[i] = box
		end
		self:PhysicsInitMultiConvex(convexes)
		self:EnableCustomCollisions(true)
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then phys:EnableMotion(false) phys:Sleep() end
	end

	-- The client's physics never moves the entity (the ACF base_scalable pattern).
	function ENT:CalcAbsolutePosition()
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then phys:Sleep() end
		return self:GetPos(), self:GetAngles()
	end

	function ENT:Think() self:TW_Look() end

	local function DrawMesh(ent, m, mat)
		if not m then return end
		cam.PushModelMatrix(ent:GetWorldTransformMatrix())
		render.SetMaterial(mat)
		m:Draw()
		cam.PopModelMatrix()
	end

	function ENT:Draw()
		self:TW_Look()
		for _, part in ipairs(self.TW_Solid or {}) do DrawMesh(self, part.Mesh, part.Mat) end
	end

	function ENT:OnRemove() self:TW_Clear() end
	return
end

--- Gives the entity its structure (from TW.Structure.New). Before Spawn: the entity takes the structure's position and
--- yaw and registers as a work. After Spawn: call Rebuild when the standing pieces change.
function ENT:SetStructure(st)
	self.TW_Structure = st
end

function ENT:GetStructure() return self.TW_Structure end

-- A handful per map, and their look is the colony seen from afar (cl_structure_life.lua): sent to every client.
function ENT:UpdateTransmitState() return TRANSMIT_ALWAYS end

function ENT:Initialize()
	self:DrawShadow(false)
	-- Its pieces, route block and damage all live at the data's position: nothing may move, copy or tool it.
	self.PhysgunDisabled, self.DoNotDuplicate = true, true
	self.CanTool = function() return false end
	local st = self.TW_Structure
	if type(st) ~= "table" or not TW.Structure then self:Remove() return end
	self:Rebuild()
	if TW.Works then TW.Works.Add("structure", self, self:GetPos(), st.Owner) end
end

--- Rebuilds the physics from the standing pieces at the structure's position and yaw. A structure with none (a plan,
--- a ruin) has no physics and is not solid. Returns whether it has physics.
function ENT:Rebuild()
	local st = self.TW_Structure
	self:SetPos(Vector(st.X, st.Y, st.Z))
	self:SetAngles(Angle(0, st.Yaw, 0))
	TW.Structure.SeatPieces(st, GroundProbe(self), TW.Kits and TW.Kits.SLAB or 0) -- once: a field build's groups onto the ground
	MarkGround(self, st)
	local lo, hi = TW.Structure.Broken(st)
	self:SetKind(st.Kind)
	self:SetStage(st.Stage)
	self:SetBrokenLo(lo)
	self:SetBrokenHi(hi)
	if self.SetDrop then self:SetDrop(st.Drop or 0) end
	if self.SetStyle then self:SetStyle(st.Style or "") self:SetSeed(st.Seed or 0) end
	local hulls, owners = TW.Structure.Hulls(st)
	self.TW_HullPiece = owners
	self:Block(#hulls > 0)
	self:SyncDoors()
	self:SyncRails()
	self:SyncLinks()
	if #hulls == 0 then
		self:PhysicsDestroy()
		self:SetSolid(SOLID_NONE)
		return false
	end
	local mesh = {}
	for i, hull in ipairs(hulls) do
		local box = {}
		for k, v in ipairs(hull) do box[k] = Vector(v.x, v.y, v.z) end
		mesh[i] = box
	end
	self:PhysicsInitMultiConvex(mesh)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:EnableCustomCollisions(true)
	local phys = self:GetPhysicsObject()
	if not IsValid(phys) then return false end
	phys:EnableMotion(false)
	return true
end

--- Takes the floors under each standing piece out of the soldiers' routes (TW.Ways), or gives them back: a hollow structure
--- keeps the floors inside it and in its door gaps, and a fallen piece blocks nothing.
function ENT:Block(on)
	local ways = TW.Ways
	if not (ways and ways.Block) then return end
	if not on then return ways.Unblock(self) end
	local rects = TW.Structure.RouteRects(self.TW_Structure, ways.STEP or 0)
	if #rects == 0 then return ways.Unblock(self) end
	-- A floor on top (a roof a ladder reaches) is a step up from a piece's top, not under it: only floors below it are blocked.
	ways.Block(self, rects)
end

-- The door leaf: a stock rotating door, the one class the soldiers' routes pass and open (TW.Ways.Passable, the follower's
-- ClearAhead). Its bounds are read once from a throw-away prop.
local DOOR_MODEL = "models/props_c17/door01_left.mdl"
local DoorBounds
local function MeasureDoor()
	if DoorBounds ~= nil then return DoorBounds or nil end
	DoorBounds = false
	local probe = ents.Create("prop_dynamic")
	if IsValid(probe) then
		probe:SetModel(DOOR_MODEL)
		local mins, maxs = probe:OBBMins(), probe:OBBMaxs()
		DoorBounds = { mins = { x = mins.x, y = mins.y, z = mins.z }, maxs = { x = maxs.x, y = maxs.y, z = maxs.z } }
		probe:Remove()
	end
	return DoorBounds or nil
end

--- Stands a door in each door gap of a finished structure (the leaves S.DoorLeaves sizes to the gap) and takes them away
--- when it is not finished or gone.
function ENT:SyncDoors()
	local st = self.TW_Structure
	local want = st and TW.Structure.Done(st) and #(st.Doors or {}) > 0
	if not want then
		for _, leaf in ipairs(self.TW_DoorEnts or {}) do if IsValid(leaf) then leaf:Remove() end end
		self.TW_DoorEnts = nil
		return
	end
	if self.TW_DoorEnts then return end
	local bounds = MeasureDoor()
	if not bounds then return end
	util.PrecacheModel(DOOR_MODEL)
	self.TW_DoorEnts = {}
	for _, door in ipairs(st.Doors) do
		for _, leaf in ipairs(TW.Structure.DoorLeaves(door, bounds) or {}) do
			local at = TW.Structure.DoorPlace(st, door, leaf, bounds)
			local ent = ents.Create("prop_door_rotating")
			if IsValid(ent) then
				ent:SetModel(DOOR_MODEL)
				ent:SetPos(Vector(at.X, at.Y, at.Z))
				ent:SetAngles(Angle(0, at.Yaw, 0))
				ent:SetKeyValue("hardware", "1")
				ent:SetKeyValue("distance", "90")
				ent:SetKeyValue("speed", "100")
				ent:SetKeyValue("returndelay", "-1")
				ent:Spawn()
				ent:Activate()
				ent:SetModelScale(at.Scale, 0)
				ent.PhysgunDisabled, ent.DoNotDuplicate = true, true
				self.TW_DoorEnts[#self.TW_DoorEnts + 1] = ent
			end
		end
	end
end

--- Lays the structure's ladders (TW.Structure.Rails) into the soldiers' floor map once it is done, and takes them away when
--- it is not or gone. The same rails stand as climbable ladders for players (StandLadders).
function ENT:SyncRails()
	local ways, st = TW.Ways, self.TW_Structure
	local rails = st and TW.Structure.Done(st) and TW.Structure.Rails(st) or {}
	self:StandLadders(rails)
	if not (ways and ways.SetBuilt) then return end
	local list = {}
	for i, rail in ipairs(rails) do
		list[i] = { Foot = Vector(rail.Foot.x, rail.Foot.y, rail.Foot.z), Head = Vector(rail.Head.x, rail.Head.y, rail.Head.z),
			Low = Vector(rail.Low.x, rail.Low.y, rail.Low.z), High = Vector(rail.High.x, rail.High.y, rail.High.z) }
	end
	ways.SetBuilt(self, #list > 0 and list or nil)
end

local function Drop(ent) if IsValid(ent) then ent:Remove() end end
local function Corner(p) return string.format("%.3f %.3f %.3f", p.x, p.y, p.z) end

--- Stands one func_useableladder per rail (the climb ends Low and High, in world coordinates, the entity at their middle)
--- and takes away the ones of rails that are gone. A rail already standing keeps its ladder, so a rebuild that changed
--- nothing about the ladders makes none.
function ENT:StandLadders(rails)
	local old, keep = self.TW_LadderEnts or {}, {}
	local standing = {}
	for _, ladder in ipairs(old) do
		if IsValid(ladder) and ladder.TW_Rail then standing[ladder.TW_Rail] = ladder else Drop(ladder) end
	end
	for _, rail in ipairs(rails) do
		local low, high = Corner(rail.Low), Corner(rail.High)
		local key = low .. "|" .. high
		local ladder = standing[key]
		standing[key] = nil
		if not ladder then
			ladder = ents.Create("func_useableladder")
			if IsValid(ladder) then
				ladder:SetKeyValue("point0", low)
				ladder:SetKeyValue("point1", high)
				ladder:SetPos(Vector((rail.Low.x + rail.High.x) / 2, (rail.Low.y + rail.High.y) / 2, (rail.Low.z + rail.High.z) / 2))
				ladder:Spawn()
				ladder:Activate()
				ladder.TW_Rail, ladder.PhysgunDisabled, ladder.DoNotDuplicate = key, true, true
			end
		end
		if IsValid(ladder) then keep[#keep + 1] = ladder end
	end
	for _, ladder in pairs(standing) do Drop(ladder) end
	self.TW_LadderEnts = #keep > 0 and keep or nil
end

--- Lays the floors on either side of each door gap (TW.Structure.DoorLinks) into the soldiers' floor map once the structure is
--- done, so a route can run through the door, and takes them away when it is not or gone.
function ENT:SyncLinks()
	local ways, st = TW.Ways, self.TW_Structure
	if not (ways and ways.SetBuiltLinks) then return end
	local list = {}
	if st and TW.Structure.Done(st) then
		for i, link in ipairs(TW.Structure.DoorLinks(st)) do
			list[i] = { Out = Vector(link.Out.x, link.Out.y, link.Out.z), In = Vector(link.In.x, link.In.y, link.In.z) }
		end
	end
	ways.SetBuiltLinks(self, #list > 0 and list or nil)
end

function ENT:OnRemove()
	self:Block(false)
	self:StandLadders({})
	if TW.Ways and TW.Ways.SetBuilt then TW.Ways.SetBuilt(self, nil) end
	if TW.Ways and TW.Ways.SetBuiltLinks then TW.Ways.SetBuiltLinks(self, nil) end
	for _, leaf in ipairs(self.TW_DoorEnts or {}) do if IsValid(leaf) then leaf:Remove() end end
end

-- A trace's hit lands on a face: this close (units) still names the piece. A blast's centre may stand off the wall:
-- the nearest piece this close takes the damage.
local HIT_REACH, BLAST_REACH = 2, 64

--- The index of the standing piece at world position Pos (a trace's HitPos), or nil.
function ENT:PieceAt(pos)
	local st = self.TW_Structure
	if not st or not isvector(pos) then return nil end
	return TW.Structure.PieceAtPoint(st, pos.x, pos.y, pos.z, HIT_REACH)
end

--- Amount of damage at world position Pos breaks into the nearest standing piece. A stage lost rebuilds the physics; a
--- broken foundation is a ruin: lost to Works as "wrecked" (the rubble is laid from that) and removed. Returns the
--- event (TW.Structure.Damage) or nil when no piece is within reach.
function ENT:Hit(pos, amount)
	local st = self.TW_Structure
	if not st or not isvector(pos) then return nil end
	local piece = TW.Structure.PieceAtPoint(st, pos.x, pos.y, pos.z, BLAST_REACH)
	local event = piece and TW.Structure.Damage(st, piece, amount)
	if event == "stage" then
		self:Rebuild()
	elseif event == "ruined" then
		if TW.Works then TW.Works.Lose(self, "wrecked") end
		self:Remove()
	end
	return event
end

function ENT:OnTakeDamage(dmg) self:Hit(dmg:GetDamagePosition(), dmg:GetDamage()) end

-- ACF calls this in place of its own prop damage when the method exists; the mod's provider maps the round's convex
-- hits to pieces (sv_acf_provider.lua StructureDamage). Nil without it: ACF then counts the hit as no damage.
function ENT:ACF_OnDamage(result, info)
	return TW.Providers and TW.Providers.First("StructureDamage", self, result, info) or nil
end

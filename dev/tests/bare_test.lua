-- Bare vehicles on the client (sh_bare.lua): the armour draws solid, each face with its own direction, as a primitive
-- does, and a plate whose mesh arrives after its mark still gets there. A Starfall prop draws as a wireframe by default.
return function(check, root)
	local meta = {}
	local function V(x, y, z) return setmetatable({ x = x, y = y, z = z }, meta) end
	meta.__index = meta
	meta.__add = function(a, b) return V(a.x + b.x, a.y + b.y, a.z + b.z) end
	meta.__sub = function(a, b) return V(a.x - b.x, a.y - b.y, a.z - b.z) end
	meta.__mul = function(a, s) return V(a.x * s, a.y * s, a.z * s) end
	meta.__div = function(a, s) return V(a.x / s, a.y / s, a.z / s) end
	meta.__unm = function(a) return V(-a.x, -a.y, -a.z) end
	function meta:Dot(b) return self.x * b.x + self.y * b.y + self.z * b.z end
	function meta:Cross(b) return V(self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x) end
	function meta:LengthSqr() return self:Dot(self) end
	function meta:GetNormalized() local l = math.sqrt(self:Dot(self)) return l > 0 and self / l or V(0, 0, 0) end

	-- a box as a physics convex: twelve triangles, positions only, wound whichever way
	local corners = {}
	for i = 0, 7 do corners[i] = V(i % 2 == 0 and -10 or 10, math.floor(i / 2) % 2 == 0 and -20 or 20, i < 4 and -5 or 5) end
	local convex = {}
	for _, f in ipairs({ { 0, 1, 3, 2 }, { 4, 5, 7, 6 }, { 0, 1, 5, 4 }, { 2, 3, 7, 6 }, { 0, 2, 6, 4 }, { 1, 3, 7, 5 } }) do
		for _, i in ipairs({ f[1], f[2], f[3], f[1], f[3], f[4] }) do convex[#convex + 1] = { pos = corners[i] } end
	end

	local timers, ready, built = {}, false, nil
	local phys = { GetMeshConvexes = function() return { convex } end }
	local wire = { IsError = function() return false end }
	local prop = { Material = wire, GetClass = function() return "starfall_prop" end, GetNW2Bool = function(_, k) return k == "TW_Bare" end,
		GetPhysicsObject = function() return ready and phys or nil end, CallOnRemove = function() end, GetRenderMesh = function() end }
	local env = setmetatable({ SERVER = false, TW = {}, Vector = V, Color = function() end,
		Material = function(name) return { Name = name, IsError = function() return false end } end,
		Mesh = function() return { BuildFromTriangles = function(_, t) built = t end, Destroy = function() end } end,
		IsValid = function(x) return x ~= nil end, CurTime = function() return 0 end,
		hook = { Add = function() end, Remove = function() end },
		timer = { Create = function(name, _, _, fn) timers[name] = fn end, Simple = function() end },
		ents = { FindByClass = function(class) return class == "starfall_prop" and { prop } or {} end },
	}, { __index = _G })
	local chunk = assert(loadfile(root .. "lua/tw/sh_bare.lua"))
	setfenv(chunk, env)
	chunk()

	check(type(timers.TW_Bare) == "function", "bare: it keeps looking for marked armour, not only at the moment the mark arrives")
	if not timers.TW_Bare then return end
	timers.TW_Bare()
	check(prop.custom_mesh == nil, "bare: a plate whose mesh has not arrived is left for the next look")
	ready = true
	timers.TW_Bare()
	check(prop.custom_mesh ~= nil and prop.Material ~= wire and prop.Material.Name == "hunter/myplastic",
		"bare: once it arrives the plate is solid, as a stock primitive is")
	local outward, clockwise, n = true, true, 0
	for i = 1, built and #built - 2 or 0, 3 do
		local a, b, c = built[i], built[i + 1], built[i + 2]
		local mid = (a.pos + b.pos + c.pos) / 3
		n = n + 1
		outward = outward and a.normal ~= nil and a.normal:Dot(mid) > 0 and a.u ~= nil and a.v ~= nil
		clockwise = clockwise and a.normal ~= nil and (b.pos - a.pos):Cross(c.pos - a.pos):Dot(a.normal) < 0
	end
	check(n == 12 and outward, "bare: every face has a direction pointing out of the plate, and a place on the texture")
	check(n == 12 and clockwise, "bare: every face is wound so the engine draws its outer side")
	local first = prop.custom_mesh
	timers.TW_Bare()
	check(prop.custom_mesh == first, "bare: a dressed plate is not rebuilt")
end

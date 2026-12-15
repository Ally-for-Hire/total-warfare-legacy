-- The live report's Unsupported count (lua/tw/dev/sv_live_world.lua): a post sunk into a slope is grounded, one hanging
-- in the air is not. The ground here is a surface a trace passes through from below, as a displacement does.
return function(check, root)
	local vValue = {}
	vValue.__index = vValue
	vValue.__add = function(a, b) return setmetatable({ x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, vValue) end
	vValue.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, vValue) end
	local saved = { Vector = Vector, util = util, ents = ents, TW = TW, timer = timer, GetConVar = GetConVar,
		CurTime = CurTime, game = game, table_Count = table.Count, MASK_SOLID = MASK_SOLID, SOLID_NONE = SOLID_NONE, IsValid = IsValid }
	Vector = function(x, y, z) return setmetatable({ x = x, y = y, z = z }, vValue) end
	MASK_SOLID, SOLID_NONE = 1, 0
	util = { TraceLine = function(t) -- the ground is the plane z = 0, hit only from above
		local top, bottom = t.start.z, t.endpos.z
		if top >= 0 and bottom <= 0 then return { Hit = true, Fraction = top / (top - bottom) } end
		return { Hit = false, Fraction = 1 }
	end }
	local function Piece(x, z) return { X = x, Y = 0, Z = z, HX = 4, HY = 4, HZ = 40, Stage = 1, HP = 1 } end
	local function Loose(pieces)
		local st = { Stage = 1, Pieces = pieces }
		local ent = { GetStructure = function() return st end, GetSolid = function() return 6 end, EntIndex = function() return 1 end,
			GetPos = function() return Vector(0, 0, 0) end, GetAngles = function() return { y = 0 } end, LocalToWorld = function(_, v) return v end }
		ents = { FindByClass = function(class) return class == "tw_structure" and { ent } or {} end }
		return TW.Live.World().Buildings[1].Unsupported
	end
	TW = { Live = {} }
	timer = { Create = function() end }
	GetConVar, CurTime, game = function() end, function() return 0 end, { GetMap = function() return "test" end }
	table.Count = table.Count or function() return 0 end
	IsValid = function(e) return e ~= nil end
	dofile(root .. "lua/tw/dev/sv_live_world.lua")
	check(Loose({ Piece(0, 40) }) == 0, "live world: a post standing on the ground is supported")
	check(Loose({ Piece(0, 34) }) == 0, "live world: a post sunk 6 u into a slope is supported")
	check(Loose({ Piece(0, 100) }) == 1, "live world: a post hanging 60 u up is unsupported")
	Vector, util, ents, TW, timer, GetConVar = saved.Vector, saved.util, saved.ents, saved.TW, saved.timer, saved.GetConVar
	CurTime, game, table.Count, MASK_SOLID, SOLID_NONE, IsValid = saved.CurTime, saved.game, saved.table_Count, saved.MASK_SOLID, saved.SOLID_NONE, saved.IsValid
end

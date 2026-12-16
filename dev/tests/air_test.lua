-- Air traffic (sv_air.lua): only a side whose look is Combine flies; an assault sends a dropship and its gunship escort
-- at most once per GAP s per base; a patrol sends one gunship per assault of a flying side.
return function(check, root)
	local savedNet, savedFD, savedAssault = net, TW.FactionData, TW.Assault
	local sent = {}
	local kind
	net = {
		Start = function() kind = nil end,
		WriteUInt = function(v) kind = v end,
		WriteVector = function() end,
		WriteFloat = function() end,
		Broadcast = function() sent[#sent + 1] = kind end,
	}
	TW.Net = TW.Net or {}
	TW.Net.Air = TW.Net.Air or "tw_air"
	local looks = {}
	TW.FactionData = { OfBase = function(base) return looks[base] end }
	dofile(root .. "lua/tw/sv_air.lua")
	local air = TW.Air
	local function Thing(x) return { Valid = true, GetPos = function() return Vector(x, 0, 0) end } end
	local combine, rebels, zone = Thing(0), Thing(100), Thing(5000)
	looks[combine], looks[rebels] = { Look = "combine" }, { Look = "rebels" }
	check(air.Assault(rebels, zone, 10) == false and #sent == 0, "air: a side that does not fly sends nothing")
	check(air.Assault(combine, zone, 10) == true and #sent == 2 and sent[1] == air.KIND.Dropship and sent[2] == air.KIND.Gunship,
		"air: a Combine assault sends a dropship and a gunship escort")
	check(air.Assault(combine, zone, 10 + air.GAP - 1) == false and #sent == 2, "air: no second assault flight within GAP s")
	check(air.Assault(combine, zone, 10 + air.GAP) == true and #sent == 4, "air: the next assault after GAP s flies again")
	check(air.Assault(combine, nil, 999) == false, "air: no flight without a zone")
	TW.Assault = { Active = { [combine] = { Target = zone }, [rebels] = { Target = zone } } }
	air.Patrol()
	check(#sent == 5 and sent[5] == air.KIND.Gunship, "air: a patrol sends one gunship per assault of a flying side")
	net, TW.FactionData, TW.Assault = savedNet, savedFD, savedAssault

	-- The client's lights (cl_air.lua). Live: they vanished mid-flight (the map's far clip cut a light drawn past it) and
	-- sat in odd places (an attachment read from bones the engine had stopped updating once the hull was fogged out).
	local env = setmetatable({ Material = function() return {} end, Color = function() return {} end,
		Vector = function(x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end, Angle = function() return {} end,
		net = { Receive = function() end }, hook = { Add = function() end }, TW = { Net = { Air = "tw_air" } } }, { __index = _G })
	local chunk = loadfile(root .. "lua/tw/cl_air.lua")
	setfenv(chunk, env)
	chunk()
	local light = env.TW.AirLight
	local eye = { x = 0, y = 0, z = 0 }
	local x, y, z, size, alpha
	if light then x, y, z, size, alpha = light(eye, 20000, 0, 0, 300) end
	check(light and x and x <= 4000 and math.abs(size / x - 300 / 20000) < 1e-6 and alpha > 0 and alpha <= 1 and y == 0,
		"air: a far light is drawn inside the far clip, on its line of sight, the same size on screen")
	local nx, _, _, nsize, nalpha = light(eye, 1000, 0, 0, 300)
	check(nx == 1000 and nsize == 300 and nalpha == 1, "air: a near light is drawn where it is, at full strength")
	local _, _, _, _, gone = light(eye, 60000, 0, 0, 300)
	check(gone == 0, "air: a light far past sight fades out instead of popping")
	local src = io.open(root .. "lua/tw/cl_air.lua"):read("*a")
	check(src:find("SetupBones", 1, true) and src:find("LocalToWorld", 1, true) and not src:find("GetAttachment(id)", 1, true),
		"air: lights hang on offsets read once from the model, placed from the hull each frame")
end

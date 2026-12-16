-- ACF-3 part tables (lua/tw/sv_toolkit.lua): shape of the data, then every entry compared with the ACF-3 source.
--
-- The comparison runs the installed ACF-3 entity definitions (lua/acf/entities/<kind>/*.lua) in a sandbox whose
-- ACF.Classes.DefineClass records each class, so values written as expressions (a mass built from a local
-- constant, a field inherited from a parent class) are read the way ACF-3 itself would compute them. Engine power
-- comes from ACF's own ACF.AddEnginePerformanceData. Model sizes come from the .mdl header bounding boxes.
-- Without an ACF-3 folder next to this addon the comparison prints SKIPPED and records no failure.
local ENGINE_PEAK_TOLERANCE = 0.051 -- peak_kw and cost are stored rounded to one decimal
local SIZE_TOLERANCE = 0.0101 -- size_in and lo_in are stored rounded to two decimals
local ACF_SUBDIRS = { "weapons", "engine_types", "engines", "fuel_types", "gearboxes", "guns", "crew_types", "crew_models", "armor_types", "turrets", "components" }
local CATEGORIES = { "engines", "gearboxes", "guns", "crew", "armor", "fuel" }
-- Armour materials designer.js indexes by name, and the fields it reads from them.
local DESIGNER_ARMOR = { "RHA", "HHRHA", "NERA", "Textolite", "Aramid", "LightERA", "SiliconCarbide", "DU", "HeavyERA" }
local DESIGNER_ARMOR_FIELDS = { "Density", "CostMul", "KineticMul", "ChemicalMul" }
-- Engine types designer.js filters on (P.fuel) and the engine fields it reads.
local DESIGNER_ENGINE_TYPES = { "GenericDiesel", "Turbine", "GenericPetrol" }

local function IsNumber(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function IsTriple(value)
	return type(value) == "table" and #value == 3 and IsNumber(value[1]) and IsNumber(value[2]) and IsNumber(value[3])
end

local function ListLua(dir)
	local names = {}
	local windows = package.config:sub(1, 1) == "\\"
	local command
	if windows then
		command = 'dir /b "' .. dir:gsub("/", "\\") .. '\\*.lua" 2>nul'
	else
		command = 'ls "' .. dir .. '" 2>/dev/null'
	end
	local list = io.popen(command)
	if not list then return names end
	for line in list:lines() do
		line = line:gsub("%s+$", "")
		if line:match("%.lua$") then names[#names + 1] = line end
	end
	list:close()
	-- Base definitions first: later files inherit from them.
	table.sort(names, function(a, b)
		local baseA, baseB = a:match("^base") ~= nil, b:match("^base") ~= nil
		if baseA ~= baseB then return baseA end
		return a < b
	end)
	return names
end

local function ReadLines(path)
	local file = io.open(path, "rb")
	if not file then return {} end
	local lines = {}
	for line in (file:read("*a") .. "\n"):gmatch("(.-)\r?\n") do lines[#lines + 1] = line end
	file:close()
	return lines
end

-- A value that absorbs any use (call, index, arithmetic): stands in for engine functions the definitions touch.
local function NewStub()
	local stub = {}
	local meta = {}
	meta.__index = function() return stub end
	meta.__call = function() return stub end
	for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__concat" }) do
		meta[op] = function() return stub end
	end
	meta.__lt = function() return false end
	meta.__le = function() return false end
	return setmetatable(stub, meta)
end

-- Runs the ACF-3 definitions under acfRoot (the ACF-3 lua folder). Returns the class table and the sandbox's ACF table.
local function LoadAcf(acfRoot)
	local stub = NewStub()
	local classes, where, errors = {}, {}, {}
	local classApi = setmetatable({}, { __index = function() return stub end })
	function classApi.DefineClass(name, parentOrFn, fn)
		local parentName
		if type(parentOrFn) == "string" then parentName = parentOrFn else fn = parentOrFn end
		local parent = parentName and classes[parentName] or nil
		local class = {}
		if parent then setmetatable(class, { __index = parent }) end
		classes[name] = class
		where[name] = { Parent = parentName }
		if type(fn) == "function" then
			local info = debug.getinfo(fn, "S")
			where[name].File, where[name].Line, where[name].Last = info.source:gsub("^@", ""), info.linedefined, info.lastlinedefined
			local ok, err = pcall(fn, class, parent)
			if not ok then errors[#errors + 1] = name .. ": " .. tostring(err) end
		end
		return class
	end
	-- Vectors and angles are plain tables so attachment and breech positions can be read back.
	local vectorMeta = { __index = function() return stub end }
	local function Component(value, key)
		if type(value) == "table" then return rawget(value, key) or 0 end
		return value
	end
	local function NewVector(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, vectorMeta) end
	local function Combine(op)
		return function(a, b) return NewVector(op(Component(a, "x"), Component(b, "x")), op(Component(a, "y"), Component(b, "y")), op(Component(a, "z"), Component(b, "z"))) end
	end
	vectorMeta.__add = Combine(function(a, b) return a + b end)
	vectorMeta.__sub = Combine(function(a, b) return a - b end)
	vectorMeta.__mul = Combine(function(a, b) return a * b end)
	vectorMeta.__div = Combine(function(a, b) return a / b end)
	vectorMeta.__unm = function(a) return NewVector(-a.x, -a.y, -a.z) end
	local angleMeta = { __index = function() return stub end }
	for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__unm" }) do angleMeta[op] = function() return stub end end
	local function NewAngle(pitch, yaw, roll) return setmetatable({ p = pitch or 0, y = yaw or 0, r = roll or 0 }, angleMeta) end
	-- Attachments as ACF.SetCustomAttachment(s) / AddCustomAttachment(s) leave them: model -> list of entries.
	local attachments = {}
	local function Site()
		local info = debug.getinfo(3, "Sl")
		return info.source:gsub("^@", "") .. ":" .. info.currentline
	end
	local function Record(model, entries, clear, site)
		if type(model) ~= "string" then return end
		if clear or not attachments[model] then attachments[model] = {} end
		for _, entry in ipairs(entries) do
			local pos, ang = entry.Pos or NewVector(), entry.Ang or NewAngle()
			table.insert(attachments[model], { Name = entry.Name, Pos = { pos.x, pos.y, pos.z }, Ang = { ang.p, ang.y, ang.r }, Where = site })
		end
	end
	local acf = setmetatable({
		Classes = classApi,
		SetCustomAttachment = function(model, name, pos, ang) Record(model, { { Name = name, Pos = pos, Ang = ang } }, true, Site()) end,
		AddCustomAttachment = function(model, name, pos, ang) Record(model, { { Name = name, Pos = pos, Ang = ang } }, false, Site()) end,
		SetCustomAttachments = function(model, list) Record(model, type(list) == "table" and list or {}, true, Site()) end,
		AddCustomAttachments = function(model, list) Record(model, type(list) == "table" and list or {}, false, Site()) end,
	}, { __index = function() return stub end })
	local sandboxMath = setmetatable({
		Clamp = function(value, low, high) return math.max(low, math.min(high, value)) end,
		Round = function(value, places) local mult = 10 ^ (places or 0) return math.floor(value * mult + 0.5) / mult end,
		Remap = function(value, inMin, inMax, outMin, outMax) return outMin + (value - inMin) / (inMax - inMin) * (outMax - outMin) end,
	}, { __index = math })
	local env = setmetatable({ ACF = acf, math = sandboxMath, Vector = NewVector, Angle = NewAngle, SERVER = false, CLIENT = false }, {
		__index = function(_, name)
			local value = _G[name]
			if value ~= nil then return value end
			return stub
		end,
	})
	env._G = env
	local function Run(path)
		local chunk, err = loadfile(path)
		if not chunk then
			-- GMod's Lua accepts `continue`; read as `break` here, since only top-level class definitions run,
			-- never the functions that contain loops.
			local text = table.concat(ReadLines(path), "\n"):gsub("%f[%w_]continue%f[^%w_]", "break")
			chunk, err = loadstring(text, "@" .. path)
		end
		if not chunk then errors[#errors + 1] = tostring(err) return end
		setfenv(chunk, env)
		local ok, runErr = pcall(chunk)
		if not ok then errors[#errors + 1] = path .. ": " .. tostring(runErr) end
	end
	-- ACF.GetTorque and ACF.AddEnginePerformanceData are taken from util_sh.lua as written there; the rest of that
	-- file uses syntax plain Lua does not accept.
	local utilLines = ReadLines(acfRoot .. "acf/core/utilities/util_sh.lua")
	local pieces = {}
	for _, header in ipairs({ "function ACF.GetTorque(", "function ACF.AddEnginePerformanceData(" }) do
		for index, line in ipairs(utilLines) do
			if line:find(header, 1, true) then
				local last = index
				while utilLines[last] and utilLines[last] ~= "\tend" do last = last + 1 end
				pieces[#pieces + 1] = table.concat(utilLines, "\n", index, last)
				break
			end
		end
	end
	local engineMath, mathErr = loadstring("local Clamp = math.Clamp\n" .. table.concat(pieces, "\n"), "=util_sh.lua(engine functions)")
	if engineMath then
		setfenv(engineMath, env)
		local ok, runErr = pcall(engineMath)
		if not ok then errors[#errors + 1] = "util_sh.lua: " .. tostring(runErr) end
	else
		errors[#errors + 1] = tostring(mathErr)
	end
	for _, sub in ipairs(ACF_SUBDIRS) do
		local dir = acfRoot .. "acf/entities/" .. sub
		for _, name in ipairs(ListLua(dir)) do Run(dir .. "/" .. name) end
	end
	return { Classes = classes, Where = where, Errors = errors, Acf = acf, Attachments = attachments }
end

-- Where a class field is written: "file:line" of the first class up the parent chain that sets it itself.
local function FieldWhere(acfData, className, field, subField)
	local name = className
	while name do
		local class = acfData.Classes[name]
		local info = acfData.Where[name]
		if not class or not info then return "?" end
		if rawget(class, field) ~= nil then
			if info.File then
				local lines = ReadLines(info.File)
				local pattern = subField and (subField .. "%s*=") or ("CLASS%." .. field .. "%f[%W]")
				local from = info.Line
				if subField then
					for number = info.Line, info.Last do
						if lines[number] and lines[number]:find("CLASS%." .. field .. "%f[%W]") then from = number break end
					end
				end
				for number = from, info.Last do
					if lines[number] and lines[number]:find(pattern) then return info.File .. ":" .. number end
				end
				return info.File .. ":" .. info.Line
			end
			return "?"
		end
		name = info.Parent
	end
	return "(not set by any class in the chain)"
end

-- Header bounding box of a compiled model: size along each axis and the minimum corner, in inches (rounded to 2 places).
local function ModelBounds(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local head = file:read(160)
	file:close()
	if not head or #head < 152 then return nil end
	local ffi = require("ffi")
	local box = ffi.new("float[12]")
	ffi.copy(box, head:sub(105, 152), 48)
	local lowIndex, highIndex = 6, 9 -- view bounding box
	if box[6] == 0 and box[7] == 0 and box[8] == 0 and box[9] == 0 and box[10] == 0 and box[11] == 0 then
		lowIndex, highIndex = 0, 3 -- hull bounding box
	end
	local size, low = {}, {}
	for axis = 0, 2 do
		size[axis + 1] = box[highIndex + axis] - box[lowIndex + axis]
		low[axis + 1] = box[lowIndex + axis]
	end
	return size, low
end

local function Same(a, b, tolerance)
	if IsNumber(a) and IsNumber(b) then return math.abs(a - b) <= (tolerance or 1e-9) end
	return a == b
end

local function Show(value)
	if value == nil then return "nil" end
	if type(value) == "string" then return '"' .. value .. '"' end
	if type(value) == "table" then
		local parts = {}
		for index, entry in ipairs(value) do parts[index] = tostring(entry) end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return tostring(value)
end

return function(check, root)
	local dataPath = root .. "lua/tw/sv_toolkit.lua"
	dofile(dataPath)
	local kit = TW and TW.Toolkit
	check(type(kit) == "table", "toolkit: sv_toolkit.lua defines TW.Toolkit")
	if type(kit) ~= "table" then return end

	-- Shape ---------------------------------------------------------------------------------------------------------
	for _, category in ipairs(CATEGORIES) do
		check(type(kit[category]) == "table" and #kit[category] > 0, "toolkit: category " .. category .. " is present and not empty")
		local seen, duplicates = {}, {}
		for _, entry in ipairs(kit[category] or {}) do
			if type(entry.id) ~= "string" or entry.id == "" then
				duplicates[#duplicates + 1] = "(entry without an id)"
			elseif seen[entry.id] then
				duplicates[#duplicates + 1] = entry.id
			end
			seen[entry.id] = true
		end
		check(#duplicates == 0, "toolkit: no duplicate or missing ids in " .. category .. " " .. table.concat(duplicates, ","))
	end
	check(type(kit.globals) == "table" and next(kit.globals) ~= nil, "toolkit: globals is present and not empty")
	check(type(kit.source) == "string" and kit.source ~= "", "toolkit: source text is present")
	check(IsNumber(kit.torque_mult) and kit.torque_mult > 0, "toolkit: torque_mult is a positive number (designer.js T.torque_mult)")

	local badEngines, badGearboxes, badGuns, badCrew, badArmor, badFuel = {}, {}, {}, {}, {}, {}
	local typesPresent = {}
	for _, engine in ipairs(kit.engines or {}) do
		typesPresent[engine.type] = true
		local fuelOk = type(engine.fuel) == "table" and #engine.fuel > 0
		if not (type(engine.name) == "string" and type(engine.type) == "string" and fuelOk and IsNumber(engine.mass) and engine.mass > 0
			and IsNumber(engine.peak_kw) and engine.peak_kw > 0 and IsNumber(engine.torque) and engine.torque > 0
			and IsNumber(engine.cost) and engine.cost > 0 and IsTriple(engine.size_in)
			and IsNumber(engine.idle) and IsNumber(engine.redline) and engine.redline > engine.idle and IsNumber(engine.eff)) then
			badEngines[#badEngines + 1] = tostring(engine.id)
		end
	end
	check(#badEngines == 0, "toolkit: every engine has name, type, fuel, positive mass, torque, peak_kw and cost, a size_in triple, idle < redline and eff " .. table.concat(badEngines, ","))
	for _, name in ipairs(DESIGNER_ENGINE_TYPES) do
		check(typesPresent[name], "toolkit: at least one engine of type " .. name .. " (designer.js filters on it)")
	end
	for _, gearbox in ipairs(kit.gearboxes or {}) do
		if not (type(gearbox.name) == "string" and IsNumber(gearbox.mass) and gearbox.mass > 0 and IsNumber(gearbox.max_torque) and gearbox.max_torque > 0 and IsTriple(gearbox.size_in)) then
			badGearboxes[#badGearboxes + 1] = tostring(gearbox.id)
		end
	end
	check(#badGearboxes == 0, "toolkit: every gearbox has name, positive mass and max_torque and a size_in triple " .. table.concat(badGearboxes, ","))
	for _, gun in ipairs(kit.guns or {}) do
		local cal = gun.cal
		-- A gun without a mass or round table is allowed only when the data says so by leaving the field out.
		if not (type(gun.name) == "string" and type(cal) == "table" and IsNumber(cal.Base) and cal.Base > 0 and IsNumber(cal.Min) and IsNumber(cal.Max)
			and cal.Min <= cal.Max and IsNumber(gun.scale_factor) and gun.scale_factor > 0 and IsNumber(gun.cost_scalar)
			and (gun.mass == nil or (IsNumber(gun.mass) and gun.mass > 0)) and IsTriple(gun.size_in) and IsTriple(gun.lo_in)
			and (gun.round == nil or type(gun.round) == "table")) then
			badGuns[#badGuns + 1] = tostring(gun.id)
		end
	end
	check(#badGuns == 0, "toolkit: every gun has name, cal.Base/Min/Max with Min <= Max, scale_factor, cost_scalar, size_in and lo_in " .. table.concat(badGuns, ","))
	local cannon
	for _, gun in ipairs(kit.guns or {}) do if gun.id == "Cannon" then cannon = gun end end
	check(cannon and IsNumber(cannon.mass) and cannon.mass > 0 and IsNumber(cannon.cal and cannon.cal.Base) and IsNumber(cannon.scale_factor) and IsNumber(cannon.cost_scalar),
		"toolkit: the Cannon gun has mass, cal.Base, scale_factor and cost_scalar (designer.js this.gun.Cannon)")
	for _, member in ipairs(kit.crew or {}) do
		if not (IsNumber(member.mass) and member.mass > 0) then badCrew[#badCrew + 1] = tostring(member.id) end
	end
	check(#badCrew == 0, "toolkit: every crew type has a positive mass " .. table.concat(badCrew, ","))
	local armorById = {}
	for _, material in ipairs(kit.armor or {}) do
		armorById[material.id] = material
		if not (IsNumber(material.Density) and material.Density > 0 and IsNumber(material.CostMul) and IsNumber(material.HealthMul)
			and IsNumber(material.KineticMul) and IsNumber(material.ChemicalMul) and IsNumber(material.SpallMul) and type(material.IsExplosive) == "boolean") then
			badArmor[#badArmor + 1] = tostring(material.id)
		end
	end
	check(#badArmor == 0, "toolkit: every armour material has Density > 0, CostMul, HealthMul, KineticMul, ChemicalMul, SpallMul and IsExplosive " .. table.concat(badArmor, ","))
	local missingMaterials = {}
	for _, name in ipairs(DESIGNER_ARMOR) do
		local material = armorById[name]
		for _, field in ipairs(DESIGNER_ARMOR_FIELDS) do
			if not (material and IsNumber(material[field])) then missingMaterials[#missingMaterials + 1] = name .. "." .. field end
		end
	end
	check(#missingMaterials == 0, "toolkit: the armour fields designer.js reads exist on the materials it names " .. table.concat(missingMaterials, ","))
	for _, fuel in ipairs(kit.fuel or {}) do
		if not (IsNumber(fuel.density) and fuel.density > 0) then badFuel[#badFuel + 1] = tostring(fuel.id) end
	end
	check(#badFuel == 0, "toolkit: every fuel has a positive density " .. table.concat(badFuel, ","))

	-- Placement and link data ---------------------------------------------------------------------------------------
	local function IsMount(mount)
		return type(mount) == "table" and IsTriple(mount.pos) and IsTriple(mount.ang)
	end
	local badMounts = {}
	for _, engine in ipairs(kit.engines) do
		if not (type(engine.model) == "string" and engine.model ~= "" and IsTriple(engine.lo_in) and IsMount(engine.shaft)) then badMounts[#badMounts + 1] = "engine " .. tostring(engine.id) end
	end
	for _, gearbox in ipairs(kit.gearboxes) do
		local attach = gearbox.attach
		if not (type(gearbox.model) == "string" and gearbox.model ~= "" and IsTriple(gearbox.lo_in) and type(attach) == "table"
			and IsMount(attach.input) and IsMount(attach.driveshaftL) and IsMount(attach.driveshaftR)) then
			badMounts[#badMounts + 1] = "gearbox " .. tostring(gearbox.id)
		end
	end
	local gunsWithBreech = 0
	for _, gun in ipairs(kit.guns) do
		local breechOk = gun.breech == nil or (type(gun.breech) == "table" and IsTriple(gun.breech.pos) and IsNumber(gun.breech.caliber) and gun.breech.caliber > 0)
		if gun.breech ~= nil then gunsWithBreech = gunsWithBreech + 1 end
		if not (type(gun.model) == "string" and gun.model ~= "" and breechOk) then badMounts[#badMounts + 1] = "gun " .. tostring(gun.id) end
	end
	check(#badMounts == 0, "toolkit: every engine has model, lo_in and shaft; every gearbox model, lo_in and attach (input, driveshaftL, driveshaftR); every gun a model and a well-formed breech or none " .. table.concat(badMounts, ","))
	check(gunsWithBreech > 0 and cannon and cannon.breech ~= nil, "toolkit: the Cannon has a breech (sv_chassis.lua places its autoloader from it)")

	-- Against the values measured in game and written into lua/tw/sv_chassis.lua. The measured figures are whole
	-- numbers, so ACF's exact value is compared after rounding to the nearest whole unit; the exact pair is printed.
	local chassisLines = ReadLines(root .. "lua/tw/sv_chassis.lua")
	local chassisText = table.concat(chassisLines, "\n")
	check(#chassisLines > 0, "chassis cross-check: lua/tw/sv_chassis.lua is readable")
	local function RoundUnit(value) return math.floor(value + 0.5) end
	local engineById, gearboxById, gunById = {}, {}, {}
	for _, engine in ipairs(kit.engines) do engineById[engine.id] = engine end
	for _, gearbox in ipairs(kit.gearboxes) do gearboxById[gearbox.id] = gearbox end
	for _, gun in ipairs(kit.guns) do gunById[gun.id] = gun end
	local engineCount = 0
	for engineId, model, output, half in chassisText:gmatch('type = "ACF%.Engines%.([^"]+)", model = "([^"]+)", output = (%d+)[^\n]-half = (%d+)') do
		engineCount = engineCount + 1
		local engine = engineById[engineId]
		output, half = tonumber(output), tonumber(half)
		check(engine ~= nil and engine.model == model, "chassis cross-check: engine " .. engineId .. " is in the toolkit with model " .. model)
		if engine and engine.shaft and IsTriple(engine.size_in) and IsTriple(engine.lo_in) then
			check(RoundUnit(-engine.shaft.pos[1]) == output,
				"chassis cross-check: " .. engineId .. " output is " .. output .. " behind its origin in sv_chassis.lua; ACF's driveshaft pos is " .. Show(engine.shaft.pos))
			local width = engine.size_in[2]
			check(RoundUnit(width / 2) == half, "chassis cross-check: " .. engineId .. " half width is " .. half .. " in sv_chassis.lua; its model's width is " .. width .. " (half " .. width / 2 .. ")")
			check(math.abs(engine.lo_in[2] + width / 2) < 0.06, "chassis cross-check: " .. engineId .. " model box is centred across (lo_in " .. engine.lo_in[2] .. ", width " .. width .. ")")
		end
	end
	check(engineCount >= 4, "chassis cross-check: found the engines in sv_chassis.lua (" .. engineCount .. ")")
	local gearboxInput = tonumber(chassisText:match("GEARBOX_INPUT, SHAFT = (%d+)"))
	check(gearboxInput ~= nil, "chassis cross-check: found GEARBOX_INPUT in sv_chassis.lua")
	local transaxial = gearboxById["CVT-T"]
	if gearboxInput and transaxial and transaxial.attach then
		check(RoundUnit(transaxial.attach.input.pos[1]) == gearboxInput, "chassis cross-check: transaxial input is " .. gearboxInput .. " ahead of the gearbox origin in sv_chassis.lua; ACF's input pos is " .. Show(transaxial.attach.input.pos))
	end
	local breechCount = 0
	for weapon, offset, caliber in chassisText:gmatch('weapon = "ACF%.Guns%.(%w+)"[^\n]*\n[^\n]-breech = ([%d%.]+) / (%d+)') do
		breechCount = breechCount + 1
		local gun = gunById[weapon]
		check(gun ~= nil and gun.breech ~= nil, "chassis cross-check: gun " .. weapon .. " has a breech in the toolkit")
		if gun and gun.breech then
			local fromAcf = -gun.breech.pos[1] / (gun.breech.caliber * 10)
			check(math.abs(fromAcf - tonumber(offset) / tonumber(caliber)) < 1e-9,
				"chassis cross-check: " .. weapon .. " breech is " .. offset .. " / " .. caliber .. " in sv_chassis.lua; ACF's is " .. -gun.breech.pos[1] .. " / " .. gun.breech.caliber * 10)
		end
	end
	check(breechCount >= 2, "chassis cross-check: found the guns' breech figures in sv_chassis.lua (" .. breechCount .. ")")

	-- Crew models, turret parts, containers -------------------------------------------------------------------------
	local badParts = {}
	check(type(kit.crew_models) == "table" and #kit.crew_models > 0, "toolkit: crew_models is present and not empty")
	local crewModelById = {}
	for _, model in ipairs(kit.crew_models or {}) do
		crewModelById[model.id] = model
		local ergoOk = type(model.ergo) == "table" and next(model.ergo) ~= nil
		for _, score in pairs(type(model.ergo) == "table" and model.ergo or {}) do ergoOk = ergoOk and IsNumber(score) and score >= 0 end
		if not (type(model.id) == "string" and type(model.name) == "string" and type(model.model) == "string" and IsTriple(model.size_in)
			and IsTriple(model.lo_in) and IsTriple(model.scan) and IsTriple(model.mouth) and ergoOk) then
			badParts[#badParts + 1] = "crew model " .. tostring(model.id)
		end
	end
	local turret = kit.turret
	check(type(turret) == "table", "toolkit: turret is present")
	turret = type(turret) == "table" and turret or {}
	local function Limits(value, keys)
		if type(value) ~= "table" then return false end
		for _, key in ipairs(keys) do if not IsNumber(value[key]) then return false end end
		return true
	end
	for _, part in ipairs(turret.drives or {}) do
		if not (type(part.id) == "string" and type(part.ID) == "string" and type(part.model) == "string" and IsNumber(part.Mass) and part.Mass > 0
			and Limits(part.Size, { "Base", "Min", "Max", "Ratio" }) and part.Size.Min < part.Size.Base and part.Size.Base < part.Size.Max
			and Limits(part.Teeth, { "Min", "Max" }) and Limits(part.MassLimit, { "Min", "Max" }) and IsTriple(part.size_in) and IsTriple(part.lo_in)) then
			badParts[#badParts + 1] = "turret drive " .. tostring(part.id)
		end
	end
	for _, part in ipairs(turret.motors or {}) do
		if not (type(part.id) == "string" and type(part.ID) == "string" and type(part.model) == "string" and IsNumber(part.Mass) and IsNumber(part.Speed)
			and IsNumber(part.Efficiency) and IsNumber(part.Accel) and Limits(part.ScaleLimit, { "Min", "Max" }) and Limits(part.Teeth, { "Base", "Min", "Max" })
			and Limits(part.Torque, { "Min", "Max" }) and IsTriple(part.size_in) and IsTriple(part.lo_in)) then
			badParts[#badParts + 1] = "turret motor " .. tostring(part.id)
		end
	end
	for _, part in ipairs(turret.gyros or {}) do
		if not (type(part.id) == "string" and type(part.ID) == "string" and type(part.model) == "string" and IsNumber(part.Mass) and type(part.IsDual) == "boolean") then
			badParts[#badParts + 1] = "turret gyro " .. tostring(part.id)
		end
	end
	local loader = turret.autoloader
	if not (type(loader) == "table" and type(loader.model) == "string" and IsTriple(loader.ref_size) and IsTriple(loader.size_in) and IsTriple(loader.lo_in)) then
		badParts[#badParts + 1] = "turret autoloader"
	end
	local containers = kit.containers
	if not (type(containers) == "table" and IsNumber(containers.ContainerMinSize) and IsNumber(containers.ContainerMaxSize) and containers.ContainerMinSize < containers.ContainerMaxSize) then
		badParts[#badParts + 1] = "containers"
	end
	check(#badParts == 0, "toolkit: crew_models, turret (drives, motors, gyros, autoloader) and containers are well formed " .. table.concat(badParts, ","))
	check(#(turret.drives or {}) == 2 and #(turret.motors or {}) == 2 and #(turret.gyros or {}) == 2, "toolkit: turret has two drives, two motors and two gyros")
	for _, name in ipairs({ "MinAutoloaderCaliber", "MaxAutoloaderCaliber", "MinAutoloaderLength", "MaxAutoloaderLength" }) do
		check(IsNumber(kit.globals[name]), "toolkit: globals holds " .. name .. " (the autoloader's limits are not repeated in turret.autoloader)")
	end

	-- Seated crew models in lua/tw/sv_chassis.lua (Chassis.SEATED) against ACF's crew models. head is the headroom a
	-- model needs: ACF's mouth height plus a head, so its difference from the mouth should be one constant; eyeY and
	-- eyeZ are ScanOffsetL; back and front are how far the model's box reaches behind and ahead of its origin along y.
	local seatedCount, headExtra = 0, nil
	for id, model, head, eyeY, eyeZ, back, front in chassisText:gmatch('id = "([%w_]+)", model = "([^"]+)", head = (%-?[%d.]+), eyeY = (%-?[%d.]+), eyeZ = (%-?[%d.]+), back = ([%d.]+), front = ([%d.]+)') do
		seatedCount = seatedCount + 1
		head, eyeY, eyeZ, back, front = tonumber(head), tonumber(eyeY), tonumber(eyeZ), tonumber(back), tonumber(front)
		check(crewModelById[id] ~= nil, "chassis cross-check: Chassis.SEATED id " .. id .. " is a crew model id in ACF (ACF ids: " .. (function()
			local ids = {}
			for _, entry in ipairs(kit.crew_models or {}) do ids[#ids + 1] = entry.id end
			return table.concat(ids, ", ")
		end)() .. ")")
		local entry
		for _, candidate in ipairs(kit.crew_models or {}) do if candidate.model == model then entry = candidate end end
		check(entry ~= nil, "chassis cross-check: Chassis.SEATED model " .. model .. " is an ACF crew model")
		if entry and IsTriple(entry.scan) and IsTriple(entry.mouth) and IsTriple(entry.lo_in) and IsTriple(entry.size_in) then
			check(entry.scan[2] == eyeY and entry.scan[3] == eyeZ, "chassis cross-check: " .. model .. " eye (" .. eyeY .. ", " .. eyeZ .. ") in sv_chassis.lua; ACF's ScanOffsetL is " .. Show(entry.scan))
			local extra = head - entry.mouth[3]
			headExtra = headExtra or extra
			check(extra == headExtra and extra > 0, "chassis cross-check: " .. model .. " head " .. head .. " is ACF's mouth height " .. entry.mouth[3] .. " plus " .. extra .. " (the other seated models add " .. headExtra .. ")")
			check(math.abs(back + entry.lo_in[2]) < 0.051, "chassis cross-check: " .. model .. " back " .. back .. " in sv_chassis.lua; its box reaches " .. -entry.lo_in[2] .. " behind the origin")
			check(math.abs(front - (entry.size_in[2] + entry.lo_in[2])) < 0.051, "chassis cross-check: " .. model .. " front " .. front .. " in sv_chassis.lua; its box reaches " .. entry.size_in[2] + entry.lo_in[2] .. " ahead of the origin")
		end
	end
	check(seatedCount == 3, "chassis cross-check: found the three seated models in sv_chassis.lua (" .. seatedCount .. ")")

	-- Against the installed ACF-3 ---------------------------------------------------------------------------------
	local acfRoot = root .. "../ACF-3/lua/"
	local probe = io.open(acfRoot .. "acf/entities/engines/baseengine.lua", "rb")
	if not probe then
		print("SKIPPED toolkit vs ACF-3 comparison: ACF-3 not found at " .. acfRoot)
		return
	end
	probe:close()

	local acfData = LoadAcf(acfRoot)
	local classes = acfData.Classes
	local modelRoot = acfRoot .. "../"
	check(type(acfData.Acf.AddEnginePerformanceData) == "function", "acf: the installed util_sh.lua defines ACF.AddEnginePerformanceData")
	if #acfData.Errors > 0 then
		print("INFO toolkit test: " .. #acfData.Errors .. " ACF-3 definition(s) raised errors in the sandbox: " .. table.concat(acfData.Errors, " | "))
	end

	-- One compared field: label, toolkit value, installed value; options: Field (ACF field name when it differs from
	-- the label), Sub (key inside that field), Tol (numeric tolerance), Where (location text overriding the search).
	local function Row(label, toolkitValue, installedValue, options)
		options = options or {}
		return { Label = label, Toolkit = toolkitValue, Installed = installedValue, Field = options.Field, Sub = options.Sub, Tol = options.Tol, Where = options.Where }
	end

	-- Compare helper: records one check per entry listing every field that differs.
	local function Compare(label, className, entry, rows)
		local class = classes[className]
		if not class then
			check(false, label .. " " .. tostring(entry.id) .. ": no class " .. className .. " in the installed ACF-3")
			return
		end
		local diffs = {}
		for _, row in ipairs(rows) do
			if not Same(row.Toolkit, row.Installed, row.Tol) then
				local place = row.Where or FieldWhere(acfData, className, row.Field or row.Label, row.Sub)
				diffs[#diffs + 1] = row.Label .. ": toolkit=" .. Show(row.Toolkit) .. " installed=" .. Show(row.Installed) .. " (" .. place .. ")"
			end
		end
		check(#diffs == 0, label .. " " .. tostring(entry.id) .. " differs from ACF-3: " .. table.concat(diffs, "; "))
	end

	local function SizeRows(entry, class, className)
		local rows = {}
		local file = modelRoot .. tostring(class.Model)
		local size, low = ModelBounds(file)
		if not size then
			rows[1] = Row("size_in", entry.size_in ~= nil and "present" or nil, nil, { Field = "Model", Where = tostring(class.Model) .. " not readable" })
			return rows
		end
		local place = FieldWhere(acfData, className, "Model")
		for axis = 1, 3 do
			rows[#rows + 1] = Row("size_in[" .. axis .. "]", entry.size_in and entry.size_in[axis], size[axis], { Tol = SIZE_TOLERANCE, Where = place })
			if entry.lo_in then rows[#rows + 1] = Row("lo_in[" .. axis .. "]", entry.lo_in[axis], low[axis], { Tol = SIZE_TOLERANCE, Where = place }) end
		end
		return rows
	end

	-- The model path and, for a registered attachment, its position and angle against what the sandbox recorded.
	local function ModelRow(entry, class)
		return Row("model", entry.model, class.Model, { Field = "Model" })
	end

	local function AttachmentRows(label, toolkitMount, class, name)
		local recorded
		for _, item in ipairs(acfData.Attachments[class.Model] or {}) do
			if item.Name == name then recorded = item end
		end
		if not recorded then
			return { Row(label, toolkitMount ~= nil and "present" or nil, nil, { Where = tostring(class.Model) .. " has no registered " .. name .. " attachment" }) }
		end
		if not toolkitMount then return { Row(label, nil, "present", { Where = recorded.Where }) } end
		local rows = {}
		for axis = 1, 3 do
			rows[#rows + 1] = Row(label .. ".pos[" .. axis .. "]", toolkitMount.pos and toolkitMount.pos[axis], recorded.Pos[axis], { Tol = 1e-9, Where = recorded.Where })
			rows[#rows + 1] = Row(label .. ".ang[" .. axis .. "]", toolkitMount.ang and toolkitMount.ang[axis], recorded.Ang[axis], { Tol = 1e-9, Where = recorded.Where })
		end
		return rows
	end

	-- Constants from core/globals.lua ("ACF.<Name> = <number>"; the last assignment wins).
	local globalsText = table.concat(ReadLines(acfRoot .. "acf/core/globals.lua"), "\n")
	local installedGlobals = {}
	for name, value in globalsText:gmatch("ACF%.([%w_]+)%s*=%s*(%-?[%d%.]+)") do installedGlobals[name] = tonumber(value) end
	local globalDiffs, globalCount = {}, 0
	for name, value in pairs(kit.globals) do
		globalCount = globalCount + 1
		if not Same(value, installedGlobals[name]) then
			globalDiffs[#globalDiffs + 1] = name .. ": toolkit=" .. Show(value) .. " installed=" .. Show(installedGlobals[name]) .. " (" .. acfRoot .. "acf/core/globals.lua)"
		end
	end
	table.sort(globalDiffs)
	check(#globalDiffs == 0, "toolkit globals (" .. globalCount .. ") differ from ACF-3 core/globals.lua: " .. table.concat(globalDiffs, "; "))

	local kwPerPoint = installedGlobals.EngineKwPerPoint or kit.globals.EngineKwPerPoint

	for _, engine in ipairs(kit.engines) do
		local className = "ACF.Engines." .. engine.id
		local class = classes[className]
		if class then
			local typeName = type(class.Type) == "string" and class.Type or "ACF.EngineTypes.GenericPetrol"
			local engineType = classes[typeName] or classes["ACF.EngineTypes.GenericPetrol"]
			local peakKw, peakCost
			if engineType and type(acfData.Acf.AddEnginePerformanceData) == "function" then
				local curve = class.TorqueCurve or engineType.TorqueCurve
				local rpm = class.RPM or {}
				local probeClass = { TorqueCurve = curve, Torque = class.Torque, RPM = { Idle = rpm.Idle or 800, Limit = rpm.Limit or 4000 } }
				if type(curve) == "table" and type(probeClass.Torque) == "number" and pcall(acfData.Acf.AddEnginePerformanceData, probeClass) then
					peakKw = probeClass.PeakPower
					peakCost = 5 + peakKw / kwPerPoint
				end
			end
			local fuel = {}
			for key in pairs(class.Fuel or {}) do fuel[#fuel + 1] = tostring(key):gsub("^.*%.", "") end
			table.sort(fuel)
			local toolkitFuel = {}
			for index, name in ipairs(engine.fuel) do toolkitFuel[index] = name end
			table.sort(toolkitFuel)
			local rpm = class.RPM or {}
			local rows = {
				Row("name", engine.name, class.Name, { Field = "Name" }),
				Row("mass", engine.mass, class.Mass, { Field = "Mass" }),
				Row("torque", engine.torque, class.Torque, { Field = "Torque" }),
				Row("idle", engine.idle, rpm.Idle or 800, { Field = "RPM", Sub = "Idle" }),
				Row("redline", engine.redline, rpm.Limit or 4000, { Field = "RPM", Sub = "Limit" }),
				Row("type", engine.type, type(class.Type) == "string" and (class.Type:gsub("^.*%.", "")) or nil, { Field = "Type" }),
				Row("fuel", table.concat(toolkitFuel, ","), table.concat(fuel, ","), { Field = "Fuel" }),
				Row("eff", engine.eff, engineType and engineType.Efficiency, { Where = typeName }),
				Row("peak_kw", engine.peak_kw, peakKw, { Tol = ENGINE_PEAK_TOLERANCE, Where = FieldWhere(acfData, className, "Torque") .. " with the type's torque curve" }),
				Row("cost", engine.cost, peakCost, { Tol = ENGINE_PEAK_TOLERANCE, Where = "5 + peak_kw / ACF.EngineKwPerPoint" }),
				Row("trans", engine.trans == true and "yes" or "no", class.IsTrans == true and "yes" or "no", { Field = "IsTrans" }),
			}
			for _, row in ipairs(SizeRows(engine, class, className)) do rows[#rows + 1] = row end
			rows[#rows + 1] = ModelRow(engine, class)
			for _, row in ipairs(AttachmentRows("shaft", engine.shaft, class, "driveshaft")) do rows[#rows + 1] = row end
			Compare("engine", className, engine, rows)
		else
			Compare("engine", className, engine, {})
		end
	end

	for _, gearbox in ipairs(kit.gearboxes) do
		local className = "ACF.Gearboxes." .. gearbox.id
		local class = classes[className]
		local rows = {}
		if class then
			rows = {
				Row("name", gearbox.name, class.Name, { Field = "Name" }),
				Row("mass", gearbox.mass, class.Mass, { Field = "Mass" }),
				Row("max_torque", gearbox.max_torque, class.MaxTorque, { Field = "MaxTorque" }),
			}
			for _, row in ipairs(SizeRows(gearbox, class, className)) do rows[#rows + 1] = row end
			rows[#rows + 1] = ModelRow(gearbox, class)
			for _, name in ipairs({ "input", "driveshaftL", "driveshaftR" }) do
				for _, row in ipairs(AttachmentRows("attach." .. name, gearbox.attach and gearbox.attach[name], class, name)) do rows[#rows + 1] = row end
			end
		end
		Compare("gearbox", className, gearbox, rows)
	end

	for _, gun in ipairs(kit.guns) do
		local className = "ACF.Guns." .. gun.id
		local class = classes[className]
		local rows = {}
		if class then
			local limits = class.CaliberLimits or {}
			local round = class.Round
			rows = {
				Row("name", gun.name, class.Name, { Field = "Name" }),
				Row("mass", gun.mass, class.Mass, { Field = "Mass" }),
				Row("cal.Base", gun.cal.Base, limits.Base, { Field = "CaliberLimits", Sub = "Base" }),
				Row("cal.Min", gun.cal.Min, limits.Min, { Field = "CaliberLimits", Sub = "Min" }),
				Row("cal.Max", gun.cal.Max, limits.Max, { Field = "CaliberLimits", Sub = "Max" }),
				Row("scale_factor", gun.scale_factor, class.ScaleFactor or 1, { Field = "ScaleFactor" }),
				Row("cost_scalar", gun.cost_scalar, class.CostScalar, { Field = "CostScalar" }),
				Row("round", gun.round ~= nil and "table" or nil, type(round) == "table" and "table" or nil, { Field = "Round" }),
			}
			if gun.round and type(round) == "table" then
				for _, field in ipairs({ "MaxLength", "CaseScale", "PropLength" }) do
					rows[#rows + 1] = Row("round." .. field, gun.round[field], round[field], { Field = "Round", Sub = field })
				end
			end
			for _, row in ipairs(SizeRows(gun, class, className)) do rows[#rows + 1] = row end
			rows[#rows + 1] = ModelRow(gun, class)
			local installedBreech
			local configs = class.BreechConfigs
			for _, location in ipairs(type(configs) == "table" and configs.Locations or {}) do
				if location.Name == "Breech" and not installedBreech then installedBreech = location end
			end
			local breechWhere = FieldWhere(acfData, className, "BreechConfigs")
			if installedBreech then
				local pos = installedBreech.LPos
				rows[#rows + 1] = Row("breech", gun.breech ~= nil and "present" or nil, "present", { Where = breechWhere })
				if gun.breech then
					rows[#rows + 1] = Row("breech.caliber", gun.breech.caliber, configs.MeasuredCaliber, { Field = "BreechConfigs", Sub = "MeasuredCaliber" })
					for axis, key in ipairs({ "x", "y", "z" }) do
						rows[#rows + 1] = Row("breech.pos[" .. axis .. "]", gun.breech.pos and gun.breech.pos[axis], pos[key], { Tol = 1e-9, Where = breechWhere })
					end
				end
			else
				rows[#rows + 1] = Row("breech", gun.breech ~= nil and "present" or nil, nil, { Where = breechWhere })
			end
		end
		Compare("gun", className, gun, rows)
	end

	for _, member in ipairs(kit.crew) do
		local className = "ACF.CrewTypes." .. member.id
		local class = classes[className]
		Compare("crew", className, member, class and { Row("mass", member.mass, class.Mass, { Field = "Mass" }) } or {})
	end

	for _, material in ipairs(kit.armor) do
		local className = "ACF.ArmorTypes." .. material.id
		local class = classes[className]
		local rows = {}
		if class then
			for field, value in pairs(material) do
				if field ~= "id" then
					local installed = class[field]
					-- An unset flag reads as false in ACF-3.
					if type(value) == "boolean" and installed == nil then installed = false end
					rows[#rows + 1] = Row(field, value, installed)
				end
			end
			table.sort(rows, function(a, b) return a.Label < b.Label end)
		end
		Compare("armour", className, material, rows)
	end

	for _, fuel in ipairs(kit.fuel) do
		local className = "ACF.FuelTypes." .. fuel.id
		local class = classes[className]
		Compare("fuel", className, fuel, class and { Row("density", fuel.density, class.Density, { Field = "Density" }) } or {})
	end

	-- A table of numbers in the toolkit against the same-named ACF field, key by key and in count.
	local function TableRows(label, toolkitTable, installedTable, field)
		local rows = {}
		installedTable = type(installedTable) == "table" and installedTable or {}
		local toolkitCount, installedCount = 0, 0
		for key, value in pairs(toolkitTable or {}) do
			toolkitCount = toolkitCount + 1
			rows[#rows + 1] = Row(label .. "." .. key, value, installedTable[key], { Field = field, Sub = key })
		end
		for _ in pairs(installedTable) do installedCount = installedCount + 1 end
		rows[#rows + 1] = Row(label .. " (member count)", toolkitCount, installedCount, { Field = field })
		table.sort(rows, function(a, b) return a.Label < b.Label end)
		return rows
	end

	local function Append(rows, more)
		for _, row in ipairs(more) do rows[#rows + 1] = row end
	end

	local missingModels = {}
	for name in pairs(classes) do
		local id = name:match("^ACF%.CrewModels%.(.+)$")
		if id and id ~= "BaseCrewModel" and not crewModelById[id] then missingModels[#missingModels + 1] = id end
	end
	table.sort(missingModels)
	check(#missingModels == 0, "toolkit crew_models lacks crew model classes the installed ACF-3 defines: " .. table.concat(missingModels, ","))

	for _, model in ipairs(kit.crew_models) do
		local className = "ACF.CrewModels." .. model.id
		local class = classes[className]
		local rows = {}
		if class then
			rows = {
				Row("name", model.name, class.Name, { Field = "Name" }),
				Row("model", model.model, class.Model, { Field = "Model" }),
			}
			for axis, key in ipairs({ "x", "y", "z" }) do
				local scan, mouth = class.ScanOffsetL, class.MouthOffsetL
				rows[#rows + 1] = Row("scan[" .. axis .. "]", model.scan[axis], type(scan) == "table" and scan[key] or nil, { Field = "ScanOffsetL" })
				rows[#rows + 1] = Row("mouth[" .. axis .. "]", model.mouth[axis], type(mouth) == "table" and mouth[key] or nil, { Field = "MouthOffsetL" })
			end
			Append(rows, TableRows("ergo", model.ergo, class.BaseErgoScores, "BaseErgoScores"))
			Append(rows, SizeRows(model, class, className))
		end
		Compare("crew model", className, model, rows)
	end

	local function TurretRows(part, class, className)
		local rows = {
			Row("ID", part.ID, class.ID, { Field = "ID" }),
			Row("name", part.name, class.Name, { Field = "Name" }),
			Row("model", part.model, class.Model, { Field = "Model" }),
			Row("Mass", part.Mass, class.Mass, { Field = "Mass" }),
		}
		Append(rows, SizeRows(part, class, className))
		return rows
	end

	for _, part in ipairs(kit.turret.drives) do
		local className = "ACF.Turrets.Drive." .. part.id
		local class = classes[className]
		local rows = {}
		if class then
			rows = TurretRows(part, class, className)
			Append(rows, TableRows("Size", part.Size, class.Size, "Size"))
			Append(rows, TableRows("Teeth", part.Teeth, class.Teeth, "Teeth"))
			Append(rows, TableRows("MassLimit", part.MassLimit, class.MassLimit, "MassLimit"))
		end
		Compare("turret drive", className, part, rows)
	end

	for _, part in ipairs(kit.turret.motors) do
		local className = "ACF.Turrets.Motor." .. part.id
		local class = classes[className]
		local rows = {}
		if class then
			rows = TurretRows(part, class, className)
			for _, field in ipairs({ "Speed", "Efficiency", "Accel" }) do rows[#rows + 1] = Row(field, part[field], class[field], { Field = field }) end
			Append(rows, TableRows("ScaleLimit", part.ScaleLimit, class.ScaleLimit, "ScaleLimit"))
			Append(rows, TableRows("Teeth", part.Teeth, class.Teeth, "Teeth"))
			Append(rows, TableRows("Torque", part.Torque, class.Torque, "Torque"))
		end
		Compare("turret motor", className, part, rows)
	end

	for _, part in ipairs(kit.turret.gyros) do
		local className = "ACF.Turrets.Gyro." .. part.id
		local class = classes[className]
		local rows = {}
		if class then
			rows = TurretRows(part, class, className)
			rows[#rows + 1] = Row("IsDual", part.IsDual, class.IsDual, { Field = "IsDual" })
		end
		Compare("turret gyro", className, part, rows)
	end

	do -- The autoloader: its component class's model and the RefSize its entity scales from.
		local className = "ACF.Components.Autoloader"
		local class = classes[className]
		local rows = {}
		local loaderPath = acfRoot .. "entities/acf_autoloader/init.lua"
		local refSize, refLine
		for number, line in ipairs(ReadLines(loaderPath)) do
			local args = line:match("^local RefSize%s*=%s*Vector%(([^)]*)%)")
			if args then
				refSize = {}
				for value in args:gmatch("[^,]+") do refSize[#refSize + 1] = tonumber(value) end
				refLine = number
			end
		end
		if class then
			rows[#rows + 1] = Row("model", kit.turret.autoloader.model, class.Model, { Field = "Model" })
			Append(rows, SizeRows(kit.turret.autoloader, class, className))
		end
		for axis = 1, 3 do
			rows[#rows + 1] = Row("ref_size[" .. axis .. "]", kit.turret.autoloader.ref_size[axis], refSize and refSize[axis], { Where = loaderPath .. ":" .. tostring(refLine) })
		end
		Compare("turret autoloader", className, { id = "Autoloader" }, rows)
	end

	for _, key in ipairs({ "ContainerMinSize", "ContainerMaxSize" }) do
		check(Same(kit.containers[key], installedGlobals[key]), "containers." .. key .. " is " .. Show(kit.containers[key]) .. " in the toolkit and " .. Show(installedGlobals[key]) .. " in " .. acfRoot .. "acf/core/globals.lua")
	end

	-- Informational: ACF-3 ids the toolkit does not carry (not a failure: the toolkit is a chosen subset of ACF-3).
	local known = {}
	for _, engine in ipairs(kit.engines) do known["ACF.Engines." .. engine.id] = true end
	local extra = 0
	for name, class in pairs(classes) do
		if name:match("^ACF%.Engines%.") and type(class.Mass) == "number" and type(class.Torque) == "number" and not known[name] then extra = extra + 1 end
	end
	if extra > 0 then print("INFO toolkit test: the installed ACF-3 defines " .. extra .. " engine class(es) the toolkit does not list") end
end

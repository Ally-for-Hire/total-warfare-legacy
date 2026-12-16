-- Headless test of TW's incremental paster (lua/tw/sv_paste.lua, task P1) against mocked entities.
-- Loaded by run_tests.lua: dofile(...)(Check, Root). Proves the properties that broke the P1 yield attempt (dev/docs/PASTE.md 3b).
return function(check, root)
	local log, step = {}, 0
	local function Event(s) log[#log + 1] = s end

	local physMeta = {}
	physMeta.__index = physMeta
	function physMeta:EnableMotion(b) self.Motion = b end
	function physMeta:IsMoveable() return self.Motion ~= false end
	function physMeta:SetPos(p) self.Pos = p end
	function physMeta:SetAngles(a) self.Ang = a end

	local entMeta = {}
	entMeta.__index = entMeta
	local all = {}
	local function NewEnt(class)
		local e = setmetatable({ Class = class, Solid = true, Phys = setmetatable({}, physMeta), CreatedAt = step }, entMeta)
		all[#all + 1] = e
		for _, fn in pairs(hook.Hooks.OnEntityCreated or {}) do fn(e) end
		return e
	end
	function entMeta:GetClass() return self.Class end
	function entMeta:GetPhysicsObjectCount() return 1 end
	function entMeta:GetPhysicsObjectNum() return self.Phys end
	function entMeta:GetPhysicsObject() return self.Phys end
	function entMeta:IsSolid() return self.Solid end
	function entMeta:SetNotSolid(b) self.Solid = not b if b then Event("notsolid " .. self.Class) end end
	function entMeta:SetParent(p) self.Parent = p end
	function entMeta:GetPos() return self.Pos or Vector() end
	function entMeta:SetPos(p) self.Pos = p end
	function entMeta:SetAngles() end
	function entMeta:IsWorld() return false end
	function entMeta:SetSkin() end
	function entMeta:SetCollisionGroup() end
	function entMeta:Spawn() end
	function entMeta:Activate() end
	function entMeta:Remove() self.Valid = false end

	local function Factory(class)
		return { Args = { "Pos", "Angle", "Data" }, Func = function(_, pos, _, data)
			if data.Explode then local leak = NewEnt("leftover") error("factory blew up") end
			local e = NewEnt(class)
			e.Pos = pos
			if class == "acf_controller" then
				e.PostEntityPaste = function() Event("postpaste " .. class) end -- ACF's loop dropped the baseplate link (relink test)
				e.Link = function(me, t) if t.Class == "acf_baseplate" then me.Baseplate = t Event("relink") return true end return false, "no" end
			end
			Event("create " .. class)
			return e
		end }
	end
	local classes = { acf_baseplate = Factory("acf_baseplate"), acf_gun = Factory("acf_gun"), acf_controller = Factory("acf_controller"),
		gmod_wire_expression2 = Factory("gmod_wire_expression2"), bad_class = Factory("bad_class") }
	duplicator = {
		FindEntityClass = function(c) return classes[c] end, EntityModifiers = {}, BoneModifiers = {},
		ConstraintType = { Weld = { Args = { "Ent1", "Ent2", "Bone1", "Bone2" }, Func = function(a, b)
			Event("weld " .. a.Class .. "-" .. b.Class)
			return { }
		end } },
		DoGeneric = function() end,
	}
	local savedHook = { Add = hook.Add, Remove = hook.Remove, Call = hook.Call, GetTable = hook.GetTable, Hooks = hook.Hooks }
	hook.Hooks = hook.Hooks or {}
	local oldAdd = hook.Add
	hook.Add = function(name, id, fn) hook.Hooks[name] = hook.Hooks[name] or {} hook.Hooks[name][id] = fn if oldAdd then oldAdd(name, id, fn) end end
	hook.Remove = function(name, id) if hook.Hooks[name] then hook.Hooks[name][id] = nil end end
	hook.Call = function(name, _, ...) if name == "AdvDupe_FinishPasting" then Event("finish") hook.LastFinish = ... end end
	isvector = function(v) return type(v) == "table" and v.x ~= nil end
	isangle = function(a) return type(a) == "table" and a.p ~= nil end
	LocalToWorld = function(p, a, o) return p + o, a end
	SortedPairs = pairs
	scripted_ents = { GetMember = function() return nil end }
	SafeRemoveEntity = function(e) if e then e.Valid = false end end
	util.IsValidModel = function() return true end
	ents = { Create = NewEnt }
	game.GetWorld = function() return nil end
	local function Copy(t)
		if type(t) ~= "table" then return t end
		local o = {}
		for k, v in pairs(t) do o[k] = Copy(v) end
		return setmetatable(o, getmetatable(t))
	end
	table.Copy = function(t) if t == nil then return nil end return Copy(t) end
	math.Clamp = math.Clamp or function(v, a, b) return math.max(a, math.min(b, v)) end

	dofile(root .. "lua/tw/sv_paste.lua")
	dofile(root .. "lua/tw/sv_paste_constraints.lua")
	local p = TW.Paste

	local function Bone(x) return { [0] = { Pos = Vector(x, 0, 0), Angle = Angle(0, 0, 0) } } end
	local function Dupe()
		return {
			Entities = {
				[1] = { Class = "acf_baseplate", PhysicsObjects = Bone(0) },
				[2] = { Class = "acf_gun", PhysicsObjects = Bone(10), BuildDupeInfo = { DupeParentID = 1 } },
				[3] = { Class = "acf_controller", PhysicsObjects = Bone(20), EntityMods = { Baseplate = { 1 } } },
				[4] = { Class = "gmod_wire_expression2", PhysicsObjects = Bone(30) },
				[5] = { Class = "acf_gun" },                                   -- hostile: no physics table
				[6] = { Class = 42, PhysicsObjects = Bone(1) },               -- hostile: class is not a string
				[7] = { Class = "bad_class", Explode = true, PhysicsObjects = Bone(2) }, -- factory throws after creating
			},
			Constraints = {
				{ Type = "Weld", Entity = { { Index = 1 }, { Index = 2 } } },
				{ Type = "Weld", Entity = { { Index = 3 }, { Index = 4 } } },  -- waits for the chip
				{ Type = "Weld", Entity = { { Index = 1 }, { Index = 99 } } }, -- part that does not exist: dropped
			},
		}
	end

	-- Incremental build: every part and constraint gets its own tick.
	local src = Dupe()
	local result, err
	local savedJobMs = TW.JOB_MS
	TW.JOB_MS = -1 -- no share of the tick: every part and constraint yields
	check(p.Start(src, Vector(100, 0, 0), Angle(0, 0, 0), { Alive = function() return true end, Done = function(l, e) result, err = l, e end }), "paste: starts")
	check(p.Start(src, Vector(), Angle(0, 0, 0), {}) == false, "paste: one paste at a time")
	local finalStep
	for i = 1, 50 do
		step = i
		p.Step()
		if result or err then finalStep = i break end
	end
	check(result ~= nil and err == nil, "paste: incremental build finishes (" .. tostring(err) .. ")")
	check(result and #result == 4, "paste: baseplate, gun, controller, chip created; hostile entries skipped (" .. (result and #result or 0) .. ")")
	check((finalStep or 0) >= 4, "paste: spread over several ticks (" .. tostring(finalStep) .. ")")
	local joined = table.concat(log, ",")
	check(not joined:find("notsolid", 1, true), "paste: no part is ever made non-solid (ACF disables those for 30 s)")
	local chip, ctrl, gun
	for _, e in ipairs(result or {}) do
		if e.Class == "gmod_wire_expression2" then chip = e elseif e.Class == "acf_controller" then ctrl = e elseif e.Class == "acf_gun" then gun = e end
	end
	check(chip and chip.CreatedAt == finalStep, "paste: the code chip is created in the final tick")
	local function At(s) for i, l in ipairs(log) do if l == s then return i end end return math.huge end
	check(At("weld acf_controller-gmod_wire_expression2") > At("create gmod_wire_expression2"), "paste: chip constraint after the chip")
	check(At("postpaste acf_controller") > At("weld acf_controller-gmod_wire_expression2") and At("finish") > At("postpaste acf_controller"),
		"paste: PostEntityPaste after every constraint, FinishPasting last")
	local finishes = 0
	for _, l in ipairs(log) do if l == "finish" then finishes = finishes + 1 end end
	check(finishes == 1 and hook.LastFinish and hook.LastFinish[1].CreatedEntities[3] == ctrl, "paste: FinishPasting fires once with AD2's data shape")
	check(ctrl and ctrl.Baseplate and ctrl.Baseplate.Class == "acf_baseplate" and At("relink") > At("postpaste acf_controller"),
		"paste: a controller left without its baseplate by PostEntityPaste is relinked from the dupe's Baseplate mod")
	check(gun and gun.Parent ~= nil and gun.Parent.Class == "acf_baseplate", "paste: parenting restored")
	check(ctrl and ctrl.Phys.Motion == false and ctrl.Solid, "paste: parts end frozen and solid")
	check(src.Entities[1].Pos == nil and src.Entities[1].PhysicsObjects[0].Pos.x == 0, "paste: the cached dupe is not modified")
	local leftover = 0
	for _, e in ipairs(all) do if e.Class == "leftover" and e.Valid ~= false then leftover = leftover + 1 end end
	check(leftover == 0, "paste: a throwing factory's entities are removed")

	-- Abort: the owner dies mid-paste; every part goes.
	all, log, result, err = {}, {}, nil, nil
	local alive = true
	p.Start(Dupe(), Vector(), Angle(0, 0, 0), { Alive = function() return alive end, Done = function(l, e) result, err = l, e end })
	p.Step() p.Step()
	alive = false
	p.Step()
	local live = 0
	for _, e in ipairs(all) do if e.Valid ~= false then live = live + 1 end end
	check(err ~= nil and result == nil and live == 0 and p.Active == nil, "paste: abort removes every part (" .. live .. " left)")

	-- Synchronous run: the same build in one call.
	all, log = {}, {}
	local items = p.Run(Dupe(), Vector(), Angle(0, 0, 0))
	check(items and #items == 4 and table.concat(log, ","):find("finish", 1, true), "paste: synchronous run builds the same vehicle")

	-- Per-listener FinishPasting (hook.GetTable available): whole-vehicle listeners once in the final tick with every part;
	-- per-part listeners (proper_clipping) one part per call in later slices, all before Done; a throwing one stops nothing.
	all, log, result, err = {}, {}, nil, nil
	hook.GetTable = function() return hook.Hooks end
	local whole, per, doneAt = {}, {}, nil
	hook.Add("AdvDupe_FinishPasting", "E2_dupefinished", function(d, n)
		local c = 0
		for _ in pairs(d[1].CreatedEntities) do c = c + 1 end
		whole[#whole + 1] = { Step = step, Count = c, N = n }
	end)
	hook.Add("AdvDupe_FinishPasting", "A_thrower", function() error("listener blew up") end)
	hook.Add("AdvDupe_FinishPasting", "proper_clipping", function(d)
		local c = 0
		for _ in pairs(d[1].CreatedEntities) do c = c + 1 end
		per[#per + 1] = { Step = step, Count = c }
	end)
	TW.JOB_MS = -1
	p.Start(Dupe(), Vector(), Angle(0, 0, 0), { Done = function(l, e) result, err, doneAt = l, e, step end })
	for i = 1, 60 do
		step = i
		p.Step()
		if doneAt then break end
	end
	local perOk = #per == 4
	for _, r in ipairs(per) do perOk = perOk and r.Count == 1 and whole[1] and r.Step > whole[1].Step and r.Step <= doneAt end
	check(result and #whole == 1 and whole[1].Count == 4 and whole[1].N == 1, "paste: whole-vehicle FinishPasting listener runs once with every part")
	check(perOk, "paste: per-part FinishPasting listener runs once per part after the final tick, before Done (" .. #per .. ")")
	check(not table.concat(log, ","):find("finish", 1, true), "paste: listeners are called one by one, not through hook.Call")
	hook.GetTable = nil
	hook.Hooks.AdvDupe_FinishPasting = nil
	TW.JOB_MS = savedJobMs

	-- WarmPart: one part built through the paste path and removed in the same call; the cached table is not modified.
	local src, n0 = Dupe().Entities[2], #all
	local wOk = p.WarmPart(src, Vector(5, 0, 0), Angle(0, 0, 0))
	local built = all[n0 + 1]
	check(wOk and #all == n0 + 1 and built.Class == "acf_gun" and built.Valid == false and src.Pos == nil,
		"paste: WarmPart builds one part and removes it, source untouched")
	n0 = #all
	check(p.WarmPart(Dupe().Entities[4], Vector(), Angle(0, 0, 0)) == false and #all == n0, "paste: WarmPart skips chips")
	local bad = p.WarmPart(Dupe().Entities[7], Vector(), Angle(0, 0, 0))
	local left = 0
	for i = n0 + 1, #all do if all[i].Valid ~= false then left = left + 1 end end
	check(bad == false and left == 0, "paste: WarmPart with a throwing factory leaves nothing behind")
	check(p.WarmPart(nil) == false, "paste: WarmPart rejects a non-table")
	-- A class the server cannot make (its addon is not installed): the part is skipped, the class is remembered for the
	-- problem list, and the engine is asked once, not once per part (383 primitive_shape parts would be 383 console errors).
	do
		local savedCreate, asked = ents.Create, 0
		ents.Create = function(class) if class == "primitive_shape" then asked = asked + 1 return nil end return savedCreate(class) end
		local part = { Class = "primitive_shape", Model = "models/x.mdl", PhysicsObjects = Bone(5) } -- no factory: the generic path
		local ok1, why1 = p.WarmPart(part, Vector(), Angle(0, 0, 0))
		local ok2 = p.WarmPart(part, Vector(), Angle(0, 0, 0))
		ents.Create = savedCreate
		check(ok1 == false and ok2 == false and tostring(why1):find("primitive_shape", 1, true) ~= nil, "paste: a part of a class the server lacks is skipped and says which class (" .. tostring(why1) .. ")")
		check(asked == 1, "paste: the engine is asked for an unknown class once (" .. asked .. ")")
		local list = p.MissingClasses()
		check(#list == 1 and list[1] == "primitive_shape", "paste: the missing class is listed for the problem list")
		p.Missing = {}
	end

	-- A dupe is hostile input: a pose that is NaN, infinite or far outside any map never reaches the physics object
	-- (vphysics.dll faults on one), while a sane pose still does.
	do
		local function Set(pos, ang)
			local phys = setmetatable({}, physMeta)
			p.DoGenericPhysics({ GetPhysicsObjectNum = function() return phys end }, { PhysicsObjects = { [0] = { Pos = pos, Angle = ang } } })
			return phys
		end
		local still = Angle(0, 0, 0)
		check(p.DoGenericPhysics ~= nil and Set(Vector(0 / 0, 0, 0), still).Pos == nil and Set(Vector(0, math.huge, 0), still).Pos == nil
			and Set(Vector(0, 0, 9e9), still).Pos == nil and Set(Vector(0, 0, 0), Angle(0, 0 / 0, 0)).Ang == nil, "paste: a NaN, infinite or far-off pose is not given to physics")
		local good = Set(Vector(100, -200, 50), Angle(0, 90, 0))
		check(good.Pos and good.Pos.x == 100 and good.Ang and good.Motion == false, "paste: a sane pose is set and the part frozen")
	end

	-- Release paster: the factory profiler and line sampler are dev tools (lua/tw/dev/sv_paste_prof.lua, never shipped),
	-- so the shipped file swaps no engine or ACF function and sets no debug hook.
	do
		local h = io.open(root .. "lua/tw/sv_paste.lua", "rb") local s = h:read("*a") h:close()
		check(p.Profiled == nil and p.Sampled == nil and p.DevCreate == nil, "paste: the release paster has no profiler")
		check(not s:find("sethook", 1, true) and not s:find("jit.off", 1, true) and not s:find("FindMetaTable", 1, true),
			"paste: the release paster touches no debug hook, JIT switch or engine metatable")
	end
	dofile(root .. "lua/tw/dev/sv_paste_prof.lua")
	check(type(p.DevCreate) == "function" and type(p.Profiled) == "function", "paste: the dev profiler plugs into the paster")
	-- Factory profiler: every target is timed by its name while fn runs (nested calls counted in each), and every
	-- original is back afterwards, also when fn throws; a target whose function is missing is skipped.
	local fakeMeta, fakeAcf = {}, {}
	local function Busy(ms) local t = SysTime() + ms / 1000 while SysTime() < t do end end
	fakeMeta.PhysicsInitMultiConvex = function() Busy(3) return "phys" end
	fakeAcf.ComputeVolumetricMesh = function() Busy(4) end
	fakeAcf.Activate = function() fakeAcf.ComputeVolumetricMesh() return "act" end
	local origMulti, origVol, origAct = fakeMeta.PhysicsInitMultiConvex, fakeAcf.ComputeVolumetricMesh, fakeAcf.Activate
	local targets = { { fakeMeta, "PhysicsInitMultiConvex", "MultiConvex" }, { fakeAcf, "Activate", "Activate" },
		{ fakeAcf, "ComputeVolumetricMesh", "Volumetric" }, { fakeMeta, "PhysicsInitConvex", "Convex" } }
	local ms, ok, r = p.Profiled(targets, function() fakeMeta.PhysicsInitMultiConvex() return fakeAcf.Activate() end)
	check(ok and r == "act", "paste prof: the profiled call's result comes back")
	check(ms.MultiConvex >= 2.5 and ms.Volumetric >= 3.5 and ms.Activate >= 3.5 and ms.Convex == 0,
		"paste prof: each target's own time, a nested call counted in both (Volumetric inside Activate)")
	check(fakeMeta.PhysicsInitMultiConvex == origMulti and fakeAcf.ComputeVolumetricMesh == origVol and fakeAcf.Activate == origAct
		and fakeMeta.PhysicsInitConvex == nil, "paste prof: originals restored; a missing target is not created")
	ms, ok = p.Profiled(targets, function() error("factory failed") end)
	check(not ok and fakeAcf.Activate == origAct and fakeMeta.PhysicsInitMultiConvex == origMulti,
		"paste prof: a throwing factory still restores every original")
	for k, v in pairs(savedHook) do hook[k] = v end

	-- a generated vehicle's armour is starfall_prop; its factory refuses a nil player, so the paster gives Starfall's
	-- Superuser (no per-player limit, every mesh check still runs)
	local savedSf, superuser = SF, {}
	SF = { Superuser = superuser }
	check(p.OwnerFor("starfall_prop") == superuser and p.OwnerFor("primitive_shape") == p.OwnerStub
		and p.OwnerFor("prop_physics") == nil, "paste: starfall_prop is made as Starfall's superuser, primitives with the stand-in")
	SF = nil
	check(p.OwnerFor("starfall_prop") == nil, "paste: without Starfall, starfall_prop gets no stand-in")
	SF = savedSf
end

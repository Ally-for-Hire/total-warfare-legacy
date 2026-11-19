-- Headless test of PB's incremental paster (lua/pb/sv_paste.lua, task P1) against mocked entities.
-- Loaded by run_tests.lua: dofile(...)(Check, Root). Proves the properties that broke the P1 yield attempt (docs/PASTE.md 3b).
return function(Check, Root)
	local Log, Step = {}, 0
	local function Event(S) Log[#Log + 1] = S end

	local PhysMeta = {}
	PhysMeta.__index = PhysMeta
	function PhysMeta:EnableMotion(B) self.Motion = B end
	function PhysMeta:IsMoveable() return self.Motion ~= false end
	function PhysMeta:SetPos(P) self.Pos = P end
	function PhysMeta:SetAngles(A) self.Ang = A end

	local EntMeta = {}
	EntMeta.__index = EntMeta
	local All = {}
	local function NewEnt(Class)
		local E = setmetatable({ Class = Class, Solid = true, Phys = setmetatable({}, PhysMeta), CreatedAt = Step }, EntMeta)
		All[#All + 1] = E
		for _, Fn in pairs(hook.Hooks.OnEntityCreated or {}) do Fn(E) end
		return E
	end
	function EntMeta:GetClass() return self.Class end
	function EntMeta:GetPhysicsObjectCount() return 1 end
	function EntMeta:GetPhysicsObjectNum() return self.Phys end
	function EntMeta:GetPhysicsObject() return self.Phys end
	function EntMeta:IsSolid() return self.Solid end
	function EntMeta:SetNotSolid(B) self.Solid = not B if B then Event("notsolid " .. self.Class) end end
	function EntMeta:SetParent(P) self.Parent = P end
	function EntMeta:GetPos() return self.Pos or Vector() end
	function EntMeta:SetPos(P) self.Pos = P end
	function EntMeta:SetAngles() end
	function EntMeta:IsWorld() return false end
	function EntMeta:SetSkin() end
	function EntMeta:SetCollisionGroup() end
	function EntMeta:Spawn() end
	function EntMeta:Activate() end
	function EntMeta:Remove() self.Valid = false end

	local function Factory(Class)
		return { Args = { "Pos", "Angle", "Data" }, Func = function(_, Pos, _, Data)
			if Data.Explode then local Leak = NewEnt("leftover") error("factory blew up") end
			local E = NewEnt(Class)
			E.Pos = Pos
			if Class == "acf_controller" then
				E.PostEntityPaste = function() Event("postpaste " .. Class) end -- ACF's loop dropped the baseplate link (relink test)
				E.Link = function(Self, T) if T.Class == "acf_baseplate" then Self.Baseplate = T Event("relink") return true end return false, "no" end
			end
			Event("create " .. Class)
			return E
		end }
	end
	local Classes = { acf_baseplate = Factory("acf_baseplate"), acf_gun = Factory("acf_gun"), acf_controller = Factory("acf_controller"),
		gmod_wire_expression2 = Factory("gmod_wire_expression2"), bad_class = Factory("bad_class") }
	duplicator = {
		FindEntityClass = function(C) return Classes[C] end, EntityModifiers = {}, BoneModifiers = {},
		ConstraintType = { Weld = { Args = { "Ent1", "Ent2", "Bone1", "Bone2" }, Func = function(A, B)
			Event("weld " .. A.Class .. "-" .. B.Class)
			return { }
		end } },
		DoGeneric = function() end,
	}
	hook.Hooks = hook.Hooks or {}
	local OldAdd = hook.Add
	hook.Add = function(Name, Id, Fn) hook.Hooks[Name] = hook.Hooks[Name] or {} hook.Hooks[Name][Id] = Fn if OldAdd then OldAdd(Name, Id, Fn) end end
	hook.Remove = function(Name, Id) if hook.Hooks[Name] then hook.Hooks[Name][Id] = nil end end
	hook.Call = function(Name, _, ...) if Name == "AdvDupe_FinishPasting" then Event("finish") hook.LastFinish = ... end end
	isvector = function(V) return type(V) == "table" and V.x ~= nil end
	isangle = function(A) return type(A) == "table" and A.p ~= nil end
	LocalToWorld = function(P, A, O) return P + O, A end
	SortedPairs = pairs
	scripted_ents = { GetMember = function() return nil end }
	SafeRemoveEntity = function(E) if E then E.Valid = false end end
	util.IsValidModel = function() return true end
	ents = { Create = NewEnt }
	game.GetWorld = function() return nil end
	local function Copy(T)
		if type(T) ~= "table" then return T end
		local O = {}
		for K, V in pairs(T) do O[K] = Copy(V) end
		return setmetatable(O, getmetatable(T))
	end
	table.Copy = function(T) if T == nil then return nil end return Copy(T) end
	math.Clamp = math.Clamp or function(V, A, B) return math.max(A, math.min(B, V)) end

	dofile(Root .. "lua/pb/sv_paste.lua")
	dofile(Root .. "lua/pb/sv_paste_constraints.lua")
	local P = PB.Paste

	local function Bone(X) return { [0] = { Pos = Vector(X, 0, 0), Angle = Angle(0, 0, 0) } } end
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
	local Src = Dupe()
	local Result, Err
	P.SliceMs = -1 -- deadline already passed: every part and constraint yields
	Check(P.Start(Src, Vector(100, 0, 0), Angle(0, 0, 0), { Alive = function() return true end, Done = function(L, E) Result, Err = L, E end }), "paste: starts")
	Check(P.Start(Src, Vector(), Angle(0, 0, 0), {}) == false, "paste: one paste at a time")
	local FinalStep
	for I = 1, 50 do
		Step = I
		P.Step()
		if Result or Err then FinalStep = I break end
	end
	Check(Result ~= nil and Err == nil, "paste: incremental build finishes (" .. tostring(Err) .. ")")
	Check(Result and #Result == 4, "paste: baseplate, gun, controller, chip created; hostile entries skipped (" .. (Result and #Result or 0) .. ")")
	Check((FinalStep or 0) >= 4, "paste: spread over several ticks (" .. tostring(FinalStep) .. ")")
	local Joined = table.concat(Log, ",")
	Check(not Joined:find("notsolid", 1, true), "paste: no part is ever made non-solid (ACF disables those for 30 s)")
	local Chip, Ctrl, Gun
	for _, E in ipairs(Result or {}) do
		if E.Class == "gmod_wire_expression2" then Chip = E elseif E.Class == "acf_controller" then Ctrl = E elseif E.Class == "acf_gun" then Gun = E end
	end
	Check(Chip and Chip.CreatedAt == FinalStep, "paste: the code chip is created in the final tick")
	local function At(S) for I, L in ipairs(Log) do if L == S then return I end end return math.huge end
	Check(At("weld acf_controller-gmod_wire_expression2") > At("create gmod_wire_expression2"), "paste: chip constraint after the chip")
	Check(At("postpaste acf_controller") > At("weld acf_controller-gmod_wire_expression2") and At("finish") > At("postpaste acf_controller"),
		"paste: PostEntityPaste after every constraint, FinishPasting last")
	local Finishes = 0
	for _, L in ipairs(Log) do if L == "finish" then Finishes = Finishes + 1 end end
	Check(Finishes == 1 and hook.LastFinish and hook.LastFinish[1].CreatedEntities[3] == Ctrl, "paste: FinishPasting fires once with AD2's data shape")
	Check(Ctrl and Ctrl.Baseplate and Ctrl.Baseplate.Class == "acf_baseplate" and At("relink") > At("postpaste acf_controller"),
		"paste: a controller left without its baseplate by PostEntityPaste is relinked from the dupe's Baseplate mod")
	Check(Gun and Gun.Parent ~= nil and Gun.Parent.Class == "acf_baseplate", "paste: parenting restored")
	Check(Ctrl and Ctrl.Phys.Motion == false and Ctrl.Solid, "paste: parts end frozen and solid")
	Check(Src.Entities[1].Pos == nil and Src.Entities[1].PhysicsObjects[0].Pos.x == 0, "paste: the cached dupe is not modified")
	local Leftover = 0
	for _, E in ipairs(All) do if E.Class == "leftover" and E.Valid ~= false then Leftover = Leftover + 1 end end
	Check(Leftover == 0, "paste: a throwing factory's entities are removed")

	-- Abort: the owner dies mid-paste; every part goes.
	All, Log, Result, Err = {}, {}, nil, nil
	local Alive = true
	P.Start(Dupe(), Vector(), Angle(0, 0, 0), { Alive = function() return Alive end, Done = function(L, E) Result, Err = L, E end })
	P.Step() P.Step()
	Alive = false
	P.Step()
	local Live = 0
	for _, E in ipairs(All) do if E.Valid ~= false then Live = Live + 1 end end
	Check(Err ~= nil and Result == nil and Live == 0 and P.Active == nil, "paste: abort removes every part (" .. Live .. " left)")

	-- Synchronous run: the same build in one call.
	All, Log = {}, {}
	local List = P.Run(Dupe(), Vector(), Angle(0, 0, 0))
	Check(List and #List == 4 and table.concat(Log, ","):find("finish", 1, true), "paste: synchronous run builds the same vehicle")

	-- Per-listener FinishPasting (hook.GetTable available): whole-vehicle listeners once in the final tick with every part;
	-- per-part listeners (proper_clipping) one part per call in later slices, all before Done; a throwing one stops nothing.
	All, Log, Result, Err = {}, {}, nil, nil
	hook.GetTable = function() return hook.Hooks end
	local Whole, Per, DoneAt = {}, {}, nil
	hook.Add("AdvDupe_FinishPasting", "E2_dupefinished", function(D, N)
		local C = 0
		for _ in pairs(D[1].CreatedEntities) do C = C + 1 end
		Whole[#Whole + 1] = { Step = Step, Count = C, N = N }
	end)
	hook.Add("AdvDupe_FinishPasting", "A_thrower", function() error("listener blew up") end)
	hook.Add("AdvDupe_FinishPasting", "proper_clipping", function(D)
		local C = 0
		for _ in pairs(D[1].CreatedEntities) do C = C + 1 end
		Per[#Per + 1] = { Step = Step, Count = C }
	end)
	P.SliceMs = -1
	P.Start(Dupe(), Vector(), Angle(0, 0, 0), { Done = function(L, E) Result, Err, DoneAt = L, E, Step end })
	for I = 1, 60 do
		Step = I
		P.Step()
		if DoneAt then break end
	end
	local PerOk = #Per == 4
	for _, R in ipairs(Per) do PerOk = PerOk and R.Count == 1 and Whole[1] and R.Step > Whole[1].Step and R.Step <= DoneAt end
	Check(Result and #Whole == 1 and Whole[1].Count == 4 and Whole[1].N == 1, "paste: whole-vehicle FinishPasting listener runs once with every part")
	Check(PerOk, "paste: per-part FinishPasting listener runs once per part after the final tick, before Done (" .. #Per .. ")")
	Check(not table.concat(Log, ","):find("finish", 1, true), "paste: listeners are called one by one, not through hook.Call")
	hook.GetTable = nil
	hook.Hooks.AdvDupe_FinishPasting = nil
	P.SliceMs = 5

	-- WarmPart: one part built through the paste path and removed in the same call; the cached table is not modified.
	local Src, N0 = Dupe().Entities[2], #All
	local WOk = P.WarmPart(Src, Vector(5, 0, 0), Angle(0, 0, 0))
	local Built = All[N0 + 1]
	Check(WOk and #All == N0 + 1 and Built.Class == "acf_gun" and Built.Valid == false and Src.Pos == nil,
		"paste: WarmPart builds one part and removes it, source untouched")
	N0 = #All
	Check(P.WarmPart(Dupe().Entities[4], Vector(), Angle(0, 0, 0)) == false and #All == N0, "paste: WarmPart skips chips")
	local Bad = P.WarmPart(Dupe().Entities[7], Vector(), Angle(0, 0, 0))
	local Left = 0
	for I = N0 + 1, #All do if All[I].Valid ~= false then Left = Left + 1 end end
	Check(Bad == false and Left == 0, "paste: WarmPart with a throwing factory leaves nothing behind")
	Check(P.WarmPart(nil) == false, "paste: WarmPart rejects a non-table")
end

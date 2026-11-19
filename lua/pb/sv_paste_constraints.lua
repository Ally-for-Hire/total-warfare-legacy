-- Constraint half of PB's paster (sv_paste.lua): AdvDupe2's CreateConstraintFromTable (advdupe2 sv_clipboard.lua:526)
-- with Player == nil and DontEnable == nil. Each part is moved to its build pose, constrained, and moved back.

PB.Paste = PB.Paste or {}
local P = PB.Paste
local pairs, ipairs, pcall, IsValid = pairs, ipairs, pcall, IsValid

-- Constraints (AD2 CreateConstraintFromTable, Player == nil, DontEnable == nil) --------------------------------------

local function Reset(Ent, V, Bone, BoneIndex)
	Ent:SetPos(V.BuildDupeInfo.PosReset)
	Ent:SetAngles(V.BuildDupeInfo.AngleReset)
	if IsValid(Bone) and BoneIndex ~= 0 then
		Bone:SetPos(V.BuildDupeInfo.PosReset + V.BuildDupeInfo.PhysicsObjects[BoneIndex].Pos)
		Bone:SetAngles(V.PhysicsObjects[BoneIndex].Angle)
	end
end

local function Constrain(Job, C)
	local Factory = duplicator.ConstraintType[C.Type]
	if not Factory then return end
	local Created, Ents = Job.Created, C.Entity
	local First, FirstK, Second, SecondK
	local Args = {}
	for N, Key in ipairs(Factory.Args) do
		local Val = C[Key]
		if Key == "pl" or Key == "ply" then Val = nil end
		for I = 1, 4 do
			local CE = Ents and Ents[I]
			if CE then
				if Key == "Ent" .. I or Key == "Ent" then
					if CE.World then
						Val = game.GetWorld()
					else
						Val = Created[CE.Index]
						if not IsValid(Val) then return end -- a part that was not created: AD2 drops the constraint too
						local Phys = Val:GetPhysicsObject()
						if IsValid(Phys) then Phys:EnableMotion(false) end
						if Key == "Ent" or Key == "Ent1" then First, FirstK = Val, CE.Index else Second, SecondK = Val, CE.Index end
					end
				end
				if Key == "Bone" .. I or Key == "Bone" then Val = CE.Bone or 0 end
				if Key == "LPos" .. I then
					if CE.World and CE.LPos then
						local Other = (I == 2 or I == 4) and Ents[1] or (I == 1 and (Ents[2] or Ents[4]))
						if Other then Val = CE.LPos + Created[Other.Index]:GetPos() end
					elseif CE.LPos then
						Val = CE.LPos
					end
				end
				if Key == "Length" .. I then Val = CE.Length end
			end
			if Key == "WPos" .. I then
				Val = C[Key] + Created[(not Ents[1].World) and Ents[1].Index or Ents[4].Index]:GetPos()
			end
		end
		Args[N] = Val
	end

	local Info, Bone1, Bone1K, Bone2, Bone2K, ReFirst, ReSecond = C.BuildDupeInfo
	if type(Info) == "table" then
		if First and Second and not Second:IsWorld() and Info.EntityPos then
			local Phys = Second:GetPhysicsObject()
			if IsValid(Phys) then
				ReSecond = Phys:IsMoveable()
				Phys:EnableMotion(false)
				Second:SetPos(First:GetPos() - Info.EntityPos)
				if Info.Bone2 then
					Bone2K = Info.Bone2
					Bone2 = Second:GetPhysicsObjectNum(Bone2K)
					if IsValid(Bone2) then Bone2:EnableMotion(false) Bone2:SetPos(Second:GetPos() + Info.Bone2Pos) Bone2:SetAngles(Info.Bone2Angle) end
				end
			end
		end
		if First and not First:IsWorld() and Info.Ent1Ang then
			local Phys = First:GetPhysicsObject()
			if IsValid(Phys) then
				ReFirst = Phys:IsMoveable()
				Phys:EnableMotion(false)
				First:SetAngles(Info.Ent1Ang)
				if Info.Bone1 then
					Bone1K = Info.Bone1
					Bone1 = First:GetPhysicsObjectNum(Bone1K)
					if IsValid(Bone1) then Bone1:EnableMotion(false) Bone1:SetPos(First:GetPos() + Info.Bone1Pos) Bone1:SetAngles(Info.Bone1Angle) end
				end
			end
		end
		if Second and not Second:IsWorld() then
			if Info.Ent2Ang then Second:SetAngles(Info.Ent2Ang) elseif Info.Ent4Ang then Second:SetAngles(Info.Ent4Ang) end
		end
	end

	local Ok, Ent = pcall(Factory.Func, unpack(Args, 1, #Factory.Args))
	if not Ok or not Ent then P.Report(Job, "constraint " .. tostring(C.Type) .. ": " .. tostring(Ent)) return end
	Ent.BuildDupeInfo = table.Copy(Info)
	if First and not First:IsWorld() then
		Reset(First, Job.EntityList[FirstK], Bone1, Bone1K)
		local Phys = First:GetPhysicsObject()
		if IsValid(Phys) and ReFirst then Phys:EnableMotion(true) end
	end
	if Second and not Second:IsWorld() then
		Reset(Second, Job.EntityList[SecondK], Bone2, Bone2K)
		local Phys = Second:GetPhysicsObject()
		if IsValid(Phys) and ReSecond then Phys:EnableMotion(true) end
	end
	if Ent.length then Ent.length = C.length end -- AD2: "fix for weird bug with ropes"
	Job.Constraints[#Job.Constraints + 1] = Ent
end

function P.MakeConstraint(Job, Src)
	if type(Src) ~= "table" or type(Src.Entity) ~= "table" then return end
	local C = table.Copy(Src)
	Job.ConstraintList[#Job.ConstraintList + 1] = C
	local Ok, Err = pcall(Constrain, Job, C)
	if not Ok then P.Report(Job, "constraint " .. tostring(C.Type) .. ": " .. tostring(Err)) end
end

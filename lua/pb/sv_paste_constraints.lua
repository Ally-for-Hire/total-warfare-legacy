-- Credit: AdvDupe2 (https://github.com/wiremod/advdupe2), Copyright the AdvDupe2 authors, licensed under the Apache License, Version 2.0
-- (text: lua/pb/licenses.lua, or http://www.apache.org/licenses/LICENSE-2.0). This file is PB's code written following
-- AdvDupe2's constraint procedure, and is treated as derived from it in part; it was changed for PB as described below.
-- Constraint half of PB's paster (sv_paste.lua): AdvDupe2's CreateConstraintFromTable (advdupe2 sv_clipboard.lua:526)
-- with Player == nil and DontEnable == nil. Each part is moved to its build pose, constrained, and moved back.

PB.Paste = PB.Paste or {}
local P = PB.Paste
local pairs, ipairs, pcall, IsValid = pairs, ipairs, pcall, IsValid

-- Constraints (AD2 CreateConstraintFromTable, Player == nil, DontEnable == nil) --------------------------------------

local function Reset(ent, saved, bone, boneIndex)
	ent:SetPos(saved.BuildDupeInfo.PosReset)
	ent:SetAngles(saved.BuildDupeInfo.AngleReset)
	if IsValid(bone) and boneIndex ~= 0 then
		bone:SetPos(saved.BuildDupeInfo.PosReset + saved.BuildDupeInfo.PhysicsObjects[boneIndex].Pos)
		bone:SetAngles(saved.PhysicsObjects[boneIndex].Angle)
	end
end

local function Constrain(job, con)
	local factory = duplicator.ConstraintType[con.Type]
	if not factory then return end
	local created, entList = job.Created, con.Entity
	local first, firstIndex, second, secondIndex
	local args = {}
	for n, key in ipairs(factory.Args) do
		local val = con[key]
		if key == "pl" or key == "ply" then val = nil end
		for i = 1, 4 do
			local entry = entList and entList[i]
			if entry then
				if key == "Ent" .. i or key == "Ent" then
					if entry.World then
						val = game.GetWorld()
					else
						val = created[entry.Index]
						if not IsValid(val) then return end -- a part that was not created: AD2 drops the constraint too
						local phys = val:GetPhysicsObject()
						if IsValid(phys) then phys:EnableMotion(false) end
						if key == "Ent" or key == "Ent1" then first, firstIndex = val, entry.Index else second, secondIndex = val, entry.Index end
					end
				end
				if key == "Bone" .. i or key == "Bone" then val = entry.Bone or 0 end
				if key == "LPos" .. i then
					if entry.World and entry.LPos then
						local other = (i == 2 or i == 4) and entList[1] or (i == 1 and (entList[2] or entList[4]))
						if other then val = entry.LPos + created[other.Index]:GetPos() end
					elseif entry.LPos then
						val = entry.LPos
					end
				end
				if key == "Length" .. i then val = entry.Length end
			end
			if key == "WPos" .. i then
				val = con[key] + created[(not entList[1].World) and entList[1].Index or entList[4].Index]:GetPos()
			end
		end
		args[n] = val
	end

	local info, bone1, bone1Index, bone2, bone2Index, wasMoveableFirst, wasMoveableSecond = con.BuildDupeInfo
	if type(info) == "table" then
		if first and second and not second:IsWorld() and info.EntityPos then
			local phys = second:GetPhysicsObject()
			if IsValid(phys) then
				wasMoveableSecond = phys:IsMoveable()
				phys:EnableMotion(false)
				second:SetPos(first:GetPos() - info.EntityPos)
				if info.Bone2 then
					bone2Index = info.Bone2
					bone2 = second:GetPhysicsObjectNum(bone2Index)
					if IsValid(bone2) then bone2:EnableMotion(false) bone2:SetPos(second:GetPos() + info.Bone2Pos) bone2:SetAngles(info.Bone2Angle) end
				end
			end
		end
		if first and not first:IsWorld() and info.Ent1Ang then
			local phys = first:GetPhysicsObject()
			if IsValid(phys) then
				wasMoveableFirst = phys:IsMoveable()
				phys:EnableMotion(false)
				first:SetAngles(info.Ent1Ang)
				if info.Bone1 then
					bone1Index = info.Bone1
					bone1 = first:GetPhysicsObjectNum(bone1Index)
					if IsValid(bone1) then bone1:EnableMotion(false) bone1:SetPos(first:GetPos() + info.Bone1Pos) bone1:SetAngles(info.Bone1Angle) end
				end
			end
		end
		if second and not second:IsWorld() then
			if info.Ent2Ang then second:SetAngles(info.Ent2Ang) elseif info.Ent4Ang then second:SetAngles(info.Ent4Ang) end
		end
	end

	local ok, ent = pcall(factory.Func, unpack(args, 1, #factory.Args))
	if not ok or not ent then P.Report(job, "constraint " .. tostring(con.Type) .. ": " .. tostring(ent)) return end
	ent.BuildDupeInfo = table.Copy(info)
	if first and not first:IsWorld() then
		Reset(first, job.EntityList[firstIndex], bone1, bone1Index)
		local phys = first:GetPhysicsObject()
		if IsValid(phys) and wasMoveableFirst then phys:EnableMotion(true) end
	end
	if second and not second:IsWorld() then
		Reset(second, job.EntityList[secondIndex], bone2, bone2Index)
		local phys = second:GetPhysicsObject()
		if IsValid(phys) and wasMoveableSecond then phys:EnableMotion(true) end
	end
	if ent.length then ent.length = con.length end -- AD2: "fix for weird bug with ropes"
	job.Constraints[#job.Constraints + 1] = ent
end

function P.MakeConstraint(job, src)
	if type(src) ~= "table" or type(src.Entity) ~= "table" then return end
	local con = table.Copy(src)
	job.ConstraintList[#job.ConstraintList + 1] = con
	local ok, err = pcall(Constrain, job, con)
	if not ok then P.Report(job, "constraint " .. tostring(con.Type) .. ": " .. tostring(err)) end
end

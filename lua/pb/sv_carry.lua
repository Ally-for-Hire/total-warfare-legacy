-- One way PB holds a vehicle still or moves it by hand (sleep, the unseen ghost and rescue, fake drive). Only free parts
-- (no parent) are touched: parented parts follow their parent. End hands back only the parts Begin found moving, so a
-- part the builder froze stays frozen.

PB.Carry = PB.Carry or {}
local Carry = PB.Carry

local function FreePhys(ent)
	if not IsValid(ent) or IsValid(ent:GetParent()) then return nil end
	local phys = ent:GetPhysicsObject()
	return IsValid(phys) and phys or nil
end

--- Freezes the free parts of Ents; returns one record { E = part, Moved = it was moving } per free part (callers may
--- add their own fields, such as offsets).
function Carry.Begin(ents)
	local records = {}
	for _, ent in ipairs(ents) do
		if IsValid(ent) and not IsValid(ent:GetParent()) then
			local phys = ent:GetPhysicsObject()
			local moved = IsValid(phys) and phys:IsMotionEnabled()
			if moved then phys:EnableMotion(false) end
			records[#records + 1] = { E = ent, Moved = moved }
		end
	end
	return records
end

--- Hands a Begin set back to physics, woken, at velocity Vel when given.
function Carry.End(records, vel)
	if not records then return end
	for _, record in ipairs(records) do
		local phys = record.Moved and FreePhys(record.E)
		if phys then
			phys:EnableMotion(true)
			phys:Wake()
			if vel then phys:SetVelocity(vel) end
		end
	end
end

--- Unfreezes and wakes every free part of Ents (a pasted vehicle starts frozen).
function Carry.Free(ents)
	for _, ent in ipairs(ents) do
		local phys = FreePhys(ent)
		if phys then phys:EnableMotion(true) phys:Wake() end
	end
end

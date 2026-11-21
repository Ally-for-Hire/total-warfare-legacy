-- One way PB holds a vehicle still or moves it by hand (sleep, the unseen ghost and rescue, fake drive). Only free parts
-- (no parent) are touched: parented parts follow their parent. End hands back only the parts Begin found moving, so a
-- part the builder froze stays frozen.

PB.Carry = PB.Carry or {}
local Carry = PB.Carry

local function FreePhys(e)
	if not IsValid(e) or IsValid(e:GetParent()) then return nil end
	local phys = e:GetPhysicsObject()
	return IsValid(phys) and phys or nil
end

--- Freezes the free parts of Ents; returns one record { E = part, Moved = it was moving } per free part (callers may
--- add their own fields, such as offsets).
function Carry.Begin(ents)
	local set = {}
	for _, e in ipairs(ents) do
		if IsValid(e) and not IsValid(e:GetParent()) then
			local phys = e:GetPhysicsObject()
			local moved = IsValid(phys) and phys:IsMotionEnabled()
			if moved then phys:EnableMotion(false) end
			set[#set + 1] = { E = e, Moved = moved }
		end
	end
	return set
end

--- Hands a Begin set back to physics, woken, at velocity Vel when given.
function Carry.End(set, vel)
	if not set then return end
	for _, r in ipairs(set) do
		local phys = r.Moved and FreePhys(r.E)
		if phys then
			phys:EnableMotion(true)
			phys:Wake()
			if vel then phys:SetVelocity(vel) end
		end
	end
end

--- Unfreezes and wakes every free part of Ents (a pasted vehicle starts frozen).
function Carry.Free(ents)
	for _, e in ipairs(ents) do
		local phys = FreePhys(e)
		if phys then phys:EnableMotion(true) phys:Wake() end
	end
end

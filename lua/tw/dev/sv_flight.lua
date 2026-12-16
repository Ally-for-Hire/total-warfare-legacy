-- Flight recorder (dev only): any body moving faster than FAST u/s, or sitting at a NaN position, is written to
-- data/tw_live/runaway.json (the last LAST rows, flushed at once) so a vphysics crash leaves the body that was loose
-- just before it. A soldier clamped at 114 000 u/s means something shoved him: this names it.
local FAST, EVERY, LAST, AGAIN = 3000, 0.25, 16, 5
local Rows, Logged = {}, setmetatable({}, { __mode = "k" }) -- weak: a removed body does not stay listed

local function Describe(ent, now, speed, pos)
	local parent = ent:GetParent()
	return { T = math.floor(now), Class = ent:GetClass(), Model = ent:GetModel() or "", Speed = math.floor(speed),
		X = math.floor(pos.x), Y = math.floor(pos.y), Z = math.floor(pos.z), Parent = IsValid(parent) and parent:GetClass() or nil,
		Rider = ent.TW_Ride and true or nil, Ragdoll = ent:IsRagdoll() or nil, Id = ent:EntIndex() }
end

timer.Create("TW_Flight", EVERY, 0, function()
	local now, changed = CurTime(), false
	for _, ent in ipairs(ents.GetAll()) do
		if IsValid(ent) and not ent:IsPlayer() and ent:GetMoveType() ~= MOVETYPE_NONE then
			local pos, vel = ent:GetPos(), ent:GetVelocity()
			local speed = vel:Length()
			local nan = pos.x ~= pos.x or pos.y ~= pos.y or pos.z ~= pos.z or speed ~= speed
			if (nan or speed > FAST) and now - (Logged[ent] or -AGAIN) >= AGAIN then
				Logged[ent] = now
				Rows[#Rows + 1] = Describe(ent, now, nan and -1 or speed, nan and vector_origin or pos)
				if #Rows > LAST then table.remove(Rows, 1) end
				changed = true
			end
		end
	end
	if changed then file.Write("tw_live/runaway.json", util.TableToJSON(Rows, true)) end
end)

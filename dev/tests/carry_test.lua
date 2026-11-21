-- One way PB holds a vehicle still or moves it by hand (review P1-2, owner STATE 153): sleep, the unseen ghost and
-- rescue, and fake drive freeze the free parts together and hand them back together. Only parts that were moving are
-- handed back: fake drive used to unfreeze every part, waking ones the builder had frozen on purpose.
return function(check, root)
	dofile(root .. "lua/pb/sv_carry.lua")
	local carry = PB.Carry
	local function Part(moving, parent)
		local phys = { On = moving }
		phys.IsValid = function() return true end
		phys.IsMotionEnabled = function() return phys.On end
		phys.EnableMotion = function(_, on) phys.On = on end
		phys.Wake = function() phys.Woke = true end
		phys.SetVelocity = function(_, v) phys.Vel = v end
		local e = { Phys = phys }
		e.IsValid = function() return true end
		e.GetParent = function() return parent or NULL end
		e.GetPhysicsObject = function() return phys end
		return e
	end
	local moving, pinned = Part(true), Part(false)
	local child = Part(true, moving)
	local set = carry.Begin({ moving, pinned, child })
	check(#set == 2 and set[1].E == moving and set[2].E == pinned, "carry: begin records every free part (" .. #set .. ")")
	check(not moving.Phys.On and not pinned.Phys.On and child.Phys.On, "carry: and freezes them; parented parts follow their parent")
	local vel = Vector(10, 0, 0)
	carry.End(set, vel)
	check(moving.Phys.On and moving.Phys.Woke and moving.Phys.Vel == vel, "carry: end hands moving parts back to physics at the given speed")
	check(not pinned.Phys.On, "carry: a part the builder froze stays frozen")
	pinned.Phys.On = false
	carry.Free({ moving, pinned, child })
	check(pinned.Phys.On and pinned.Phys.Woke, "carry: free wakes every free part (a pasted vehicle starts frozen)")
	carry.End(nil) carry.Begin({})
	check(true, "carry: an empty set is a no-op")
	for _, f in ipairs({ "lua/pb/sv_unit.lua", "lua/pb/sv_unit_spawn.lua", "lua/pb/sv_unit_dormancy.lua", "lua/pb/sv_unit_stall.lua", "lua/pb/sv_fakedrive.lua" }) do
		local src = io.open(root .. f):read("*a")
		local _, n = src:gsub("EnableMotion%(", "")
		check(n == 0, "carry: no hand-written freeze loops left in " .. f .. " (" .. n .. ")")
	end
end

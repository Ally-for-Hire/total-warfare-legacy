-- Physgun drop (sv_infantry_board.lua Inf.Settle, the PhysgunDrop hook in sv_factions.lua): a soldier let go of stands
-- upright on his own yaw, and a rider goes back to his seat facing the way he boarded.
return function(check, root)
	local inf = TW.Infantry
	local function Body(pos, ang)
		local body = { Pos = pos, Ang = ang, LPos = pos, LAng = ang }
		function body:GetAngles() return self.Ang end
		function body:SetAngles(a) self.Ang = a end
		function body:SetLocalPos(p) self.LPos = p end
		function body:SetLocalAngles(a) self.LAng = a end
		return body
	end
	local walker = Body(Vector(0, 0, 0), Angle(70, 135, -40))
	inf.Settle(walker)
	check(walker.Ang.p == 0 and walker.Ang.r == 0 and walker.Ang.y == 135, "settle: a soldier dropped tilted stands upright on his yaw")
	local rider = Body(Vector(500, 0, 0), Angle(30, 10, 60))
	rider.TW_Ride, rider.TW_RideAt, rider.TW_RideYaw = {}, Vector(20, -10, 64), 90
	inf.Settle(rider)
	check(rider.LPos.x == 20 and rider.LPos.z == 64 and rider.LAng.y == 90 and rider.LAng.p == 0 and rider.LAng.r == 0,
		"settle: a rider dropped anywhere goes back to his seat, facing as he boarded")
	local src = io.open(root .. "lua/tw/sv_factions.lua"):read("*a")
	check(src:find('hook.Add("PhysgunDrop", "TW_Settle"', 1, true) ~= nil, "settle: the physgun drop hook calls it")
end

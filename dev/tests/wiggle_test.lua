-- Vehicle wiggle (sv_unit.lua drive commands). A turn held for a minimum dwell even when steering wanted to let go made
-- the smallest correction a 0.3 s pivot (about 12 degrees at 40 deg/s), more than twice the 5 degree deadband: every
-- correction overshot past it and the hull swung left and right. Releasing is immediate; only starting is held.
return function(check)
	local units = TW.Units
	local dwell = units.Dwell
	check(dwell(1, 10, 0, 10.1, 0.3) == 0, "wiggle: a turn is released at once when steering lets go")
	check(dwell(0, 10, 1, 10.1, 0.3) == 0 and dwell(0, 10, 1, 10.4, 0.3) == 1, "wiggle: a new turn starts only after the dwell")
	check(dwell(1, 10, -1, 10.1, 0.3) == 0, "wiggle: reversing the turn goes straight first, never left-to-right in one step")
	check(dwell(1, 10, 1, 10.1, 0.3) == 1, "wiggle: an unchanged command stays")

	-- A tracked hull pivoting at 40 deg/s, 8 degrees off its heading, driven 15 times a second for 10 s through the same
	-- Steer and Dwell the drive uses: it lines up and holds, without swinging back and forth.
	local u = { YawRate = 0 }
	local err, cmd, cmdT, flips, last = 8, 0, -99, 0, 0
	local dt = 1 / 15
	for i = 1, 150 do
		local now = i * dt
		local a, d = units.Steer(u, err, 5)
		local want = a and 1 or (d and -1 or 0)
		local nextCmd = dwell(cmd, cmdT, want, now, 0.3)
		if nextCmd ~= cmd then cmd, cmdT = nextCmd, now end
		if cmd ~= 0 then
			if last ~= 0 and cmd ~= last then flips = flips + 1 end
			last = cmd
		end
		u.YawRate = cmd * 40
		err = err - u.YawRate * dt
	end
	check(flips <= 1 and math.abs(err) < 8, "wiggle: a small heading error is corrected without a left-right limit cycle (" .. flips .. " reversals, ends " .. string.format("%.1f", err) .. " deg off)")
end

-- TW's seated ACF crew count as ACF's tracked occupants (lua/tw/sv_acf_occupant.lua).
return function(check, root)
	TW = TW or {}
	local savedIsValid = IsValid
	IsValid = function(e) return type(e) == "table" and e.Valid ~= false end
	local occ = dofile(root .. "lua/tw/sv_acf_occupant.lua")
	local function Crew(alive) return { Valid = true, IsAlive = alive, GetClass = function() return "acf_crew" end } end
	local a, b, dead = Crew(true), Crew(true), Crew(false)
	local con = { entsbyclass = { acf_crew = { [a] = true, [b] = true, [dead] = true } }, ACF_TrackPlayers = {} }

	check(occ.Ensure(con) == 2, "occupant: two living crew are registered, the dead one is not")
	check(con.ACF_TrackPlayers[a] and con.ACF_TrackPlayers[b] and not con.ACF_TrackPlayers[dead], "occupant: the living crew are in ACF's tracked table")
	check(a.GetVehicle and a:GetVehicle() == a, "occupant: a split can ask a crew member for its vehicle")
	local iterated = 0
	for entry in pairs(con.ACF_TrackPlayers) do if IsValid(entry) then iterated = iterated + 1 end end
	check(iterated == 2, "occupant: ACF's valid-entry iteration finds the crew, so its lethal check passes")

	local player = { Valid = true, IsPlayer = function() return true end }
	con.ACF_TrackPlayers[player] = true
	b.IsAlive = false
	occ.Ensure(con)
	check(con.ACF_TrackPlayers[a] and not con.ACF_TrackPlayers[b], "occupant: a crew member who died stops being an occupant")
	check(con.ACF_TrackPlayers[player], "occupant: a real player in the table is never touched")
	check(occ.Ensure({}) == 0 and occ.Ensure(nil) == 0, "occupant: a contraption with no crew or no table is handled")

	occ.Release(con)
	check(not con.ACF_TrackPlayers[a] and con.ACF_TrackPlayers[player], "occupant: Release removes TW's crew and leaves real players")
	IsValid = savedIsValid
end

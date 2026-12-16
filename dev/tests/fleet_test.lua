-- Fleet mix: heavy types take a small share of a side,
-- less for raiders and on soft ground, no type takes over, and a design repeats only after its siblings are fielded.
return function(check, root)
	dofile(root .. "lua/tw/sv_quota.lua")
	local q = TW.Quota
	check(q.Fleet and q.GroundMult, "fleet: TW.Quota holds the fleet mix")
	if not (q.Fleet and q.GroundMult) then return end
	local roster = {}
	for _, kind in ipairs({ { "tank", "MBT" }, { "ifv", "IFV" }, { "apc", "Transport" } }) do
		for mark = 1, 3 do roster[#roster + 1] = { ID = kind[1] .. mark, Type = kind[2] } end
	end
	local function Role(entry) return entry.Type end
	local raider = { MBT = 0.5, IFV = 1, Transport = 1.2 }
	local function Mix(role) return raider[role] or 1 end
	-- Always buying the first offered design is the worst buyer: the options alone must keep the fleet mixed.
	local function Grow(size, mix, soft, list)
		local fleet, roles, ids = {}, {}, {}
		for _ = 1, size do
			local entry = q.Fleet(list or roster, fleet, Role, mix, soft)[1]
			fleet[#fleet + 1] = entry
			roles[entry.Type], ids[entry.ID] = (roles[entry.Type] or 0) + 1, (ids[entry.ID] or 0) + 1
		end
		return roles, ids
	end
	local roles, ids = Grow(6, Mix, 1)
	local most = 0
	for _, count in pairs(ids) do most = math.max(most, count) end
	check((roles.MBT or 0) <= 1, "fleet: raiders on a marsh field at most one tank in six (got " .. tostring(roles.MBT) .. ")")
	check(most == 1, "fleet: six vehicles are six different designs while nine exist (one design fielded " .. most .. " times)")
	check((roles.IFV or 0) <= 3 and (roles.Transport or 0) <= 3, "fleet: no type is more than half of a side")
	local dry = Grow(6, function() return 1 end, 0)
	check((dry.MBT or 0) == 2, "fleet: a standard side on dry ground still fields tanks, a third of its fleet (got " .. tostring(dry.MBT) .. ")")
	local only = Grow(3, Mix, 1, { roster[1], roster[2] })
	check(only.MBT == 3, "fleet: a roster of tanks only still fields them")
	check(q.GroundMult("MBT", 1) < 1 and q.GroundMult("IFV", 1) > 1 and q.GroundMult("MBT", 0) == 1, "fleet: soft ground favours light vehicles")
	-- Upkeep eats income, so saving up counts only what is left of it.
	check(q.FirstReserve(0, 4, { 90, 22, 47 }) == 22 and q.FirstReserve(1, 4, { 22 }) == 0 and q.FirstReserve(0, 0, { 22 }) == 0 and q.FirstReserve(0, 4, {}) == 0,
		"fleet: a side with no vehicle holds its cheapest one's price; with one, or no vehicle slot, nothing")
	check(q.Held({ TWState = { VehicleReserve = 22 } }) == 22 and q.Held({ TWState = {} }) == 0 and q.Held({}) == 0, "fleet: what a base holds back")
	check(q.SaveFor and q.SaveFor(150, 60, 0.5, 0), "fleet: saves for a vehicle its income reaches within four minutes (150 points at 30 a minute: 3 min)")
	check(q.SaveFor and not q.SaveFor(150, 60, 0.5, 0.5), "fleet: never saves while upkeep eats the whole income")
	check(q.SaveFor and not q.SaveFor(400, 60, 0.5, 0), "fleet: does not save for one over ten minutes away")
end

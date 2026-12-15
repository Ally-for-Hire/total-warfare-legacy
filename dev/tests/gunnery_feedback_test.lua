-- A vehicle reads how its gunnery is going: shots that do not land re-lay the gun and then give the target up for a
-- while (Unit:ScoreShots), and a main gun with spent crates counts as out of ammo so the vehicle pulls back to resupply
-- (Unit:OutOfAmmo reads the crates through the link accessor, not a field of the gun).
return function(check)
	local units = TW.Units
	local valid = function() return true end

	-- Miss feedback.
	local function Gunner()
		local unit = setmetatable({ AimOffset = Vector(5, 5, 5), AimOffsetTarget = Vector(5, 5, 5), NextAimRoll = 99 }, { __index = units.Meta })
		unit.Target = { Unit = {}, Visible = true }
		return unit
	end
	local judge, reset, drop = units.SHOT_JUDGE, units.MISS_RESET, units.MISS_DROP
	local now = 100
	local function Shot(unit, lands)
		unit:ScoreShots(now, unit.Target, true) -- the gun fires
		if lands then units.NoteLanded(unit, now + 0.5) end
		now = now + judge + 0.1
		unit:ScoreShots(now, unit.Target, false) -- the shot is judged
	end

	local unit = Gunner()
	for _ = 1, reset - 1 do Shot(unit, false) end
	check(unit.Misses == reset - 1 and (unit.RelayUntil or 0) == 0, "miss feedback: fewer misses than the limit change nothing")
	Shot(unit, false)
	check(unit.NextAimRoll == 0 and unit.AimOffset.x == 0 and unit.AimOffsetTarget.z == 0, "miss feedback: repeated misses reset the dispersion and roll again")
	check(unit.RelayUntil > now, "miss feedback: the crew lays the gun again before the next shot")
	check(unit.Target ~= nil, "miss feedback: the first limit keeps the target")
	for _ = reset + 1, drop do Shot(unit, false) end
	check(unit.Target == nil, "miss feedback: misses that keep coming give the target up")
	local cand = { Unit = unit.MissSkip and next(unit.MissSkip) }
	check(cand.Unit ~= nil, "miss feedback: the given-up target is remembered")

	local hit = Gunner()
	for _ = 1, reset - 1 do Shot(hit, false) end
	Shot(hit, true)
	check(hit.Misses == 0, "miss feedback: a shot that lands clears the count")

	local soft = Gunner()
	soft.Target = { Npc = {}, Visible = true }
	for _ = 1, drop + 1 do Shot(soft, false) end
	check(soft.Target ~= nil and (soft.Misses or 0) == 0, "miss feedback: only vehicle and contraption targets are judged (a soldier's damage is not seen)")

	local first = Gunner()
	local oldTarget = first.Target
	for _ = 1, reset - 1 do Shot(first, false) end
	first.Target = { Unit = {}, Visible = true }
	first:ScoreShots(now, first.Target, false)
	check(first.Misses == 0 and oldTarget ~= first.Target, "miss feedback: a new target starts with a clean count")

	-- Ammo awareness.
	local function Crate(amount) return { IsValid = valid, Amount = amount } end
	local function Armed(crates, state)
		local gun = { IsValid = valid, State = state or "Empty", ACF_LiveData = { Crates = crates } }
		return setmetatable({ Gun1 = gun }, { __index = units.Meta })
	end
	local spent, stocked, mixed = Crate(0), Crate(40), Crate(units.AMMO_RESERVE)
	check(Armed({ [spent] = true }):OutOfAmmo(), "ammo: spent crates mean out of ammo")
	check(Armed({ [mixed] = true, [spent] = true }):OutOfAmmo(), "ammo: a round or two at most is a spent main gun")
	check(not Armed({ [spent] = true, [stocked] = true }):OutOfAmmo(), "ammo: one stocked crate keeps the gun in the fight")
	check(not Armed({ [spent] = true }, "Loaded"):OutOfAmmo(), "ammo: a loaded chamber is still a shot")
	check(not Armed({ [{ IsValid = valid }] = true }):OutOfAmmo(), "ammo: a crate that reports no count is never read as empty")
	check(not Armed(nil):OutOfAmmo(), "ammo: a gun with no link data is not guessed empty")
	check(Armed({}):OutOfAmmo(), "ammo: a gun with no crates linked cannot fire again")
	check(not Armed({ spent, stocked }):OutOfAmmo() and Armed({ spent, mixed }):OutOfAmmo(),
		"ammo: a crate list held as values (the other link format) is read the same")
end

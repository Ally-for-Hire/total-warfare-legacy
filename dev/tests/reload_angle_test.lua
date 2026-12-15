-- An autoloader on the turret does not elevate with its gun, so ACF loads it only with the gun near level (acf_autoloader
-- GetReloadEffAuto). ACF's All-In-One lays the gun at its ReloadAngle while reloading (0 = off): TW sets it for such a gun only.
return function(check, root)
	local meta = TW.Units and TW.Units.Meta
	check(meta ~= nil and meta.RefreshWeapons ~= nil, "reload angle: the unit's weapon refresh is loaded")
	if not meta or not meta.RefreshWeapons then return end
	-- the controller's reload angle after TW reads the weapons of a vehicle whose main gun is `gun`
	local function After(gun, angle)
		local controller = {
			GetGun1 = function() return gun end, GetGun2 = function() return NULL end, GetGun3 = function() return NULL end,
			GetReloadAngle = function() return angle end, SetReloadAngle = function(_, value) angle = value end,
		}
		meta.RefreshWeapons({ Ctrl = controller })
		return angle
	end
	local loading = After({ Autoloader = {} }, 0)
	check(loading ~= 0 and math.abs(loading) < 0.1, "reload angle: an autoloaded gun is brought level to load (" .. loading .. ")")
	check(After({}, 0) == 0, "reload angle: a hand loaded gun stays on its target while it loads")
	check(After({ Autoloader = {} }, 5) == 5, "reload angle: an angle the vehicle already has is kept")

	-- held level to load, over a target below it, the gun is not at its depression limit: the vehicle must not back off
	local forward = function() return { x = 1, y = 0, z = 0 } end
	local function Why(gun)
		local _, why = meta.DepressionCheck({ Gun1 = gun }, 0, { x = 1000, y = 0, z = -200 }, { x = 0, y = 0, z = 0 })
		return why
	end
	local why = Why({ Autoloader = {}, State = "Loading", GetForward = forward })
	check(why == "loading", "reload angle: a gun held level to load is not read as at its depression limit (" .. tostring(why) .. ")")
	why = Why({ Autoloader = {}, State = "Loaded", GetForward = forward })
	check(why == "dipping", "reload angle: a loaded gun is still checked (" .. tostring(why) .. ")")
end

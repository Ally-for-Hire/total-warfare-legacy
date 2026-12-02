-- Keep loaded (sv_unit_sense.lua Unit:KeepLoaded): ACF reloads an empty gun only when fired or told to, so every second
-- each Empty gun is told to load; a Loaded or Loading gun is never touched (Reload would unload a loaded one).
return function(check)
	local units = TW.Units
	local function Gun(state)
		local gun = { State = state, Told = 0 }
		function gun:IsValid() return true end
		function gun:TriggerInput(name, value) if name == "Reload" and value == 1 then self.Told = self.Told + 1 end end
		return gun
	end
	local empty, loaded, loading = Gun("Empty"), Gun("Loaded"), Gun("Loading")
	local unit = setmetatable({ Gun1 = empty, Gun2 = loaded }, { __index = units.Meta })
	unit:KeepLoaded(10)
	check(empty.Told == 1 and loaded.Told == 0, "keep loaded: an empty gun is told to load, a loaded one is left alone")
	unit:KeepLoaded(10.5)
	check(empty.Told == 1, "keep loaded: at most once a second")
	unit.Gun2 = loading
	unit:KeepLoaded(11.1)
	check(empty.Told == 2 and loading.Told == 0, "keep loaded: a gun already loading is left alone")
end

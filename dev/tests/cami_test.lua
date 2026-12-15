-- H51: TW.CanEdit and TW.Allowed ask CAMI with a callback. ULib's CAMI handler always calls the callback, so a nil one
-- threw ("cami_ulib.lua:23: attempt to call local 'callback'") and every TW command failed with ULib installed. A
-- provider that answers later (never calls back during the check) leaves the rank check (IsAdmin) to decide.
return function(check, root)
	local savedTW, savedCreate, savedCAMI, savedGame, savedIsValid = TW, CreateConVar, CAMI, game, IsValid
	CreateConVar = function(_, def)
		local v = tonumber(def) or 0
		return { GetFloat = function() return v end, GetInt = function() return v end, GetBool = function() return v ~= 0 end, GetString = function() return tostring(def) end }
	end
	TW = {}
	game = { SinglePlayer = function() return false end }
	IsValid = function(x) return x ~= nil end
	CAMI = nil
	dofile(root .. "lua/tw/sh_config.lua")
	local function Player(admin) return { IsAdmin = function() return admin end, IsSuperAdmin = function() return admin end, IsListenServerHost = function() return false end } end
	local function Ulib(grant) -- ULib's handler: calls the callback with its verdict, nothing returned
		return { PlayerHasAccess = function(_, _, callback) callback(grant, "ulib") end }
	end
	local function Ask(fn)
		local ok, result = pcall(fn)
		if not ok then return "error: " .. tostring(result) end
		return result
	end

	CAMI = Ulib(true)
	check(Ask(function() return TW.CanEdit(Player(false)) end) == true, "H51: CanEdit takes ULib's grant (callback called, no error)")
	check(Ask(function() return TW.Allowed(Player(false), "destructive") end) == true, "H51: Allowed(destructive) takes ULib's grant")
	CAMI = Ulib(false)
	check(Ask(function() return TW.CanEdit(Player(true)) end) == false, "H51: CanEdit takes ULib's refusal")
	check(Ask(function() return TW.Allowed(Player(true), "debug") end) == false, "H51: Allowed(debug) takes ULib's refusal")
	CAMI = { PlayerHasAccess = function() end } -- answers later: the rank decides now
	check(Ask(function() return TW.CanEdit(Player(true)) end) == true and Ask(function() return TW.CanEdit(Player(false)) end) == false, "H51: no CAMI answer during the check falls back to IsAdmin")

	TW, CreateConVar, CAMI, game, IsValid = savedTW, savedCreate, savedCAMI, savedGame, savedIsValid
end

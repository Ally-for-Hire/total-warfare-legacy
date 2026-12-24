-- Saving the loader in a live game runs it again. GMod already re-runs each saved file, so the second run includes only
-- files not loaded yet: running all of them again rebuilt the vehicle library and froze the game each time.
return function(check, root)
	local saved = { include, AddCSLuaFile, CreateConVar, file, SERVER, CLIENT, TW, FCVAR_ARCHIVE, SysTime, print }
	local ran = {}
	include = function(path) ran[#ran + 1] = path end
	local sent = 0
	AddCSLuaFile = function() sent = sent + 1 end
	CreateConVar = function() return { GetBool = function() return false end } end
	file = { Exists = function() return false end }
	SERVER, CLIENT, TW, SysTime = true, false, nil, os.clock
	local said = print
	print = function() end
	local chunk = assert(loadfile(root .. "lua/autorun/tw_total_warfare.lua"))
	local function Run() ran = {} chunk() return #ran end
	local first = Run()
	local sentFirst = sent
	local again = Run()
	local resent = sent - sentFirst
	TW.Loaded = TW.Loaded or {}
	TW.Loaded["tw/sv_tick.lua"] = nil
	local one, which = Run(), ran[1]
	TW = { CV = {} } -- a game loaded before the lists were kept
	sent = 0
	local old = Run()
	local oldSent = sent
	print = said
	include, AddCSLuaFile, CreateConVar, file, SERVER, CLIENT, TW, FCVAR_ARCHIVE, SysTime, print = unpack(saved, 1, 10)
	check(first > 100, "loader: a map start includes every server file (" .. first .. ")")
	check(again == 0, "loader: a re-run includes nothing already loaded (" .. again .. ")")
	check(one == 1 and which == "tw/sv_tick.lua", "loader: a re-run includes just the new file (" .. one .. ")")
	check(old == 0 and oldSent == 0, "loader: a game already running is not reloaded or re-sent whole (" .. old .. ", " .. oldSent .. ")")
	check(sentFirst > 30 and resent == 0, "loader: client files are sent once, not on every re-run (" .. sentFirst .. ", " .. resent .. ")")
end

-- A sound played from the server and missing from sv_sound_warm.lua's list is opened from disk mid-war (seconds-long
-- freezes on a test server). Reads the shipped sources that play sounds.
return function(check, root)
	local saved = TW.SOUNDS
	dofile(root .. "lua/tw/sv_sound_warm.lua")
	local listed = {}
	for _, name in ipairs(TW.SOUNDS) do listed[name] = true end
	local missing = {}
	for _, path in ipairs({ "lua/entities/tw_soldier.lua", "lua/tw/sh_arch.lua", "lua/tw/sv_contact.lua", "lua/tw/sv_drama.lua", "lua/tw/sv_emplace.lua", "lua/tw/sv_infantry_cover.lua", "lua/tw/sv_infantry_missile.lua", "lua/tw/sv_infantry_occupy.lua", "lua/tw/sv_stage_pieces.lua", "lua/tw/sv_strike.lua", "lua/tw/sv_technicals.lua" }) do
		local f = assert(io.open(root .. path, "rb"))
		for name in f:read("*a"):gmatch('"([%w_/]+[%./][%w_]+[%w_%./]*)"') do
			local script = name:match("^Weapon_[%w_]*%.[%a_]+$") or name:match("^NPC_[%w_]*%.[%a_]+$")
			local wave = name:match("^weapons/.+%.wav$") or name:match("^ambient/.+%.wav$") or name:match("^npc/.+%.wav$")
			if (script or wave) and not listed[name] then missing[#missing + 1] = path .. " " .. name end
		end
		f:close()
	end
	check(#TW.SOUNDS > 20 and #missing == 0, "sound warm-up lists every sound played: " .. table.concat(missing, ", "))
	-- A script name is played by one of its wave files, with the script's own numbers.
	local savedSound, savedTable = sound, istable
	istable = function(v) return type(v) == "table" end
	sound = { GetProperties = function(name) if name == "Test.Shot" then return { sound = "a.wav", level = 90, pitch = 100, volume = 0.5, channel = 1 } end end }
	local played = {}
	local ent = { EmitSound = function(_, ...) played[#played + 1] = { ... } end }
	TW.Emit(ent, "Test.Shot", 80)
	TW.Emit(ent, "Unknown.Shot", 75)
	TW.Emit(ent, "npc/x.wav")
	check(played[1][1] == "a.wav" and played[1][2] == 80 and played[1][3] == 100 and played[1][4] == 0.5 and played[1][5] == 1,
		"sound: a script name plays its wave with the caller's level and the script's pitch, volume and channel")
	check(played[2][1] == "Unknown.Shot" and played[2][2] == 75 and played[3][1] == "npc/x.wav", "sound: an unknown name or a wave path is emitted as given")
	sound, istable = savedSound, savedTable
	TW.SOUNDS = saved
end

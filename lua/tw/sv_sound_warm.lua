-- Every sound TW plays from the server, precached once a war is wanted. A first (or evicted) sound file opened in the middle of a
-- war froze a test server for seconds: single EmitSound calls of gunfire took 2 to 6 s. dev/tests/sound_warm_test.lua
-- fails when a file under lua/ plays a sound that is not listed here.
TW = TW or {}
TW.SOUNDS = {
	"Airboat.FireGunHeavy",
	"MetalVehicle.ImpactSoft",
	"NPC_Antlion.BurrowIn",
	"NPC_Antlion.BurrowOut",
	"NPC_Antlion.Idle",
	"NPC_Antlion.MeleeAttack",
	"NPC_Antlion.Pain",
	"NPC_Antlion.PoisonShoot",
	"NPC_AntlionGuard.Idle",
	"NPC_AntlionGuard.Pain",
	"NPC_AntlionGuard.Shove",
	"NPC_FastZombie.Attack",
	"NPC_FastZombie.Frenzy",
	"NPC_FastZombie.Pain",
	"NPC_HeadCrab.Attack",
	"NPC_HeadCrab.Idle",
	"NPC_HeadCrab.Pain",
	"NPC_Hunter.FlechetteShoot",
	"NPC_Hunter.Idle",
	"NPC_Hunter.Pain",
	"NPC_PoisonZombie.Attack",
	"NPC_PoisonZombie.Idle",
	"NPC_PoisonZombie.Pain",
	"NPC_Vortigaunt.Idle",
	"NPC_Vortigaunt.Pain",
	"NPC_Vortigaunt.Shoot",
	"NPC_Vortigaunt.ZapPowerup",
	"Weapon_357.Single",
	"Weapon_AR2.NPC_Single",
	"Weapon_Crossbow.Single",
	"Weapon_Pistol.NPC_Single",
	"Weapon_RPG.NPC_Single",
	"Weapon_SMG1.NPC_Single",
	"Weapon_Shotgun.NPC_Single",
	"ambient/explosions/explode_4.wav",
	"npc/combine_soldier/pain1.wav",
	"npc/combine_soldier/pain2.wav",
	"npc/combine_soldier/pain3.wav",
	"npc/combine_soldier/vo/contact.wav",
	"npc/combine_soldier/vo/coverme.wav",
	"npc/combine_soldier/vo/movein.wav",
	"npc/combine_soldier/vo/reportingclear.wav",
	"npc/combine_soldier/vo/requestmedical.wav",
	"npc/combine_soldier/vo/stayalert.wav",
	"npc/metropolice/vo/allunitsmovein.wav",
	"npc/metropolice/vo/contactwithpriority2.wav",
	"npc/metropolice/vo/getdown.wav",
	"npc/metropolice/vo/nocontact.wav",
	"npc/metropolice/vo/takecover.wav",
	"weapons/mortar/mortar_fire1.wav",
	"weapons/mortar/mortar_shell_incomming1.wav",
	"weapons/slam/mine_mode.wav",
}

-- A server EmitSound by soundscript name cost about 21 ms a call on a dedicated server, sent to nobody or not; by a wave
-- file the script names, 0.002 ms. So TW reads each script once and plays one of its waves itself.
local Scripts = {}
local function Script(name)
	local script = Scripts[name]
	if script == nil then
		local def = sound and sound.GetProperties and not name:find("%.wav$") and sound.GetProperties(name)
		local waves = def and (istable(def.sound) and def.sound or { def.sound })
		script = waves and waves[1] and { Waves = waves, Level = def.level, Pitch = def.pitch, Volume = def.volume, Channel = def.channel } or false
		Scripts[name] = script
	end
	return script
end
-- A script's pitch or volume is a number, or a { low, high } range.
local function Pick(value, default)
	if istable(value) then return math.Rand(value[1], value[2] or value[1]) end
	return value or default
end

--- ent:EmitSound(name, level, pitch, volume, channel) for a soundscript name, played by one of its wave files with the script's own level, pitch,
--- volume and channel. A wave path, or a script this server cannot read, is emitted as given.
function TW.Emit(ent, name, level, pitch, volume, channel)
	local script = Script(name)
	if not script then return ent:EmitSound(name, level, pitch, volume, channel) end
	local waves = script.Waves
	ent:EmitSound(waves[math.random(#waves)], level or script.Level, pitch or Pick(script.Pitch, 100), volume or Pick(script.Volume, 1), channel or script.Channel)
end

local function Precache()
	for _, name in ipairs(TW.SOUNDS) do
		TW.Yield()
		util.PrecacheSound(name)
		local script = Script(name)
		for _, wave in ipairs(script and script.Waves or {}) do util.PrecacheSound(wave) end
	end
end
TW.OnWake("sounds", function() TW.Job("sound_warmup", Precache) end)

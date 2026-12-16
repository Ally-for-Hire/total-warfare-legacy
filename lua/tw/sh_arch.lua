-- Archetypes: what a TW soldier body can be besides a man with a gun. Every stock Half-Life 2 creature that fights on the
-- ground is one of these on the same lightweight NextBot (entities/tw_soldier.lua): the model, hull, speeds, how it hurts
-- (Attack = "melee"), its senses and its animations by activity name. No engine NPC, no schedules, no squad slots: a few
-- hundred of them cost what a few hundred soldiers cost, which is what makes huge wars possible.
--   Models  one is picked at random        Health   hit points         Bounds   collision box { mins, maxs }
--   Walk, Run  u/s                         Dmg, Gap, Range  melee damage, seconds between strikes, reach in u
--   View    how far it notices enemies     Anims    activity names per state: run walk idle angry attack
--   Sound   sound script names: attack, pain, idle (silent when a name does not exist)
--   Attack  "melee" (strike within Range) or "spit" (strike from up to Range u away with a clear line of sight)
--   Tracer, Impact  optional effect names a spit shows (a line to the target, a burst where it lands); unseen bodies skip them
--   Burrow  optional { Min, Gap, Time }: an enemy farther than Min u is reached underground (Time s, unseen and
--           untouchable), at most once per Gap s (antlions)
--   Leap    optional { Min, Range, Speed, Gap }: a pounce at an enemy between Min and Range u (fast things)
--   Rush    optional { Range, Mul }: runs Mul times as fast once its prey is within Range u
--   Climb   how high a wall it claws up, u (more with packmates at the same wall); nil: it cannot
--   HitAt   s from the start of the attack animation until it touches; HitFrac: the same as a share of its length
TW = TW or {}
TW.Arch = TW.Arch or { ByName = {} }
local A = TW.Arch

local HUMANOID = { Vector(-13, -13, 0), Vector(13, 13, 72) }
local function Humanoid() return { HUMANOID[1], HUMANOID[2] } end

function A.Register(name, def)
	def.Name = name
	A.ByName[name] = def
	return def
end

function A.Get(name) return name and A.ByName[name] or nil end

--- Names of every archetype, for tests and the menu.
function A.Names()
	local out = {}
	for name in pairs(A.ByName) do out[#out + 1] = name end
	table.sort(out)
	return out
end

-- Zombies: tough and relentless; the horde wins by number and by never stopping (at their old speed and
-- health they were shot down in the open before reaching anyone, "severely underpowered").
A.Register("zombie", { Models = { "models/zombie/classic.mdl" }, Health = 260, Bounds = Humanoid(), Walk = 62, Run = 140,
	Attack = "melee", Dmg = 24, Gap = 0.9, Range = 62, View = 2400,
	Anims = { run = { "ACT_RUN", "ACT_WALK" }, walk = { "ACT_WALK" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_MELEE_ATTACK1" } },
	HitAt = 0.83, Climb = 150, Rush = { Range = 600, Mul = 1.35 },
	Sound = { attack = "Zombie.Attack", pain = "Zombie.Pain", idle = "Zombie.Idle" } })
A.Register("fastzombie", { Models = { "models/zombie/fast.mdl" }, Health = 90, Bounds = Humanoid(), Walk = 120, Run = 290,
	Attack = "melee", Dmg = 12, Gap = 0.45, Range = 58, View = 2400,
	Anims = { run = { "ACT_RUN", "ACT_WALK" }, walk = { "ACT_WALK", "ACT_RUN" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_MELEE_ATTACK1" } },
	HitAt = 0.15, Climb = 450, Leap = { Min = 150, Range = 520, Speed = 650, Gap = 4 },
	Sound = { attack = "NPC_FastZombie.Attack", pain = "NPC_FastZombie.Pain", idle = "NPC_FastZombie.Frenzy" } })
A.Register("poisonzombie", { Models = { "models/zombie/poison.mdl" }, Health = 420, Bounds = Humanoid(), Walk = 60, Run = 110,
	Attack = "melee", Dmg = 38, Gap = 1.1, Range = 66, View = 2400,
	Anims = { run = { "ACT_RUN", "ACT_WALK" }, walk = { "ACT_WALK" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_MELEE_ATTACK1" } },
	HitAt = 0.97, Climb = 110, Rush = { Range = 450, Mul = 1.25 },
	Sound = { attack = "NPC_PoisonZombie.Attack", pain = "NPC_PoisonZombie.Pain", idle = "NPC_PoisonZombie.Idle" } })
A.Register("zombine", { Models = { "models/zombie/zombie_soldier.mdl" }, Health = 210, Bounds = Humanoid(), Walk = 80, Run = 175,
	Attack = "melee", Dmg = 28, Gap = 0.9, Range = 62, View = 2600,
	Anims = { run = { "ACT_RUN", "ACT_WALK" }, walk = { "ACT_WALK" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_MELEE_ATTACK1" } },
	HitAt = 0.83, Climb = 170, Rush = { Range = 750, Mul = 1.5 },
	Sound = { attack = "Zombine.Attack", pain = "Zombine.Pain", idle = "Zombine.Idle" } })

A.Register("headcrab", { Models = { "models/headcrabclassic.mdl" }, Health = 15, Bounds = { Vector(-12, -12, 0), Vector(12, 12, 24) }, Walk = 60, Run = 170,
	Attack = "melee", Dmg = 8, Gap = 1.0, Range = 44, View = 1200,
	Anims = { run = { "ACT_RUN" }, walk = { "ACT_WALK", "ACT_RUN" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_RANGE_ATTACK1", "ACT_MELEE_ATTACK1" } },
	HitAt = 0.17, Climb = 80, Leap = { Min = 60, Range = 320, Speed = 500, Gap = 2.5 },
	Sound = { attack = "NPC_HeadCrab.Attack", pain = "NPC_HeadCrab.Pain", idle = "NPC_HeadCrab.Idle" } })

-- Hunters: the Combine's synth infantry; fast and tough, flechettes from mid range in quick volleys.
A.Register("hunter", { Models = { "models/hunter.mdl" }, Health = 360, Bounds = { Vector(-24, -24, 0), Vector(24, 24, 100) }, Walk = 120, Run = 300,
	Tracer = "AR2Tracer", Attack = "spit", Dmg = 12, Gap = 0.4, Range = 1300, View = 3000,
	Anims = { run = { "ACT_RUN" }, walk = { "ACT_WALK" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE_ANGRY", "ACT_IDLE" }, attack = { "ACT_RANGE_ATTACK2", "ACT_RANGE_ATTACK1" } },
	Sound = { attack = "NPC_Hunter.FlechetteShoot", pain = "NPC_Hunter.Pain", idle = "NPC_Hunter.Idle" } })

-- Vortigaunts: the Resistance's allies; a slow, heavy zap from range.
A.Register("vortigaunt", { Models = { "models/vortigaunt.mdl" }, Health = 150, Bounds = Humanoid(), Walk = 80, Run = 190,
	Tracer = "ToolTracer", Impact = "cball_bounce", Attack = "spit", Dmg = 34, Gap = 2.6, Range = 950, View = 2600,
	Anims = { run = { "ACT_RUN" }, walk = { "ACT_WALK" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE_ANGRY", "ACT_IDLE" }, attack = { "ACT_RANGE_ATTACK1" } },
	HitFrac = 0.52,
	Sound = { charge = "NPC_Vortigaunt.ZapPowerup", attack = "NPC_Vortigaunt.Shoot", pain = "NPC_Vortigaunt.Pain", idle = "NPC_Vortigaunt.Idle" } })

-- Antlions: fast, light, and they come from everywhere at once; guards are the hive's armour.
A.Register("antlion", { Models = { "models/antlion.mdl" }, Health = 120, Bounds = { Vector(-18, -18, 0), Vector(18, 18, 52) }, Walk = 160, Run = 330,
	Attack = "melee", Dmg = 22, Gap = 0.5, Range = 72, View = 2800, Burrow = { Min = 700, Gap = 14, Time = 1.8 },
	Anims = { run = { "ACT_RUN" }, walk = { "ACT_WALK", "ACT_RUN" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_MELEE_ATTACK1" } },
	HitAt = 0.55, Climb = 380, Leap = { Min = 250, Range = 700, Speed = 800, Gap = 6 },
	Sound = { attack = "NPC_Antlion.MeleeAttack", pain = "NPC_Antlion.Pain", idle = "NPC_Antlion.Idle" } })
A.Register("antlionworker", { Models = { "models/antlion_worker.mdl" }, Health = 70, Bounds = { Vector(-16, -16, 0), Vector(16, 16, 50) }, Walk = 130, Run = 250,
	Impact = "StriderBlood", Attack = "spit", Dmg = 16, Gap = 1.6, Range = 620, View = 2800,
	Anims = { run = { "ACT_RUN" }, walk = { "ACT_WALK", "ACT_RUN" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_RANGE_ATTACK1", "ACT_MELEE_ATTACK1" } },
	HitAt = 0.58, Climb = 300,
	Sound = { attack = "NPC_Antlion.PoisonShoot", pain = "NPC_Antlion.Pain", idle = "NPC_Antlion.Idle" } })
A.Register("antlionguard", { Models = { "models/antlion_guard.mdl" }, Health = 900, Bounds = { Vector(-32, -32, 0), Vector(32, 32, 108) }, Walk = 130, Run = 300,
	Attack = "melee", Dmg = 48, Gap = 1.3, Range = 110, View = 3000,
	Anims = { run = { "ACT_RUN" }, walk = { "ACT_WALK", "ACT_RUN" }, idle = { "ACT_IDLE" }, angry = { "ACT_IDLE" }, attack = { "ACT_MELEE_ATTACK1" } },
	HitAt = 0.5, Climb = 100, Rush = { Range = 900, Mul = 1.6 },
	Sound = { attack = "NPC_AntlionGuard.Shove", pain = "NPC_AntlionGuard.Pain", idle = "NPC_AntlionGuard.Idle" } })

--- Checks one archetype's data. Returns true, or false and what is wrong (for the tests and for third-party additions).
function A.Check(def)
	if type(def.Models) ~= "table" or #def.Models == 0 then return false, "no model" end
	if type(def.Health) ~= "number" or def.Health <= 0 then return false, "no health" end
	if def.Attack ~= "melee" and def.Attack ~= "spit" then return false, "unknown attack" end
	for _, field in ipairs({ "Walk", "Run", "Dmg", "Gap", "Range", "View" }) do
		if type(def[field]) ~= "number" or def[field] <= 0 then return false, "bad " .. field end
	end
	if type(def.Bounds) ~= "table" or not def.Bounds[1] or not def.Bounds[2] then return false, "no bounds" end
	for _, state in ipairs({ "run", "walk", "idle", "angry", "attack" }) do
		if type(def.Anims) ~= "table" or type(def.Anims[state]) ~= "table" or #def.Anims[state] == 0 then return false, "no " .. state .. " animation" end
	end
	return true
end

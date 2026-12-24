-- What the world makes men feel, one row a kind (S.Kind, sv_signal.lua). A row says what happened, how far it carries and
-- what it is worth to a man; what he does about it is his own sum (sv_mind.lua, sv_sectors.lua). Points are requisition
-- points, a man being worth 50; each worth here is a guess to tune, not a measured number.
if not SERVER then return end

local S, Inf = TW.Signal, TW.Infantry
local IsValid, ipairs = IsValid, ipairs

--- The share of his health a man is missing (a creature: none, it has no use for a kit).
local function Hurt(man) return man.Arch and 0 or 1 - math.min(man:Health() / math.max(man:GetMaxHealth(), 1), 1) end

-- Guns are heard a long way off, whoever fires them (sent by sv_infantry_hear.lua, one row for rifles and cannon).
S.Kind("guns", { Reach = 4000, Half = 20, From = "all", Slope = true, Gap = 3, Call = 0.5 })

-- One of ours went down and calls, or a player who fights for us is hurt by someone.
S.Kind("cry", { Reach = 2500, Half = 15, From = "ours", Slope = true, Gap = 1, Call = 1, On = {
	TW_ManDown = function(man) return man:GetPos(), 1, man end,
	PlayerHurt = function(ply, by) if IsValid(by) and by ~= ply and TW.PlayerBase(ply) then return ply:GetPos(), 1, ply end end } })

-- A missile was launched at us from there: vehicles take another road for a while.
S.Kind("launch", { Reach = 1200, Half = 90, Slope = true, Gap = 5, Toll = 2, On = {
	TW_ATLaunched = function(man) return man:GetPos(), 1, man end } })

-- Something that goes off when you come near.
S.Kind("mine", { Reach = 256, Half = 3, From = "all", Worth = -40, Toll = 4, Every = 1, Find = function(emit)
	for _, class in ipairs({ "combine_mine", "npc_tripmine", "npc_satchel" }) do
		for _, mine in ipairs(ents.FindByClass(class)) do emit(mine:GetPos()) end
	end
end })

-- An engine and tracks: men with no launcher keep off; the man with one works best from half its reach, and two are too many.
S.Kind("rumble", { Reach = 1500, Half = 2, Slope = true, Worth = function(man, felt) return man.TW_AT and 40 * felt * (1 - felt) or -20 * felt end,
	Every = 1, Find = function(emit)
		for _, unit in ipairs(TW.Units and TW.Units.List or {}) do
			if unit.Alive and unit.Pos and IsValid(unit.Baseplate) then emit(unit.Pos, 1, unit.Baseplate) end
		end
	end })

-- A vehicle just burnt out: too hot to stand by, for anyone.
S.Kind("blaze", { Reach = 350, Half = 20, From = "all", Worth = -15, Toll = 1, On = {
	TW_UnitDied = function(unit) return unit.Pos, 2 end } })

-- Something burning in the open.
S.Kind("flames", { Reach = 300, Half = 2, From = "all", Worth = -40, Toll = 1, Wakes = true,
	Every = 1, Find = function(emit)
		for _, class in ipairs({ "env_fire", "entityflame" }) do
			for _, fire in ipairs(ents.FindByClass(class)) do
				local on = fire:GetParent()
				if not (IsValid(on) and on.TW_Squad) then emit(fire:GetPos()) end -- a burning man cannot walk away from himself
			end
		end
	end })

-- A live grenade at anyone's feet.
S.Kind("grenade", { Reach = 500, Half = 0.5, From = "all", Slope = true, Worth = -60, Wakes = true,
	Every = 0.2, Find = function(emit)
		for _, nade in ipairs(ents.FindByClass("npc_grenade_frag")) do emit(nade:GetPos()) end
	end })

-- Things lying about, found or put there by a player: worth the walk to whoever has a use for them.
local TAKE_R = 64
--- Points: what one is worth to a man who wants it fully; Wants(man): how much, 0 to 1; Classes: { [class] = what taking it does }.
local function Lying(name, points, Wants, classes)
	S.Kind(name, { Reach = 1200, Half = 1, From = "all", Slope = true, Pull = function(man, felt) return points * Wants(man) * felt end, Wakes = true,
		Every = 0.5, Find = function(emit)
			for class, Take in pairs(classes) do
				for _, thing in ipairs(ents.FindByClass(class)) do
					local pos, taker = thing:GetPos(), nil
					local held = thing:IsWeapon() and IsValid(thing:GetOwner())
					for _, squad in ipairs(not held and Inf.Squads or {}) do
						for _, man in ipairs(squad.Members) do
							if IsValid(man) and man:Health() > 0 and not man.TW_Down and Wants(man) > 0
								and man:GetPos():DistToSqr(pos) < TAKE_R * TAKE_R and (not taker or Wants(man) > Wants(taker)) then taker = man end
						end
					end
					if taker then
						Take(taker)
						thing:Remove()
					elseif not held then
						emit(pos)
					end
				end
			end
		end })
end

-- A healthkit, in proportion to his wounds.
local function Heals(health) -- as much as it heals a player
	return function(man)
		man:SetHealth(math.min(man:Health() + health, man:GetMaxHealth()))
		man:EmitSound("items/smallmedkit1.wav")
	end
end
Lying("kit", 60, Hurt, { item_healthkit = Heals(25), item_healthvial = Heals(10) })

-- A rocket launcher, to a rifleman whose squad has none.
Lying("launcher", 40, function(man)
	if man.Arch or man.TW_Officer or not man.TW_Squad then return 0 end
	for _, mate in ipairs(man.TW_Squad.Members) do if IsValid(mate) and mate:Health() > 0 and mate.TW_AT then return 0 end end
	return 1
end, { weapon_rpg = function(man)
	Inf.ArmAT(man)
	man:EmitSound("items/ammo_pickup.wav")
end })

concommand.Add("tw_feel", function(ply)
	if not IsValid(ply) or not TW.Allowed(ply, "debug") then return end
	local now, pos = CurTime(), ply:GetPos()
	for base in pairs(TW.Bases) do
		local out = {}
		for kind in SortedPairs(S.Kinds) do
			local felt = S.At(kind, pos, base, now)
			if felt > 0.01 then out[#out + 1] = string.format("%s %.2f", kind, felt) end
		end
		ply:PrintMessage(HUD_PRINTCONSOLE, "[TW] " .. base:GetFactionName() .. " feels here: " .. (out[1] and table.concat(out, ", ") or "nothing"))
	end
end, nil, "What the ground you stand on makes each side feel (console).")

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

-- One of ours went down and calls.
S.Kind("cry", { Reach = 2500, Half = 15, From = "ours", Slope = true, Call = 1, On = {
	TW_ManDown = function(man) return man:GetPos(), 1, man end } })

-- An engine and tracks: men with no launcher keep off; the man with one works best from half its reach, and two are too many.
S.Kind("rumble", { Reach = 1500, Half = 2, Slope = true, Worth = function(man, felt) return man.TW_AT and 40 * felt * (1 - felt) or -20 * felt end,
	Every = 1, Find = function(emit)
		for _, unit in ipairs(TW.Units and TW.Units.List or {}) do
			if unit.Alive and unit.Pos and IsValid(unit.Baseplate) then emit(unit.Pos, 1, unit.Baseplate) end
		end
	end })

-- A vehicle just burnt out: too hot to stand by, for anyone.
S.Kind("blaze", { Reach = 350, Half = 20, From = "all", Worth = -15, On = {
	TW_UnitDied = function(unit) return unit.Pos, 2 end } })

-- Something burning in the open.
S.Kind("flames", { Reach = 300, Half = 2, From = "all", Worth = -40, Wakes = true,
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

-- A healthkit lying about, found or thrown down by a player: worth the walk to a man in proportion to his wounds.
local KITS = { item_healthkit = 25, item_healthvial = 10 } -- what each heals a player
local TAKE_R = 64
S.Kind("kit", { Reach = 1200, Half = 1, From = "all", Slope = true, Pull = function(man, felt) return 60 * Hurt(man) * felt end, Wakes = true,
	Every = 0.5, Find = function(emit)
		for class, heals in pairs(KITS) do
			for _, kit in ipairs(ents.FindByClass(class)) do
				local pos, taker = kit:GetPos(), nil
				for _, squad in ipairs(Inf.Squads or {}) do
					for _, man in ipairs(squad.Members) do
						if IsValid(man) and man:Health() > 0 and not man.TW_Down and Hurt(man) > 0
							and man:GetPos():DistToSqr(pos) < TAKE_R * TAKE_R and (not taker or Hurt(man) > Hurt(taker)) then taker = man end
					end
				end
				if taker then
					taker:SetHealth(math.min(taker:Health() + heals, taker:GetMaxHealth()))
					taker:EmitSound("items/smallmedkit1.wav")
					kit:Remove()
				else
					emit(pos)
				end
			end
		end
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

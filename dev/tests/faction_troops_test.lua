-- A faction's own troops (sv_infantry.lua Inf.DeriveKind, Inf.FactionKind): a faction file's Troops block becomes an
-- infantry kind built on a base kind, with untrusted fields capped and checked.
return function(check, root)
	TW.Infantry = TW.Infantry or {}
	dofile(root .. "lua/tw/sv_infantry.lua")
	local inf = TW.Infantry
	local id = inf.DeriveKind("t_mixed", { Base = "combine", Weapons = { "weapon_ar2", "antlionguard", 5 }, Health = 99999, SquadMult = 0,
		Models = { "models/a.mdl", "not_a_model" }, Special = { ["2"] = { Name = "crab", Arch = "headcrab" }, ["99"] = { Name = "far" } } })
	local kind = inf.Kinds.t_mixed
	check(id == "t_mixed" and kind.Class == inf.Kinds.combine.Class and kind.Base == "combine", "faction troops: a derived kind keeps its base kind's class")
	check(#kind.Weapons == 2 and kind.Weapons[2] == "antlionguard", "faction troops: weapons may name creature bodies; non-strings are dropped")
	check(kind.Health == 5000 and kind.SquadMult == 0.5, "faction troops: health and squad multiplier are clamped")
	check(#kind.Models == 1 and kind.Models[1] == "models/a.mdl", "faction troops: only .mdl paths are kept as models")
	check(kind.Special[2].Arch == "headcrab" and kind.Special[99] == nil, "faction troops: specialists by slot, slots past the cap dropped")
	check(inf.Kinds.combine.Health ~= 5000, "faction troops: the base kind is left as it was")
	check(inf.DeriveKind("t_bad", { Base = "nope" }) == nil, "faction troops: an unknown base kind is refused")

	local troops = { Swarm = true, Weapons = { "zombie" } }
	local faction = { Id = "dead", Look = "rebels", Troops = troops }
	local k1 = inf.FactionKind(faction)
	check(k1 == "faction_dead" and inf.Kinds[k1].Base == "rebels" and inf.Kinds[k1].Swarm, "faction troops: the base defaults to the faction's look")
	check(inf.FactionKind(faction) == k1 and inf.Kinds[k1].Source == troops, "faction troops: derived once per Troops block")
	faction.Troops = { Health = 10 }
	inf.FactionKind(faction)
	check(inf.Kinds[k1].Health == 10 and not inf.Kinds[k1].Swarm, "faction troops: a replaced faction derives again")
	inf.Kinds.t_mixed, inf.Kinds.faction_dead = nil, nil
end

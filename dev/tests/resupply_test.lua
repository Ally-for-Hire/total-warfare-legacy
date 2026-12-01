-- Base supply crates (sv_resupply.lua): a contraption at a friendly base comes back to full health, ammo and fuel through
-- ACF's own repair path, and a TW unit that went home only for ammo rejoins the fight instead of being recycled.
return function(check, root)
	local savedACF = ACF
	local refreshed, networked, repaired = 0, 0, 0
	ACF = {
		Check = function(e) return e.ACF ~= nil end,
		RefreshCondition = function() refreshed = refreshed + 1 end,
		Damage = { NetworkConvex = function() networked = networked + 1 end },
	}
	local function Ent(t)
		t.IsValid = function() return true end
		return t
	end
	local engine = Ent({ IsACFEntity = true, ACF = { Health = 10, MaxHealth = 100 } })
	engine.ACF_OnRepaired = function() repaired = repaired + 1 end
	local plate = Ent({ ACF = { Health = 5, MaxHealth = 50 }, ACF_Volumetric_Mesh = { Convexes = { { Health = 1, MaxHealth = 30 }, { Health = 20, MaxHealth = 20 } } } })
	local amount = 0
	local crate = Ent({ IsACFEntity = true, ACF = { Health = 50, MaxHealth = 50 }, Amount = 2, Capacity = 40 })
	crate.SetAmount = function(self, a) self.Amount = a amount = a end
	local prop = Ent({}) -- not an ACF entity: left alone
	dofile(root .. "lua/tw/sv_providers.lua")
	dofile(root .. "lua/tw/sv_acf_provider.lua")
	dofile(root .. "lua/tw/sv_resupply.lua")
	local r = TW.Resupply

	local fixed = r.Contraption({ engine, plate, crate, prop })
	check(engine.ACF.Health == 100 and repaired == 1, "resupply: an ACF part is repaired to full and told so")
	check(plate.ACF_Volumetric_Mesh.Convexes[1].Health == 30 and networked == 1, "resupply: a damaged armour convex is healed and networked")
	check(amount == 40, "resupply: an ammo crate or fuel tank is refilled to capacity")
	check(refreshed >= 3 and fixed >= 3, "resupply: every touched part refreshes its ACF condition (knocked-out parts come back)")
	check(r.Contraption({ engine, plate, crate }) == 0, "resupply: a contraption already full costs nothing and reports no work")

	-- A TW unit home from a retreat: rearmed it rejoins when still mostly whole; a wreck missing parts is still recycled.
	local u = { Ents = { engine }, Health = 0.95, Diff = { Retreat = 0.4 } }
	check(r.Unit(u) == true, "resupply: a unit home only for ammo rejoins the fight")
	u.Health = 0.45
	check(r.Unit(u) == false, "resupply: a unit missing parts (low mass) is still recycled")
	-- Held regions are forward depots (owner STATE 194: features feed each other): a region its side holds, uncontested,
	-- resupplies around its heart (DEPOT_FRAC of its radius); a contested or enemy one does not; the HQ keeps its own radius.
	local function Base(name, pos) return { IsValid = function() return true end, GetPos = function() return pos end, Name = name } end
	local blue, red = Base("blue", Vector(0, 0, 0)), Base("red", Vector(50000, 0, 0))
	local function Zone(owner, pos, contested)
		return { IsValid = function() return true end, GetOwnerBase = function() return owner end, GetPos = function() return pos end,
			GetRadius = function() return 900 / r.DEPOT_FRAC end, GetContested = function() return contested end, GetName = function() return "R" end }
	end
	local held, fought = Zone(blue, Vector(20000, 0, 0), false), Zone(blue, Vector(30000, 0, 0), true)
	local savedBases, savedRegions = TW.Bases, TW.Regions
	TW.Bases = { [blue] = true, [red] = true }
	local depots = { held, fought }
	TW.Regions = { All = function() return depots end }
	local function HostileToBlue(b) return b ~= blue end
	check(r.DepotFor and r.DepotFor(Vector(100, 0, 0), HostileToBlue, 600 * 600) == blue, "resupply: the HQ is a depot")
	local b, z = r.DepotFor(Vector(20500, 0, 0), HostileToBlue, 600 * 600)
	check(b == blue and z == held, "resupply: a held region is a forward depot around its heart")
	check(r.DepotFor(Vector(30200, 0, 0), HostileToBlue, 600 * 600) == nil, "resupply: a contested region is not")
	check(r.DepotFor(Vector(20500, 0, 0), function(x) return x == blue end, 600 * 600) == nil, "resupply: nor is one held by the enemy")
	check(r.DepotFor(Vector(21500, 0, 0), HostileToBlue, 600 * 600) == nil, "resupply: outside its depot there is none")
	-- Field repair: a friendly squad in the open is a small depot (not a bailed crew, not an enemy squad).
	local savedInf = TW.Infantry
	local crew = { Pos = Vector(50000, 0, 0), Base = blue, Members = { 1 } }
	TW.Infantry = { Squads = { { Pos = Vector(50000, 100, 0), Base = red, Members = { 1 } }, { Pos = Vector(50000, 50, 0), Base = blue, Members = { 1 }, Bailed = true }, crew } }
	local fb, fz, fs = r.DepotFor(Vector(50100, 0, 0), HostileToBlue, 600 * 600)
	check(fb == blue and fz == nil and fs == crew, "resupply: a friendly squad close by patches a vehicle up in the field")
	check(r.DepotFor(Vector(50000 + r.FIELD_R + 50, 0, 0), HostileToBlue, 600 * 600) == nil, "resupply: only within the squad's reach")
	check(r.DepotFor(Vector(50000, 0, 0), HostileToBlue, 600 * 600, crew) == nil, "resupply: a squad is never its own field depot")
	TW.Infantry = savedInf
	-- A unit out of ammo but still whole retreats to its side's nearest depot (a held region near the front, not the HQ
	-- across the map) and rejoins from there; a badly hurt one still goes home to be recycled.
	local near = Zone(blue, Vector(15000, 0, 0), false)
	depots[#depots + 1] = near
	local dry = { Base = blue, Pos = Vector(14000, 0, 0), Health = 0.97, Diff = { Retreat = 0.4 }, Ents = {} }
	local pos, zone = r.RetreatTarget(dry)
	check(zone == near and pos == near:GetPos(), "resupply: out of ammo, a unit falls back to the nearest held region, not the HQ")
	dry.Pos = Vector(1000, 0, 0)
	pos, zone = r.RetreatTarget(dry)
	check(zone == nil and pos == blue:GetPos(), "resupply: the HQ when that is nearer")
	local hurt = { Base = blue, Pos = Vector(14000, 0, 0), Health = 0.5, Diff = { Retreat = 0.4 }, Ents = {} }
	pos, zone = r.RetreatTarget(hurt)
	check(zone == nil and pos == blue:GetPos(), "resupply: a badly hurt unit goes home (lost parts are only recycled there)")
	check(r.AtDepot(dry, near) == false and r.AtDepot({ Pos = Vector(15200, 0, 0) }, near) == true, "resupply: arrived at the region's depot")
	-- Medics: a player on foot at a depot or beside a friendly squad is patched up a bit each tick (only once quiet
	-- since the last hit) and handed a magazine for the gun in hand at most once per FIELD_EVERY s.
	local given = 0
	local wep = { GetPrimaryAmmoType = function() return 3 end, GetMaxClip1 = function() return 30 end }
	local man = { HP = 40, Max = 100, TW_HurtAt = 0 }
	function man:Health() return self.HP end
	function man:GetMaxHealth() return self.Max end
	function man:SetHealth(v) self.HP = v end
	function man:GetActiveWeapon() return wep end
	function man:GiveAmmo(n, t) if t == 3 then given = given + n end end
	check(r.Medic and r.Medic(man, 5) == 0 and man.HP == 40, "medic: no patching while still under fire")
	local healed, mags = r.Medic(man, 100)
	check(healed == r.MEDIC_HP and man.HP == 40 + r.MEDIC_HP and mags == 30 and given == 30, "medic: patched up and handed a magazine")
	r.Medic(man, 102)
	check(given == 30, "medic: one magazine per FIELD_EVERY s")
	man.HP = 99
	check(r.Medic(man, 104) == 1 and man.HP == 100 and r.Medic(man, 106) == 0, "medic: never past full health")
	-- Squads at a depot: hurt men are patched up a bit each tick, a soldier whose launcher ran dry gets missiles back;
	-- not while the squad is still taking losses.
	local savedArm = TW.Infantry.ArmAT
	TW.Infantry.ArmAT = function(n) n.TW_AT = true end
	local function Soldier(hp)
		local s = { HP = hp }
		function s:Health() return self.HP end
		function s:GetMaxHealth() return 100 end
		function s:SetHealth(v) self.HP = v end
		return s
	end
	local hurt2, fine, dry = Soldier(50), Soldier(100), Soldier(100)
	dry.TW_WasAT = true
	local sq = { Members = { hurt2, fine, dry }, LastLoss = 95 }
	check(r.Squad and r.Squad(sq, 100) == 0 and hurt2.HP == 50, "squad resupply: not while it is still taking losses")
	check(r.Squad(sq, 200) == 2 and hurt2.HP == 50 + r.MEDIC_HP and fine.HP == 100 and dry.TW_AT and not dry.TW_WasAT, "squad resupply: the hurt patched up, the launcher refilled")
	check(r.Squad(sq, 202) == 1, "squad resupply: only who still needs it")
	check(r.SquadNeeds and not r.SquadNeeds(sq, 100) and r.SquadNeeds(sq, 202), "squad resupply: only a quiet squad with someone hurt looks for a depot")
	hurt2.HP = 100
	check(not r.SquadNeeds(sq, 202), "squad resupply: a squad that needs nothing never searches for a depot")
	TW.Infantry.ArmAT = savedArm
	TW.Bases, TW.Regions = savedBases, savedRegions
	ACF = savedACF
end

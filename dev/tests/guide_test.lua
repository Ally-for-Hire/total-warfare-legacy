-- A guided missile is flown by its launcher's laser dot until it lands (sv_unit_sense.lua GuideHold / GuideDot): the
-- crew stays on the contact it fired at, and the dot sits on that contact's body, never on the gun's lay.
-- Runs after sv_unit.lua and sv_unit_sense.lua are loaded.
return function(check, root)
	if not (TW.Units and TW.Units.AimPointFor) then -- run alone
		TW.Units = TW.Units or {}
		TW.Units.Meta = TW.Units.Meta or {}
		TW.Units.Meta.__index = TW.Units.Meta
		dofile(root .. "lua/tw/sv_unit_sense.lua")
	end
	local meta = TW.Units.Meta
	local function Ent(x) local e = { P = Vector(x, 0, 0) }
		e.WorldSpaceCenter = function(self) return self.P end
		return e
	end
	local first, second = { Con = true, Ent = Ent(4000), Visible = true }, { Con = true, Ent = Ent(-900), Visible = true }
	local rack = { InAirMissiles = {} }
	local u = setmetatable({ Gun3 = rack, Target = first, Diff = {} }, meta)

	check(meta.GuideHold and not u:GuideHold() and u.Target == first, "guide: with nothing in the air the crew fights whom it likes")
	rack.InAirMissiles[{}] = true
	u.Target = second
	check(meta.GuideHold and u:GuideHold() and u.Target == first, "guide: with a missile in the air the crew stays on the contact it fired at")
	local dot = meta.GuideDot and u:GuideDot()
	check(dot and dot.x == 4000, "guide: the dot sits on that contact's body")
	first.Visible, first.Ent.P = false, Vector(4500, 0, 0)
	dot = meta.GuideDot and u:GuideDot()
	check(dot and dot.x == 4000, "guide: a contact lost from sight keeps the last dot")
	first.Visible, first.Ent.Valid = true, false
	dot = meta.GuideDot and u:GuideDot()
	check(dot and dot.x == 4000, "guide: a destroyed contact keeps the last dot")
	rack.InAirMissiles = {}
	u.Target = second
	check(meta.GuideHold and not u:GuideHold() and u.Target == second, "guide: once it lands the crew moves on")
	check(not setmetatable({ Gun3 = {}, Target = second, Diff = {} }, meta):GuideHold(), "guide: a third weapon that is no rack is left alone")
	local m = setmetatable({ Gun3 = rack, Target = { Mission = true, Point = Vector(1, 1, 1), Visible = true }, Diff = {} }, meta)
	m:GuideHold()
	check(m:GuideDot() == nil, "guide: a point to capture is no thing to lase")
end

-- Sandbox hands off the war (sv_factions.lua): non-admins cannot toolgun, use properties, gravity-gun or unfreeze PB
-- vehicle parts, soldiers, bases or zones; admins can; everything else is untouched.
return function(Check, Root)
	local SavedHooks = {}
	local Added = {}
	local SavedAdd = hook.Add
	hook.Add = function(Ev, Id, Fn) Added[Ev .. "/" .. Id] = Fn return SavedAdd(Ev, Id, Fn) end
	local SavedGT = hook.GetTable
	hook.GetTable = hook.GetTable or function() return {} end
	local Ok, Err = pcall(dofile, Root .. "lua/pb/sv_factions.lua")
	hook.GetTable = SavedGT
	hook.Add = SavedAdd
	Check(Ok, "hands: sv_factions loads headless (" .. tostring(Err) .. ")")
	if not Ok then return end
	local function Ent(Class, F) F = F or {} F.Valid = true F.GetClass = function() return Class end return F end
	local Player = { Valid = true, IsAdmin = function() return false end }
	local Admin = { Valid = true, IsAdmin = function() return true end }
	local Part, Base, Prop = Ent("prop_physics", { PB_Unit = {} }), Ent("pb_base"), Ent("prop_physics")
	local Tool, Prop2, Grav, Unf = Added["CanTool/PB_NoTool"], Added["CanProperty/PB_NoProperty"], Added["GravGunPickupAllowed/PB_NoGravGun"], Added["CanPlayerUnfreeze/PB_NoUnfreeze"]
	Check(Tool and Tool(Player, { Entity = Part }) == false and Tool(Player, { Entity = Base }) == false, "hands: no toolgun on PB parts or bases for players")
	Check(Tool(Admin, { Entity = Part }) == nil and Tool(Player, { Entity = Prop }) == nil, "hands: admins may; other props are not PB's business")
	Check(Prop2(Player, "remover", Part) == false and Grav(Player, Part) == false and Unf(Player, Part) == false,
		"hands: no properties, gravity gun or unfreeze on PB parts for players")

	-- Aggro countdown: provoking a faction sends the player their hostile factions and until when.
	local SavedNet, SavedNames, SavedCV, SavedNotify, SavedMEB = net, PB.Net, PB.CV, PB.NotifyPlayer, MAX_EDICT_BITS
	local Msg
	net = { Start = function() Msg = {} end, WriteUInt = function(V) Msg[#Msg + 1] = V end, WriteFloat = function(V) Msg[#Msg + 1] = V end, Send = function() end }
	PB.Net, MAX_EDICT_BITS = { Aggro = "pb_aggro" }, 13
	PB.CV = setmetatable({ AggroMinutes = { GetFloat = function() return 1 end }, AggroMax = { GetFloat = function() return 5 end } }, { __index = SavedCV })
	PB.NotifyPlayer = function() end
	local SavedColor = Color
	Color = Color or function(R, G, B) return { r = R, g = G, b = B } end
	local Ply = { Valid = true, IsPlayer = function() return true end }
	local Fac = { Valid = true, EntIndex = function() return 42 end, GetFactionName = function() return "F" end, GetAlliance = function() return 0 end, GetPersistID = function() return "f1" end }
	PB.Provoke(Ply, Fac, true)
	Check(Msg and Msg[1] == 1 and Msg[2] == 42 and Msg[3] and Msg[3] > CurTime(), "aggro: a provoked player is told the hostile faction and until when")
	-- Repeat offenders: waiting out the timer and attacking again escalates; ten friendly minutes forget it; still capped.
	local SavedCT = CurTime
	local T = 1000
	CurTime = function() return T end
	local P2 = { Valid = true, IsPlayer = function() return true end }
	local function Left() return P2.PB_Aggro[PB.SideKey(Fac)].Until - T end
	PB.Provoke(P2, Fac, false)
	Check(Left() == 60, "aggro: a first attack is one step (1 min)")
	T = 1100 PB.Provoke(P2, Fac, false)
	Check(Left() == 120, "aggro: attacking again 40 s after it ended starts one step higher (2 min)")
	T = 1300 PB.Provoke(P2, Fac, false)
	Check(Left() == 180, "aggro: and higher again on the next repeat (3 min)")
	T = 1300 + 180 + 601 PB.Provoke(P2, Fac, false)
	Check(Left() == 60, "aggro: ten friendly minutes and the record is clean again")
	for I = 1, 8 do T = T + Left() + 1 PB.Provoke(P2, Fac, false) end
	Check(Left() == 300, "aggro: repeats never pass the cap (aggro_max 5 min)")
	CurTime = SavedCT
	net, PB.Net, PB.CV, PB.NotifyPlayer, MAX_EDICT_BITS, Color = SavedNet, SavedNames, SavedCV, SavedNotify, SavedMEB, SavedColor
end

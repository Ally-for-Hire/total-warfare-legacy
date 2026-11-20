-- Insert AI (sv_insert.lua): only your own, empty vehicle with a linked AIO controller, with a side, under the cap; PB
-- never removes an inserted vehicle (despawn and recycle release it).
return function(Check, Root)
	local Saved = { Create = PB.Units.Create, PlayerBase = PB.PlayerBase, Notify = PB.NotifyPlayer, Remove = PB.Vehicles and PB.Vehicles.RemoveEnts }
	dofile(Root .. "lua/pb/sv_insert.lua")
	local Ins = PB.Insert
	local SavedColor = Color
	Color = Color or function(R, G, B) return { r = R, g = G, b = B } end
	Ins.MaxCV = { GetInt = function() return 2 end }
	local Me, Other = { Valid = true, IsPlayer = function() return true end, Nick = function() return "me" end, SteamID64 = function() return "1" end }, { Valid = true }
	local Plate = { Valid = true }
	local function Part(Owner, F)
		F = F or {}
		F.Valid = true
		F.CPPIGetOwner = function() return Owner end
		return F
	end
	local Ctrl = Part(Me, { EntIndex = function() return 5 end })
	Ctrl.GetTable = function(S) return S end
	Ctrl.ACF_LiveData = { Baseplate = Plate }
	local Hull = Part(Me)
	local Con = { ents = { [Ctrl] = true, [Hull] = true }, entsbyclass = { acf_controller = { [Ctrl] = true } } }
	for E in pairs(Con.ents) do E.CFW_GetContraption = function() return Con end end
	local Ok, Why = Ins.Check(Me, Hull)
	Check(Ok == true, "insert: your own empty vehicle with a linked AIO controller is accepted (" .. tostring(Why) .. ")")
	Hull.CPPIGetOwner = function() return Other end
	Ok, Why = Ins.Check(Me, Hull)
	Check(Ok == false and Why:find("own"), "insert: someone else's part refuses it")
	Hull.CPPIGetOwner = function() return Me end
	Hull.GetDriver = function() return { Valid = true } end
	Check(Ins.Check(Me, Hull) == false, "insert: refused while someone sits in it")
	Hull.GetDriver = nil
	Ctrl.ACF_LiveData = { Baseplate = nil }
	Check(Ins.Check(Me, Hull) == false, "insert: refused without an AIO controller linked to a baseplate")
	Ctrl.ACF_LiveData = { Baseplate = Plate }
	-- Insert: needs a side; then a unit flagged as the player's.
	Me.GetEyeTrace = function() return { Entity = Hull } end
	PB.PlayerBase = function() return nil end
	Ok, Why = Ins.Insert(Me)
	Check(Ok == false and Why:find("side"), "insert: refused until the player has joined a side")
	local Made
	PB.PlayerBase = function() return { Valid = true } end
	PB.Units.Create = function(Base, Entry, Ents, Ctrls) Made = setmetatable({ Entry = Entry, Ents = Ents, Alive = true, Base = Base }, PB.Units.Meta) return Made end
	Ok = Ins.Insert(Me)
	Check(Ok == true and Made.Inserted and Made.Owner == Me and Made.Price == 0 and Made.Entry.Inserted, "insert: the vehicle becomes an inserted unit owned by the player, worth nothing to refund")
	-- PB never removes it: despawn and recycle release it and clear PB's tag on every part.
	local Removed = 0
	PB.Vehicles = PB.Vehicles or {}
	PB.Vehicles.RemoveEnts = function() Removed = Removed + 1 end
	PB.NotifyPlayer = function() end
	Made.Shutdown = function(U) U.Alive = false end
	for _, E in ipairs(Made.Ents) do E.PB_Unit = Made end
	Made:Despawn(0)
	Check(Removed == 0 and Made.Alive == false and Hull.PB_Unit == nil and Ctrl.PB_Unit == nil, "insert: despawning an inserted vehicle removes nothing and hands it back")
	local M2 = setmetatable({ Inserted = true, Owner = Me, Alive = true, Ents = {}, Shutdown = function(U) U.Alive = false end }, PB.Units.Meta)
	M2:Recycle()
	Check(Removed == 0 and M2.Alive == false, "insert: a stuck inserted vehicle is released, not recycled")
	PB.Units.Create, PB.PlayerBase, PB.NotifyPlayer, PB.Vehicles.RemoveEnts, Color = Saved.Create, Saved.PlayerBase, Saved.Notify, Saved.Remove, SavedColor
end

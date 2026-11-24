-- Insert AI (sv_insert.lua): only your own, empty vehicle with a linked AIO controller, with a side, under the cap; PB
-- never removes an inserted vehicle (despawn and recycle release it).
return function(check, root)
	local saved = { Create = PB.Units.Create, PlayerBase = PB.PlayerBase, Notify = PB.NotifyPlayer, Remove = PB.Vehicles and PB.Vehicles.RemoveEnts }
	dofile(root .. "lua/pb/sv_insert.lua")
	local ins = PB.Insert
	local savedColor = Color
	Color = Color or function(r, g, b) return { r = r, g = g, b = b } end
	ins.MaxCV = { GetInt = function() return 2 end }
	local me, other = { Valid = true, IsPlayer = function() return true end, Nick = function() return "me" end, SteamID64 = function() return "1" end }, { Valid = true }
	local plate = { Valid = true }
	local function Part(owner, f)
		f = f or {}
		f.Valid = true
		f.CPPIGetOwner = function() return owner end
		return f
	end
	local ctrl = Part(me, { EntIndex = function() return 5 end })
	ctrl.GetTable = function(s) return s end
	ctrl.ACF_LiveData = { Baseplate = plate }
	local hull = Part(me)
	local con = { ents = { [ctrl] = true, [hull] = true }, entsbyclass = { acf_controller = { [ctrl] = true } } }
	for e in pairs(con.ents) do e.CFW_GetContraption = function() return con end end
	local ok, why = ins.Check(me, hull)
	check(ok == true, "insert: your own empty vehicle with a linked AIO controller is accepted (" .. tostring(why) .. ")")
	hull.CPPIGetOwner = function() return other end
	ok, why = ins.Check(me, hull)
	check(ok == false and why:find("own"), "insert: someone else's part refuses it")
	hull.CPPIGetOwner = function() return me end
	hull.GetDriver = function() return { Valid = true } end
	check(ins.Check(me, hull) == false, "insert: refused while someone sits in it")
	hull.GetDriver = nil
	ctrl.ACF_LiveData = { Baseplate = nil }
	check(ins.Check(me, hull) == false, "insert: refused without an AIO controller linked to a baseplate")
	ctrl.ACF_LiveData = { Baseplate = plate }
	-- Insert: needs a side; then a unit flagged as the player's.
	me.GetEyeTrace = function() return { Entity = hull } end
	PB.PlayerBase = function() return nil end
	ok, why = ins.Insert(me)
	check(ok == false and why:find("side"), "insert: refused until the player has joined a side")
	local made
	PB.PlayerBase = function() return { Valid = true } end
	PB.Units.Create = function(base, entry, entList, ctrls) made = setmetatable({ Entry = entry, Ents = entList, Alive = true, Base = base }, PB.Units.Meta) return made end
	ok = ins.Insert(me)
	check(ok == true and made.Inserted and made.Owner == me and made.Price == 0 and made.Entry.Inserted, "insert: the vehicle becomes an inserted unit owned by the player, worth nothing to refund")
	-- PB never removes it: despawn and recycle release it and clear PB's tag on every part.
	local removed = 0
	PB.Vehicles = PB.Vehicles or {}
	PB.Vehicles.RemoveEnts = function() removed = removed + 1 end
	PB.NotifyPlayer = function() end
	made.Shutdown = function(u) u.Alive = false end
	for _, e in ipairs(made.Ents) do e.PB_Unit = made end
	made:Despawn(0)
	check(removed == 0 and made.Alive == false and hull.PB_Unit == nil and ctrl.PB_Unit == nil, "insert: despawning an inserted vehicle removes nothing and hands it back")
	local m2 = setmetatable({ Inserted = true, Owner = me, Alive = true, Ents = {}, Shutdown = function(u) u.Alive = false end }, PB.Units.Meta)
	m2:Recycle()
	check(removed == 0 and m2.Alive == false, "insert: a stuck inserted vehicle is released, not recycled")
	-- Enlist: a copy of your vehicle joins the library (bases buy it); the insert cap does not apply; slots recycle oldest.
	local wasPlate = ctrl.ACF_LiveData.Baseplate
	plate.EntIndex, plate.GetPos = function() return 9 end, function() return Vector(0, 0, 50) end
	ins.MaxCV = { GetInt = function() return 0 end }
	check(ins.Check(me, hull) == false and ins.Check(me, hull, true) == true, "enlist: the insert cap does not block enlisting")
	check(ins.EnlistSlot({}, "1", 3) == 1, "enlist: first design takes slot 1")
	local lib = { [ins.EnlistPath("1", 1)] = { EnlistedAt = 5 }, [ins.EnlistPath("1", 2)] = { EnlistedAt = 2 }, [ins.EnlistPath("1", 3)] = { EnlistedAt = 9 } }
	check(ins.EnlistSlot(lib, "1", 3) == 2, "enlist: with every slot used the oldest design is replaced")
	local savedAD, savedFile, savedTrace, wrote, added = AdvDupe2, file, util.TraceLine, nil, nil
	AdvDupe2 = nil
	ok, why = ins.Enlist(me)
	check(ok == false and why:find("Duplicator"), "enlist: refused without AdvDupe2 on the server")
	local copied
	AdvDupe2 = { GenerateDupeStamp = function() return {} end, duplicator = { Copy = function(p, head, ents) copied = head ents[9] = { Class = "acf_controller" } end },
		Encode = function(tab, info, cb) cb("AD2F-data") end }
	file = { CreateDir = function() end, Write = function(p, d) wrote = { p, d } end, Exists = function() return true end }
	util.TraceLine = function() return { Hit = true, HitPos = Vector(0, 0, 0) } end
	local savedV = { Add = PB.Vehicles.Add, Library = PB.Vehicles.Library, Save = PB.Vehicles.Save, Decode = PB.Vehicles.Decode }
	PB.Vehicles.Library, PB.Vehicles.Save = {}, function() end
	PB.Vehicles.Add = function(path, name) added = name PB.Vehicles.Library[path] = { ID = path } return true end
	PB.Vehicles.Decode = function() return {} end
	ok, why = ins.Enlist(me)
	local e = PB.Vehicles.Library[ins.EnlistPath("1", 1)]
	check(ok == true and copied == plate and wrote and wrote[1] == ins.EnlistPath("1", 1) and wrote[2] == "AD2F-data", "enlist: copies from the baseplate and writes the dupe to the player's slot (" .. tostring(why) .. ")")
	check(e and e.EnlistedBy == "me" and e.EnlistedSID == "1" and added and added:find("me"), "enlist: the library entry names who enlisted it")
	-- Enlisting copies, encodes, writes and decodes a whole vehicle: one per player every ENLIST_COOL s, so a bound key
	-- cannot be used to lag the server.
	copied = nil
	ok, why = ins.Enlist(me)
	check(ok == false and copied == nil and tostring(why):find("Wait", 1, true) ~= nil, "enlist: a second enlist right away is refused before anything is copied")
	me.PB_EnlistAt = nil
	PB.Vehicles.Decode = function() return nil, "decode failed" end
	local removedId
	local savedRemove = PB.Vehicles.Remove
	PB.Vehicles.Remove = function(id) removedId = id end
	ok, why = ins.Enlist(me)
	check(ok == false and removedId and why:find("decode"), "enlist: a copy PB cannot read is dropped again")
	PB.Vehicles.Remove = savedRemove
	AdvDupe2, file, util.TraceLine = savedAD, savedFile, savedTrace
	PB.Vehicles.Add, PB.Vehicles.Library, PB.Vehicles.Save, PB.Vehicles.Decode = savedV.Add, savedV.Library, savedV.Save, savedV.Decode
	ctrl.ACF_LiveData.Baseplate = wasPlate
	PB.Units.Create, PB.PlayerBase, PB.NotifyPlayer, PB.Vehicles.RemoveEnts, Color = saved.Create, saved.PlayerBase, saved.Notify, saved.Remove, savedColor
end

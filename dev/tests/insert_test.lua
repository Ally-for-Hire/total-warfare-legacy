-- Insert AI (sv_insert.lua): only your own, empty vehicle with a linked AIO controller, with a side, under the cap; TW
-- never removes an inserted vehicle (despawn and recycle release it).
return function(check, root)
	local saved = { Create = TW.Units.Create, PlayerBase = TW.PlayerBase, Notify = TW.NotifyPlayer, Remove = TW.Vehicles and TW.Vehicles.RemoveEnts }
	dofile(root .. "lua/tw/sv_insert.lua")
	local ins = TW.Insert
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
	TW.PlayerBase = function() return nil end
	ok, why = ins.Insert(me)
	check(ok == false and why:find("side"), "insert: refused until the player has joined a side")
	local made
	TW.PlayerBase = function() return { Valid = true } end
	TW.Units.Create = function(base, entry, entList, ctrls) made = setmetatable({ Entry = entry, Ents = entList, Alive = true, Base = base }, TW.Units.Meta) return made end
	ok = ins.Insert(me)
	check(ok == true and made.Inserted and made.Owner == me and made.Price == 0 and made.Entry.Inserted, "insert: the vehicle becomes an inserted unit owned by the player, worth nothing to refund")
	-- TW never removes it: despawn and recycle release it and clear TW's tag on every part.
	local removed = 0
	TW.Vehicles = TW.Vehicles or {}
	TW.Vehicles.RemoveEnts = function() removed = removed + 1 end
	TW.NotifyPlayer = function() end
	made.Shutdown = function(u) u.Alive = false end
	for _, e in ipairs(made.Ents) do e.TW_Unit = made end
	made:Despawn(0)
	check(removed == 0 and made.Alive == false and hull.TW_Unit == nil and ctrl.TW_Unit == nil, "insert: despawning an inserted vehicle removes nothing and hands it back")
	local m2 = setmetatable({ Inserted = true, Owner = me, Alive = true, Ents = {}, Shutdown = function(u) u.Alive = false end }, TW.Units.Meta)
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
	local savedV = { Add = TW.Vehicles.Add, Library = TW.Vehicles.Library, Save = TW.Vehicles.Save, Decode = TW.Vehicles.Decode }
	TW.Vehicles.Library, TW.Vehicles.Save = {}, function() end
	TW.Vehicles.Add = function(path, name) added = name TW.Vehicles.Library[path] = { ID = path } return true end
	TW.Vehicles.Decode = function() return {} end
	ok, why = ins.Enlist(me)
	local e = TW.Vehicles.Library[ins.EnlistPath("1", 1)]
	check(ok == true and copied == plate and wrote and wrote[1] == ins.EnlistPath("1", 1) and wrote[2] == "AD2F-data", "enlist: copies from the baseplate and writes the dupe to the player's slot (" .. tostring(why) .. ")")
	check(e and e.EnlistedBy == "me" and e.EnlistedSID == "1" and added and added:find("me"), "enlist: the library entry names who enlisted it")
	-- Enlisting copies, encodes, writes and decodes a whole vehicle: one per player every ENLIST_COOL s, so a bound key
	-- cannot be used to lag the server.
	copied = nil
	ok, why = ins.Enlist(me)
	check(ok == false and copied == nil and tostring(why):find("Wait", 1, true) ~= nil, "enlist: a second enlist right away is refused before anything is copied")
	me.TW_EnlistAt = nil
	TW.Vehicles.Decode = function() return nil, "decode failed" end
	local removedId
	local savedRemove = TW.Vehicles.Remove
	TW.Vehicles.Remove = function(id) removedId = id end
	ok, why = ins.Enlist(me)
	check(ok == false and removedId and why:find("decode"), "enlist: a copy TW cannot read is dropped again")
	TW.Vehicles.Remove = savedRemove
	AdvDupe2, file, util.TraceLine = savedAD, savedFile, savedTrace
	TW.Vehicles.Add, TW.Vehicles.Library, TW.Vehicles.Save, TW.Vehicles.Decode = savedV.Add, savedV.Library, savedV.Save, savedV.Decode
	ctrl.ACF_LiveData.Baseplate = wasPlate
	TW.Units.Create, TW.PlayerBase, TW.NotifyPlayer, TW.Vehicles.RemoveEnts, Color = saved.Create, saved.PlayerBase, saved.Notify, saved.Remove, savedColor
end

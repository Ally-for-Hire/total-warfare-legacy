-- Doctrine arsenals, plate reading (sv_arsenal.lua, ARSENAL.md A4): every external plate of a box hull gets the right
-- facing in the baseplate frame, an inner plate is not external, and a real decoded chassis reads sensibly.
return function(check, root)
	dofile(root .. "lua/tw/sv_arsenal.lua")
	local ar = TW.Arsenal
	local function Plate(x, y, z, sx, sy, sz, ang)
		return { Class = "primitive_shape", DT = { PrimTYPE = "cube", PrimSIZE = Vector(sx, sy, sz) },
			PhysicsObjects = { [0] = { Pos = Vector(x, y, z), Angle = ang or { p = 0, y = 0, r = 0 } } },
			EntityMods = { ACF_ArmorMesh = { Materials = { "RHA" } } } }
	end
	-- A 200 x 100 x 60 box, its baseplate turned to face +y: so "front" is the +y face.
	local hull = { Entities = {
		front = Plate(0, 100, 30, 200, 4, 60), rear = Plate(0, -100, 30, 200, 4, 60),
		left = Plate(-100, 0, 30, 4, 200, 60), right = Plate(100, 0, 30, 4, 200, 60),
		top = Plate(0, 0, 60, 200, 200, 4), floor = Plate(0, 0, 0, 200, 200, 4),
		inner = Plate(0, 60, 30, 150, 4, 50),
		base = { Class = "acf_baseplate", PhysicsObjects = { [0] = { Pos = Vector(0, 0, 10), Angle = { p = 0, y = 90, r = 0 } } } },
	} }
	local got = {}
	for _, plate in ipairs(ar.Plates(hull)) do got[plate.Id] = plate end
	check(got.front and got.front.Facing == "Front" and got.rear.Facing == "Rear", "arsenal: front and rear plates face along the baseplate")
	check(got.left and got.left.Facing == "Side" and got.right.Facing == "Side", "arsenal: the side plates face sideways")
	check(got.top and got.top.Facing == "Top" and got.floor.Facing == "Bottom", "arsenal: the roof faces up, the floor down")
	local outer = true
	for _, id in ipairs({ "front", "rear", "left", "right", "top", "floor" }) do outer = outer and got[id].External end
	check(outer, "arsenal: every face of the box is external")
	check(got.inner and got.inner.External == false and got.inner.Facing == "Front", "arsenal: a plate behind the front plate is internal")
	check(got.front.Axis == 2 and got.front.Thickness == 4, "arsenal: a plate's normal is its thinnest axis")
	-- A turned plate: the same front plate yawed 90 degrees has its thin axis along local x.
	local turned = { Entities = { a = Plate(0, 100, 30, 4, 200, 60, { p = 0, y = 90, r = 0 }), b = Plate(0, -100, 30, 200, 4, 60) } }
	local tp = ar.Plates(turned)
	check(tp[1] and tp[1].Facing == "Side" and tp[1].Axis == 1 and tp[1].Normal.y > 0.99, "arsenal: a rotated plate reads its normal through its angle (no baseplate: forward is +x)")

	-- Thicken (A5): a yawed, clipped plate grows outward; its inner face and its clip plane stay where they were.
	local function Dot3(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
	local clipN = { x = 0.6, y = 0, z = 0.8 }
	local ent = Plate(50, 80, 30, 120, 6, 50, { p = 0, y = 30, r = 0 })
	ent.EntityMods.proper_clipping = { { Vector(clipN.x, clipN.y, clipN.z), 10, false, true } }
	ent.EntityMods.improved_clipping = { Normals = { Vector(clipN.x, clipN.y, clipN.z) }, Distances = { 10 } }
	ent.EntityMods.ACF_ArmorMesh.OriginalMass = 40
	ent.ACF_Volumetric_Mesh = { Convexes = {} }
	local box = { Entities = { p = ent, q = Plate(0, 0, 30, 20, 20, 20) } }
	local plate
	for _, each in ipairs(ar.Plates(box)) do if each.Id == "p" then plate = each end end
	local axes = { ar.Axes(ent.PhysicsObjects[0].Angle) }
	local function ToWorld(c, l) return { x = c.x + axes[1].x * l.x + axes[2].x * l.y + axes[3].x * l.z,
		y = c.y + axes[1].y * l.x + axes[2].y * l.y + axes[3].y * l.z, z = c.z + axes[1].z * l.x + axes[2].z * l.y + axes[3].z * l.z } end
	local function ToLocal(c, w) local d = { x = w.x - c.x, y = w.y - c.y, z = w.z - c.z } return { x = Dot3(d, axes[1]), y = Dot3(d, axes[2]), z = Dot3(d, axes[3]) } end
	local c0 = { x = ent.PhysicsObjects[0].Pos.x, y = ent.PhysicsObjects[0].Pos.y, z = ent.PhysicsObjects[0].Pos.z }
	local n = plate.Normal
	local inner0 = { x = c0.x - n.x * 3, y = c0.y - n.y * 3, z = c0.z - n.z * 3 }
	local onClip = ToWorld(c0, { x = 10 / 0.6, y = 2, z = 0 }) -- local (10/0.6, 2, 0): 0.6 * 16.67 = 10, on the plane
	local grow = ar.Thicken(ent, plate, 1.5)
	local c1 = ent.PhysicsObjects[0].Pos
	local inner1 = { x = c1.x - n.x * 4.5, y = c1.y - n.y * 4.5, z = c1.z - n.z * 4.5 }
	check(math.abs(grow - 3) < 1e-6 and math.abs(ent.DT.PrimSIZE.y - 9) < 1e-6, "arsenal thicken: the thin size grows by the factor")
	check(math.abs(inner1.x - inner0.x) + math.abs(inner1.y - inner0.y) + math.abs(inner1.z - inner0.z) < 1e-6, "arsenal thicken: the inner face stays where it was")
	local l1 = ToLocal(c1, onClip)
	local d1 = ent.EntityMods.proper_clipping[1][2]
	check(math.abs(Dot3(clipN, l1) - d1) < 1e-6 and math.abs(ent.EntityMods.improved_clipping.Distances[1] - d1) < 1e-6, "arsenal thicken: the clip plane stays where it was")
	check(ent.EntityMods.ACF_ArmorMesh.OriginalMass == 60 and ent.ACF_Volumetric_Mesh == nil, "arsenal thicken: mass scales and the stale mesh is dropped")
	local fresh = Plate(0, 0, 0, 100, 10, 50)
	check(math.abs(ar.Thicken(fresh, { Axis = 2, Normal = { x = 0, y = 1, z = 0 } }, 9) - 6) < 1e-6, "arsenal thicken: the factor is clamped to its range")

	-- The arsenal (A8): seeds follow the doctrine, 1000 mutations stay in bounds, a corrupt file is an empty arsenal.
	local rng = 12345
	local function Rand() rng = (rng * 1103515245 + 12345) % 2147483648 return rng / 2147483648 end
	local raider, hunter = ar.Seed("raider", Rand), ar.Seed("hunter", Rand)
	check(raider.Side < 1 and hunter.Front > 1.2, "arsenal seed: raiders strip armour, hunters thicken the front")
	local g, inside = ar.Seed("standard", Rand), true
	for _ = 1, 1000 do
		g = ar.Mutate(g, Rand, 3)
		for _, facing in ipairs(ar.FACINGS) do inside = inside and g[facing] >= ar.THICK_MIN and g[facing] <= ar.THICK_MAX end
	end
	check(inside, "arsenal mutate: genes stay in bounds over 1000 mutations")
	check(next(ar.Validate("garbage")) == nil and next(ar.Validate({ nonsense = { 1, 2 } })) == nil, "arsenal file: a corrupt arsenal loads as empty")
	local long = {}
	for i = 1, 40 do long[i] = { Chassis = "acf:pack/tank" .. i, Genome = { Front = 9 }, N = i } end
	long[2].Chassis = long[1].Chassis -- one design per chassis
	table.insert(long, 1, { Chassis = "bad#id", Genome = {} })
	local kept = ar.Validate({ hunter = long, raider = { { Chassis = "x", Genome = { Front = "thick" } } } })
	check(#kept.hunter == ar.SIZE and kept.hunter[1].Genome.Front == ar.THICK_MAX and #kept.raider == 0, "arsenal file: designs capped, genes clamped, bad ones dropped")

	-- Publishing: every designing doctrine gets a design per chassis; designs copy the chassis' metadata, are judged by it
	-- (Enabled false) and are replaced, not piled up, on the next publish.
	local lib = { tank = { ID = "tank", Name = "Tank", Type = "MBT", MetaCost = 900, Enabled = true }, jeep = { ID = "jeep", Name = "Jeep", Enabled = false } }
	local book = {}
	check(ar.Fill(book, { "jeep", "tank" }, Rand) and not ar.Fill(book, { "jeep", "tank" }, Rand), "arsenal fill: seeds once per doctrine and chassis")
	check(#book.hunter == 2 and book.standard == nil, "arsenal fill: standard designs nothing")
	local count = ar.Publish(lib, book)
	local design = lib["tank#hunter#1"]
	check(count == 6 and design and design.Designed and design.Type == "MBT" and design.MetaCost == 900 and design.Enabled == false and design.Doctrine == "hunter",
		"arsenal publish: a design per doctrine and chassis, metadata copied")
	lib.jeep = nil
	check(ar.Publish(lib, book) == 3 and lib["jeep#raider#1"] == nil, "arsenal publish: republishing replaces designs and drops a gone chassis")

	-- Evolution (A9): a doctrine losing to side hits raises Side over a few rounds; hunters keep their front; raiders
	-- never armour past 1.
	check(ar.FacingOf(1, 0, 0) == "Front" and ar.FacingOf(-0.9, 0.3, 0) == "Rear" and ar.FacingOf(0.2, -0.9, 0.1) == "Side" and ar.FacingOf(0.3, 0, 0.9) == "Top",
		"arsenal facing: a shot is classed by where it came from")
	local designs = { { Chassis = "tank", Genome = ar.Seed("hunter", Rand), N = 1 } }
	local side0, front0 = designs[1].Genome.Side, designs[1].Genome.Front
	for _ = 1, 4 do
		local record = {}
		for _ = 1, 6 do ar.RecordDeath(record, "hunter", { Side = 3, Front = 1 }) end
		check(ar.Evolve(designs, "hunter", record.hunter, Rand) == "Side", "arsenal evolve: side deaths direct the step to Side")
	end
	check(designs[1].Genome.Side > side0 + 0.2 and designs[1].Genome.Front >= 1.2 and designs[1].Genome.Front < front0 and designs[1].N == 5,
		"arsenal evolve: Side rises over rounds, Front pays but keeps the hunter bound")
	local raid = { { Chassis = "jeep", Genome = ar.Seed("raider", Rand), N = 1 } }
	for _ = 1, 10 do ar.Evolve(raid, "raider", { Deaths = 1, Top = 1 }, Rand) end
	check(raid[1].Genome.Top <= 1, "arsenal evolve: raiders stay inside their bounds")
	local mixed = { { Chassis = "x", Genome = { Front = 1, Side = 1, Rear = 1, Top = 1 }, N = 1 } }
	-- The ammo gene (A6): crates follow the kinetic share by stage; a gun with one class and HE crates are untouched.
	local function Crate(gun, ammoType, stage) return { Class = "acf_ammo", ACF_UserData = { Weapon = { Type = gun }, AmmoType = { Type = "ACF.Ammunition." .. ammoType }, AmmoStage = stage } } end
	local ammoDupe = { Entities = { Crate("ACF.Guns.Cannon", "APFSDS", 1), Crate("ACF.Guns.Cannon", "HEAT", 1), Crate("ACF.Guns.Cannon", "HE", 3),
		Crate("ACF.Guns.Autocannon", "APHE", 4), { Class = "acf_gun" } } }
	local function Stage(i) return ammoDupe.Entities[i].ACF_UserData.AmmoStage end
	check(ar.SetAmmo(ammoDupe, 0.2) == 1 and Stage(1) == 2 and Stage(2) == 1 and Stage(3) == 3 and Stage(4) == 4, "arsenal ammo: a low kinetic share loads HEAT first")
	check(ar.SetAmmo(ammoDupe, 0.9) == 2 and Stage(1) == 1 and Stage(2) == 2 and Stage(4) == 4, "arsenal ammo: a high share loads kinetic first; a one-class gun is untouched")
	check(ar.AmmoClass("ACF.Ammunition.Smoke") == nil and ar.AmmoClass("HEATFS") == "CE", "arsenal ammo: classes by type name")
	local carried = ar.Mutate({ Front = 1, Ammo = 0.6 }, Rand)
	check(carried.Ammo and carried.Ammo >= 0 and carried.Ammo <= 1 and ar.Seed("raider", Rand).Ammo < 0.5 and ar.Seed("hunter", Rand).Ammo > 0.5, "arsenal ammo: seeds by doctrine, carried through mutation")
	check(not ar.ValidGenome({ Ammo = 2 }) and ar.Validate({ hunter = { { Chassis = "t", Genome = { Ammo = 0.4 } } } }).hunter[1].Genome.Ammo == 0.4, "arsenal ammo: out-of-range gene rejected, a good one kept")
	local dryList = { { Chassis = "t", Genome = { Front = 1.3, Side = 1, Rear = 1, Top = 1, Ammo = 0.8 }, N = 1 } }
	local dryRec = {}
	for _ = 1, 4 do ar.RecordDeath(dryRec, "hunter", nil, true) end
	local _, _, swapped = ar.Evolve(dryList, "hunter", dryRec.hunter, Rand)
	check(swapped and dryList[1].Genome.Ammo < 0.8 - 0.1, "arsenal ammo: dying without kills steps toward the other class")

	-- The material gene (A5): RHA convexes of a facing's plates change; other materials stay; HEAT deaths bring NERA,
	-- kinetic deaths on NERA bring HHRHA (raiders: back to RHA); files cannot smuggle a forbidden material.
	local plateEnt = { EntityMods = { ACF_ArmorMesh = { OriginalMass = 40, Materials = { "RHA", "Textolite", "RHA" } } }, ACF_Volumetric_Mesh = {} }
	check(ar.SetMaterial(plateEnt, "NERA") == 2 and plateEnt.EntityMods.ACF_ArmorMesh.Materials[2] == "Textolite" and plateEnt.ACF_Volumetric_Mesh == nil,
		"arsenal material: RHA convexes change, a chosen material stays, the mesh rebuilds")
	check(ar.SetMaterial(plateEnt, "DU") == 0 and not ar.ValidGenome({ Mat = { Front = "DU" } }) and ar.ValidGenome({ Mat = { Side = "NERA" } }),
		"arsenal material: only the offered materials")
	local matList = { { Chassis = "t", Genome = { Front = 1.3, Side = 1, Rear = 1, Top = 1, Ammo = 0.7 }, N = 1 } }
	local heatRec = {}
	for _ = 1, 6 do ar.RecordDeath(heatRec, "hunter", { Side = 4, Front = 1, CE = { Side = 4 } }) end
	local _, _, _, newMat = ar.Evolve(matList, "hunter", heatRec.hunter, Rand)
	check(newMat == "NERA" and matList[1].Genome.Mat.Side == "NERA", "arsenal material: side deaths to HEAT reface the sides in NERA")
	local keRec = {}
	for _ = 1, 6 do ar.RecordDeath(keRec, "hunter", { Side = 4 }) end
	_, _, _, newMat = ar.Evolve(matList, "hunter", keRec.hunter, Rand)
	check(newMat == "HHRHA" and matList[1].Genome.Mat.Side == "HHRHA", "arsenal material: kinetic deaths on NERA bring maraging steel")
	_, _, _, newMat = ar.Evolve(matList, "hunter", keRec.hunter, Rand)
	check(newMat == nil and matList[1].Genome.Mat.Side == "HHRHA", "arsenal material: steel stays until HEAT returns")
	local raidList = { { Chassis = "j", Genome = { Front = 0.8, Side = 0.7, Rear = 0.7, Top = 0.8, Ammo = 0.3, Mat = { Side = "NERA" } }, N = 1 } }
	_, _, _, newMat = ar.Evolve(raidList, "raider", keRec.hunter, Rand)
	check(newMat == "RHA" and raidList[1].Genome.Mat.Side == nil, "arsenal material: raiders fall back to plain steel")
	check(ar.Validate({ raider = { { Chassis = "j", Genome = { Mat = { Front = "HHRHA", Side = "NERA" } } } } }).raider[1].Genome.Mat.Front == nil,
		"arsenal material: a file cannot give raiders steel they may not use")
	check(ar.MaterialText(matList) == ", sides HHRHA", "arsenal material: the side-row text names the material")

	local Legal = dofile(root .. "dev/tests/dupe_legal.lua")
	-- Legality faults, one of each, on a made-up dupe.
	local function Ent(class, parent, alpha, mods)
		mods = mods or {}
		mods.colour = { Color = { a = alpha }, RenderMode = 4 }
		return { Class = class, BuildDupeInfo = { DupeParentID = parent }, EntityMods = mods }
	end
	local bad = { Entities = { [1] = Ent("acf_baseplate", nil, 255), [2] = Ent("prop_physics", nil, 255), [3] = Ent("prop_physics", nil, 255, { MakeSphericalCollisions = {} }),
		[4] = Ent("primitive_shape", 1, 255, { ACF_ArmorMesh = { Materials = { "RHA", "Default" } } }), [5] = Ent("prop_physics", 1, 0) },
		Constraints = { { Type = "Weld", Entity = { { Index = 5 }, { Index = 1 } } } } }
	local found = {}
	for _, fault in ipairs(Legal(bad)) do found[fault.Test] = (found[fault.Test] or 0) + 1 end
	check(found.PhysicalVisibility == 1 and found.ParentedVisibility == 1 and found.Unarmored == 1 and found.ParentedConstraints == 1 and found.P2MController == 1,
		"arsenal legal: visible physical prop (wheels exempt), visible parented plate, Default armour, parented and welded, no prop2mesh")
	for i = 6, 20 do bad.Entities[i] = Ent("prop_physics", nil, 0) end
	found = {}
	for _, fault in ipairs(Legal(bad)) do found[fault.Test] = true end
	check(found.PhysicalCount, "arsenal legal: more than 11 physical entities")

	-- Builder credit: what killed it and from which side, most hits first.
	local report = ar.DeathReport("T-85M", { Side = 5, Left = 4, Right = 1, Front = 2, CE = {} }, "Y-266 G", "HEAT")
	check(report == "T-85M died after 7 hits: 4 from the left side, 2 front, 1 from the right side; finished by Y-266 G with HEAT.", "credit: " .. report)
	check(ar.DeathReport("Jeep", nil, nil, nil) == "Jeep died without a recorded hit.", "credit: a death without hits still reads")
	check(ar.DeathReport("Tank", { Top = 1 }, "Mortar", nil) == "Tank died after 1 hit: 1 roof; finished by Mortar.", "credit: one hit, no known round")

	ar.LastChange.hunter = "sides up after 6 losses"
	local summary = ar.Summary({ hunter = designs }, "hunter")
	check(summary and summary:find("hunter arsenal mk5", 1, true) and summary:find("sides up after 6 losses", 1, true) and ar.Summary({}, "standard") == nil,
		"arsenal summary: mark, averages and the last change in one line")
	ar.LastChange.hunter = nil
	check(ar.Evolve(mixed, "standard", { Deaths = 4, Front = 1, Side = 1, Rear = 1, Top = 1 }, Rand) == nil, "arsenal evolve: spread-out deaths take no directed step")

	local load = loadfile(root .. "dev/tests/fixtures/norinco_ground__lt85.oracle.txt")
	local ok, dupe = pcall(load)
	if ok and dupe then
		local plates, faces, ext = ar.Plates(dupe), {}, 0
		for _, plate in ipairs(plates) do faces[plate.Facing] = (faces[plate.Facing] or 0) + 1 if plate.External then ext = ext + 1 end end
		check(#plates > 0 and ext > 0 and ext < #plates + 1, "arsenal: a real chassis has plates, some external (" .. #plates .. " plates, " .. ext .. " external)")
		check((faces.Front or 0) > 0 and (faces.Side or 0) > 0, "arsenal: a real chassis has front and side plates")
		local grown = 0
		for _, plate in ipairs(plates) do if plate.External then grown = grown + ar.Thicken(dupe.Entities[plate.Id], plate, 1.3) end end
		check(grown > 0, "arsenal thicken: every external plate of a real chassis thickens")
		-- Designs (A7): an edited copy; the chassis cache is untouched.
		local chassisDupe = load()
		local front
		for _, plate in ipairs(ar.Plates(chassisDupe)) do if plate.External and plate.Facing == "Front" then front = plate break end end
		local before = chassisDupe.Entities[front.Id].DT.PrimSIZE[({ "x", "y", "z" })[front.Axis]]
		local cache = { Dupe = chassisDupe, Footprint = 200 }
		local design = ar.Design(cache, { Front = 1.5, Side = 0.8 })
		local after = design.Dupe.Entities[front.Id].DT.PrimSIZE[({ "x", "y", "z" })[front.Axis]]
		check(design.Changed > 0 and math.abs(after - before * 1.5) < 1e-6 and design.Footprint == 200, "arsenal design: the design's copy is edited, its other fields kept")
		check(cache.Dupe == chassisDupe and chassisDupe.Entities[front.Id].DT.PrimSIZE[({ "x", "y", "z" })[front.Axis]] == before, "arsenal design: the chassis is untouched")
		local loop = { Name = "a" }
		loop.Self, loop.Shared = loop, { 1 }
		loop.Again = loop.Shared
		local copied = ar.Copy(loop)
		check(copied ~= loop and copied.Self == copied and copied.Again == copied.Shared and copied.Shared ~= loop.Shared, "arsenal copy: cycles and shared tables keep their shape (a live decode has both)")
		local bad = ar.Design(cache, { Front = "thick" })
		check(bad.Fallback and bad.Dupe == chassisDupe, "arsenal design: a bad genome fields the unedited chassis")
		local vsrc = io.open(root .. "lua/tw/sv_vehicles.lua"):read("*a")
		check(vsrc:find("entry.Designed and entry.Chassis", 1, true) ~= nil, "arsenal design: V.Decode decodes a design from its chassis")
		-- Legality (A11 step 1): the public tracked chassis passes ACF's dupe-level paste tests, and so does every design of it.
		check(#Legal(load()) == 0, "arsenal legal: the public lt85 passes ACF's dupe-level paste tests")
		local legalDesign = ar.Design({ Dupe = load() }, { Front = 1.6, Side = 0.6, Mat = { Side = "NERA" }, Ammo = 0.2 })
		check(#Legal(legalDesign.Dupe) == 0, "arsenal legal: a design of a legal chassis stays legal")
	else
		check(false, "arsenal: the lt85 fixture loads (" .. tostring(dupe) .. ")")
	end
	-- a doctrine's evolution is told through the one voice (sv_voice.lua), which holds its words
	local provider = io.open(root .. "lua/tw/sv_acf_provider.lua", "rb"):read("*a")
	check(provider:find('TW.Tell("doctrine_evolved"', 1, true) and not provider:find("TW.Notify(line", 1, true) and not provider:find("engineers %s", 1, true),
		"arsenal: an evolution is told as doctrine_evolved; its words live in the voice")
end

-- tw_structure against the engine: one frozen entity whose convexes are the standing pieces. A trace down onto each
-- piece hits the entity and names that piece; a trace through the gap between pieces misses it (the convexes collide,
-- not a box around them); a broken piece is gone from the physics after a rebuild; the entity is a registered work;
-- soldiers' routes over floors mapped before it was built go round it until it is removed; and damage, from the
-- engine or from ACF, breaks the piece it reaches; the client's snapshot (kind, stage, broken pieces) follows the data.
local GAP_X = { -100, 100 }
local PIECE_X = { -200, 0, 200 }
-- The live route graph's fields, saved and put back around a case that floods its own small graph.
local ROUTE_FIELDS = { "Pos", "Adj", "Col", "Cols", "Count", "Spacing", "Kinds", "Piece", "Source", "Gen", "Ready" }
local PATCH = 640 -- half size of the ground patch that case maps

local function Slabs(spot)
	local pieces = {}
	for i, x in ipairs(PIECE_X) do pieces[i] = { X = x, Y = 0, Z = 60, HX = 60, HY = 60, HZ = 20, Stage = i + 1 } end
	return TW.Structure.New({ Kind = "test", Cost = 100, X = spot.x, Y = spot.y, Z = spot.z, Yaw = 0, Pieces = pieces })
end

local function Down(spot, x)
	return util.TraceLine({ start = spot + Vector(x, 0, 400), endpos = spot + Vector(x, 0, 10), mask = MASK_SOLID })
end

-- A finished three-slab structure at Spot, tracked for cleanup.
local function Spawned(state, spot)
	local st = Slabs(spot)
	TW.Structure.Work(st, 1e6)
	local ent = ents.Create("tw_structure")
	ent:SetStructure(st)
	ent:Spawn()
	return TWTest.Track(state, ent)
end

return {
	groupName = "TW: Structure",

	afterEach = TWTest.Cleanup,

	cases = {
		{
			name = "Traces hit the right piece, pass the gaps, and pass a broken piece after a rebuild",
			when = function() return scripted_ents.GetStored("tw_structure") ~= nil and TW.Structure ~= nil end,
			async = true,
			coroutine = true,
			timeout = 6,
			func = function(state)
				TWTest.WaitForReady()
				local spot = TWTest.Spot()
				local st = Slabs(spot)
				TW.Structure.Work(st, 1e6)
				local ent = ents.Create("tw_structure")
				ent:SetStructure(st)
				ent:Spawn()
				TWTest.Track(state, ent)
				expect(IsValid(ent)).to.beTrue()
				local phys = ent:GetPhysicsObject()
				expect(IsValid(phys)).to.beTrue()
				expect(phys:IsMotionEnabled()).to.beFalse()
				expect(#phys:GetMeshConvexes()).to.equal(#PIECE_X)
				local work = TW.Works and TW.Works.ByEnt[ent]
				expect(work ~= nil and work.Kind == "structure").to.beTrue()
				-- Nothing may move, copy or tool it: its pieces and route block live at the data's position.
				expect(ent.PhysgunDisabled == true and ent.DoNotDuplicate == true and ent:CanTool() == false).to.beTrue()
				expect(TW.IsWarEntity(ent)).to.beTrue()
				-- The client's snapshot (network vars) mirrors the data.
				expect(ent:GetKind()).to.equal("test")
				expect(ent:GetStage()).to.equal(st.Stage)
				expect(ent:GetBrokenLo()).to.equal(0)
				TWTest.WaitTicks(2)

				for i, x in ipairs(PIECE_X) do
					local tr = Down(spot, x)
					expect(tr.Entity).to.equal(ent)
					expect(ent:PieceAt(tr.HitPos)).to.equal(i)
				end
				for _, x in ipairs(GAP_X) do expect(Down(spot, x).Entity).notTo.equal(ent) end

				expect(TW.Structure.Damage(st, 3, 1e9)).to.equal("stage")
				expect(ent:Rebuild()).to.beTrue()
				expect(ent:GetStage()).to.equal(st.Stage)
				expect(ent:GetBrokenLo()).to.equal(4) -- piece 3 broken: bit 2
				TWTest.WaitTicks(2)
				expect(Down(spot, PIECE_X[3]).Entity).notTo.equal(ent)
				expect(ent:PieceAt(Down(spot, PIECE_X[1]).HitPos)).to.equal(1)
				done()
			end,
		},
		{
			name = "A pillbox's slit passes a trace and a soldier's body through the door, and its sill and roof stop one",
			when = function() return scripted_ents.GetStored("tw_structure") ~= nil and TW.Kits ~= nil and TW.Kits.FIELD_MODULES ~= nil and TW.Kits.FIELD_MODULES.pill ~= nil end,
			async = true,
			coroutine = true,
			timeout = 6,
			func = function(state)
				TWTest.WaitForReady()
				local spot = TWTest.Spot()
				local pieces = {}
				for i, part in ipairs(TW.Kits.FIELD_MODULES.pill.Parts) do
					local z = part.Z or 0
					pieces[i] = { X = part.X, Y = part.Y, Z = z + part.Box[3] / 2, HX = part.Box[1] / 2, HY = part.Box[2] / 2, HZ = part.Box[3] / 2, Stage = part.Stage }
				end
				local st = TW.Structure.New({ Kind = "test", Cost = 100, X = spot.x, Y = spot.y, Z = spot.z, Yaw = 0, Pieces = pieces })
				TW.Structure.Work(st, 1e6)
				local ent = ents.Create("tw_structure")
				ent:SetStructure(st)
				ent:Spawn()
				TWTest.Track(state, ent)
				TWTest.WaitTicks(2)
				local function Across(z, fromY, toY) return util.TraceLine({ start = spot + Vector(0, fromY, z), endpos = spot + Vector(0, toY, z), mask = MASK_SOLID }) end
				expect(Across(60, 100, -100).Entity).notTo.equal(ent) -- out through the slit and in again: no hit on the way
				expect(Across(60, -100, 100).Entity).notTo.equal(ent)
				expect(Across(30, 100, 0).Entity).to.equal(ent)
				expect(Across(96, 100, 0).Entity).to.equal(ent)
				local door = util.TraceHull({ start = spot + Vector(100, 0, 2), endpos = spot + Vector(0, 0, 2), mins = Vector(-13, -13, 0), maxs = Vector(13, 13, 72), mask = MASK_SOLID })
				expect(door.Entity).notTo.equal(ent)
				done()
			end,
		},
		{
			name = "A finished pillbox stands a door in its gap that a trace meets and opening clears, and lays its ladder into the route map",
			when = function() return scripted_ents.GetStored("tw_structure") ~= nil and TW.Kits ~= nil and TW.Kits.FIELD_MODULES ~= nil and TW.Kits.FIELD_MODULES.pill ~= nil and TW.Ways ~= nil and TW.Ways.SetBuilt ~= nil end,
			async = true,
			coroutine = true,
			timeout = 8,
			func = function(state)
				TWTest.WaitForReady()
				local spot = TWTest.Spot()
				local mod, pieces = TW.Kits.FIELD_MODULES.pill, {}
				for i, part in ipairs(mod.Parts) do
					pieces[i] = { X = part.X, Y = part.Y, Z = (part.Z or 0) + part.Box[3] / 2, HX = part.Box[1] / 2, HY = part.Box[2] / 2, HZ = part.Box[3] / 2, Stage = part.Stage, Role = part.Role }
				end
				local st = TW.Structure.New({ Kind = "test", Cost = 100, X = spot.x, Y = spot.y, Z = spot.z, Yaw = 0, Pieces = pieces, Doors = mod.Doors })
				local ent = ents.Create("tw_structure")
				ent:SetStructure(st)
				ent:Spawn()
				TWTest.Track(state, ent)
				expect(ent.TW_DoorEnts).to.beNil() -- a plan has no door
				TW.Structure.Work(st, 1e6)
				expect(ent:Rebuild()).to.beTrue()
				TWTest.WaitTicks(2)
				expect(#(ent.TW_DoorEnts or {}) >= 1).to.beTrue()
				for _, leaf in ipairs(ent.TW_DoorEnts) do expect(leaf:GetClass()).to.equal("prop_door_rotating") end
				local gap = spot + Vector(46, 0, 40)
				local function Through() return util.TraceLine({ start = gap + Vector(60, 0, 0), endpos = gap - Vector(60, 0, 0), mask = MASK_SOLID }) end
				expect(IsValid(Through().Entity) and Through().Entity:GetClass() == "prop_door_rotating").to.beTrue()
				for _, leaf in ipairs(ent.TW_DoorEnts) do leaf:Fire("Open") end
				TWTest.WaitTicks(150)
				expect(Through().Entity).notTo.equal(ent.TW_DoorEnts[1])
				expect(#(TW.Ways.Built[ent] or {})).to.equal(1)
				local doors = ent.TW_DoorEnts
				ent:Remove()
				TWTest.WaitTicks(2)
				expect(TW.Ways.Built[ent]).to.beNil()
				for _, leaf in ipairs(doors) do expect(IsValid(leaf)).to.beFalse() end
				done()
			end,
		},
		{
			name = "Soldiers' routes go round a structure built after the floors were mapped, and through once it is gone",
			when = function() return scripted_ents.GetStored("tw_structure") ~= nil and TW.Ways ~= nil and TW.Ways.Block ~= nil end,
			async = true,
			coroutine = true,
			timeout = 20,
			func = function(state)
				TWTest.WaitForReady()
				local ways, spot = TW.Ways, TWTest.Spot()
				local saved = {}
				for _, k in ipairs(ROUTE_FIELDS) do saved[k] = ways[k] end
				state.RestoreWays = function()
					for _, k in ipairs(ROUTE_FIELDS) do ways[k] = saved[k] end
					ways.Cache, ways.CacheN = {}, 0
					ways.Reblock()
				end
				-- The real ground, cut to a patch round the spot so the flood stays small.
				local engine, patch = ways.EngineWorld(), {}
				for k, fn in pairs(engine) do patch[k] = fn end
				function patch.Ground(x, y, top, bottom)
					if math.abs(x - spot.x) > PATCH or math.abs(y - spot.y) > PATCH then return nil end
					return engine.Ground(x, y, top, bottom)
				end
				ways.Adopt(ways.Flood(patch, { spot + Vector(0, 0, 8) }, 40), "test")
				local from, to = ways.Nearest(spot + Vector(-500, 0, 0)), ways.Nearest(spot + Vector(500, 0, 0))
				expect(from ~= nil and to ~= nil).to.beTrue()
				local function Through(steps)
					for _, s in ipairs(steps) do if math.abs(s.x - spot.x) < 100 and math.abs(s.y - spot.y) < 200 then return true end end
					return false
				end
				local open = ways.Find(from, to)
				expect(open ~= nil and Through(open)).to.beTrue()

				local st = TW.Structure.New({ Kind = "test", Cost = 100, X = spot.x, Y = spot.y, Z = spot.z, Yaw = 0,
					Pieces = { { X = 0, Y = 0, Z = 60, HX = 100, HY = 200, HZ = 60, Stage = 2 } } })
				TW.Structure.Work(st, 1e6)
				local ent = ents.Create("tw_structure")
				ent:SetStructure(st)
				ent:Spawn()
				TWTest.Track(state, ent)
				local round = ways.Find(from, to)
				expect(round ~= nil).to.beTrue()
				expect(Through(round)).to.beFalse()
				ent:Remove() -- OnRemove (the unblock) runs at the end of the frame
				TWTest.WaitTicks(2)
				expect(Through(ways.Find(from, to))).to.beTrue()
				state.RestoreWays()
				done()
			end,
			cleanup = function(state) if state.RestoreWays then state.RestoreWays() end end,
		},
		{
			name = "Engine damage breaks the piece it lands on; a broken foundation is a ruin the registry loses as wrecked",
			when = function() return scripted_ents.GetStored("tw_structure") ~= nil and TW.Structure ~= nil end,
			async = true,
			coroutine = true,
			timeout = 6,
			func = function(state)
				TWTest.WaitForReady()
				local spot = TWTest.Spot()
				local ent = Spawned(state, spot)
				local st = ent:GetStructure()
				local lost
				hook.Add("TW_WorkLost", "TWTest_StructureLost", function(work, why) if work.Ent == ent then lost = why end end)
				state.Unhook = function() hook.Remove("TW_WorkLost", "TWTest_StructureLost") end
				local function Shoot(x, z, amount)
					local dmg = DamageInfo()
					dmg:SetDamage(amount) dmg:SetDamageType(DMG_BULLET) dmg:SetAttacker(game.GetWorld()) dmg:SetInflictor(game.GetWorld())
					dmg:SetDamagePosition(spot + Vector(x, 0, z))
					ent:TakeDamageInfo(dmg)
				end
				Shoot(PIECE_X[3], 80, 1e6) -- the top of the stage-4 slab
				expect(st.Stage).to.equal(3)
				expect(Down(spot, PIECE_X[3]).Entity).notTo.equal(ent)
				Shoot(PIECE_X[2], 600, 1e6) -- far above everything: out of reach
				expect(st.Stage).to.equal(3)
				Shoot(PIECE_X[1], 80, 1e6) -- the foundation slab
				expect(st.Stage).to.equal(0)
				expect(lost).to.equal("wrecked")
				TWTest.WaitTicks(2)
				expect(IsValid(ent)).to.beFalse()
				state.Unhook()
				done()
			end,
			cleanup = function(state) if state.Unhook then state.Unhook() end end,
		},
		{
			name = "ACF damage breaks the piece at its hit position and never kills the entity itself",
			when = function()
				return scripted_ents.GetStored("tw_structure") ~= nil and ACF ~= nil and ACF.Damage ~= nil and ACF.Damage.Objects ~= nil
			end,
			async = true,
			coroutine = true,
			timeout = 6,
			func = function(state)
				TWTest.WaitForReady()
				local spot = TWTest.Spot()
				local ent = Spawned(state, spot)
				local st = ent:GetStructure()
				expect(ACF.Check(ent)).to.equal("Prop")
				-- ACF's damage permissions ask a prop-protection addon (CPPI) for the owner; this clone has none. Answer as one
				-- does for a world-owned entity: no owner.
				if not ent.CPPIGetOwner then ent.CPPIGetOwner = function() return NULL end end
				TWTest.WaitTicks(2)
				-- ACF meshes only its own entities and a fixed class list: no convex hits here, so the hit position decides.
				expect(ent.ACF_Volumetric_Mesh).to.beNil()
				local objects, world = ACF.Damage.Objects, game.GetWorld()
				local result = objects.DamageResult(10, 100, 10, 0, 1, 1)
				result:SetDamage(1e6)
				local at = spot + Vector(PIECE_X[3], 0, 80) -- the top of the stage-4 slab
				local info = objects.DamageInfo(world, world, DMG_BULLET, at + Vector(0, 0, 200), at)
				local hitRes = ACF.Damage.dealDamage(ent, result, info)
				expect(hitRes.Kill).to.beFalse()
				expect(st.Stage).to.equal(3)
				expect(IsValid(ent)).to.beTrue()
				done()
			end,
		},
	},
}

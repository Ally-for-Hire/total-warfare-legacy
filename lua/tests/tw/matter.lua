-- TW.Matter against the engine: what util.GetSurfaceData, util.GetModelInfo, real traces and (when present) ACF answer.
-- The headless test (dev/tests/matter_test.lua) scripts these answers; this spec checks the scripts match the engine.
-- GLuaTest runs a case only when `when` returns the boolean true, so each guard ends in a comparison.
local function Ready() return TW ~= nil and TW.Matter ~= nil and TW.Matter.Stop ~= nil and TW.Matter.Object ~= nil end
local DRUM = "models/props_c17/oildrum001_explosive.mdl"
local GASCAN = "models/props_junk/gascan001a.mdl"
local CRATE = "models/props_junk/wood_crate001a.mdl"

-- The engine's own explosion numbers for a spawned prop: its save table carries ExplodeDamage and ExplodeRadius.
local function Engine(ent)
	local save = ent:GetSaveTable()
	return save.ExplodeDamage, save.ExplodeRadius
end

return {
	groupName = "TW: Matter",
	afterEach = TWTest.Cleanup,

	cases = {
		{
			name = "A surface stops what ACF's own world rule says, within its random roll",
			when = function() return Ready() and ACF ~= nil and ACF.Ballistics ~= nil and ACF.Ballistics.GetPenetrationSetup ~= nil end,
			func = function()
				local spot = TWTest.Spot()
				local down = util.TraceLine({ start = spot + Vector(0, 0, 50), endpos = spot - Vector(0, 0, 50), mask = MASK_SOLID_BRUSHONLY })
				expect(down.Hit).to.beTrue()
				local bullet = { PredictionID = "tw_matter", WorldHits = 0, Flight = Vector(0, 0, -1), GetPenetration = function() return 100 end }
				local density = ACF.Ballistics.GetPenetrationSetup(bullet, down) -- RHA per unit of length, 0.9 to 1.1 of the rule
				local mine = TW.Matter.RHAPerUnit(util.GetSurfaceData(down.SurfaceProps).density) / ACF.InchToMm
				expect(density / mine > 0.9 and density / mine < 1.1).to.beTrue()
			end,
		},
		{
			name = "A line down into the ground is stopped by the map at each surface's rate, as far as the solid goes",
			when = function() return Ready() end,
			func = function()
				local spot = TWTest.Spot()
				local from, to = spot + Vector(0, 0, 40), spot - Vector(0, 0, 30)
				local layers = {}
				local share, rhae, complete = TW.Matter.Stop(from, to, 1e5, { Layers = layers })
				expect(complete).to.beTrue()
				expect(#layers >= 1).to.beTrue() -- the floor may be several brushes that meet: each is a layer
				local entry = util.TraceLine({ start = from, endpos = to, mask = MASK_SHOT })
				-- the depth of solid measured another way: points straight below the surface that are solid
				local solid = 0
				while solid < 30 and bit.band(util.PointContents(entry.HitPos - Vector(0, 0, solid + 0.25)), CONTENTS_SOLID) ~= 0 do solid = solid + 0.5 end
				local thick, sum = 0, 0
				for _, layer in ipairs(layers) do
					expect(layer.By).to.equal("surface")
					thick, sum = thick + layer.Thick, sum + layer.Rhae
					expect(layer.Rhae > 0).to.beTrue()
				end
				expect(solid > 1).to.beTrue()
				expect(math.abs(thick - solid) < 1.5).to.beTrue()
				local rate = TW.Matter.RHAPerUnit(util.GetSurfaceData(entry.SurfaceProps).density)
				expect(math.abs(layers[1].Rhae - layers[1].Thick * rate) < 1e-6).to.beTrue()
				expect(math.abs(rhae - sum) < 1e-6).to.beTrue()
				expect(share < 1).to.beTrue()
				expect(TW.Matter.Stop(from, from + Vector(0, 0, 30), 10)).to.equal(1) -- opposite: the same length of clear air above
			end,
		},
		{
			name = "A prop on the line is a layer of its own thickness; its neighbour on another line is not",
			when = function() return Ready() end,
			coroutine = true,
			func = function(state)
				TWTest.WaitForReady()
				local at = TWTest.Spot() + Vector(0, 0, 300)
				local prop = TWTest.SpawnProp(state, at, Angle(0, 0, 0), CRATE)
				local layers = {}
				local share, rhae = TW.Matter.Stop(at + Vector(-100, 0, 0), at + Vector(100, 0, 0), 1e5, { Layers = layers })
				expect(#layers).to.equal(1)
				expect(layers[1].Ent).to.equal(prop)
				local extent = prop:OBBMaxs().x - prop:OBBMins().x
				expect(math.abs(layers[1].Thick - extent) < 0.15 * extent).to.beTrue() -- its own width along the line
				expect(rhae > 0 and share < 1).to.beTrue()
				local beside = TW.Matter.Stop(at + Vector(-100, 60, 0), at + Vector(100, 60, 0), 1e5)
				expect(beside).to.equal(1)
				expect(TW.Matter.Stop(at + Vector(-100, 0, 0), at + Vector(100, 0, 0), 1e-3)).to.equal(0) -- opposite: a weapon with nothing
				expect(TW.Matter.Stop(at + Vector(-100, 0, 0), at + Vector(100, 0, 0), 1e5, { Skip = { prop } })).to.equal(1)
			end,
		},
		{
			name = "With ACF present, an entity it armours is answered by its own convex hits",
			when = function() return Ready() and ACF ~= nil and ACF.GetConvexHits ~= nil end,
			coroutine = true,
			func = function(state)
				TWTest.WaitForReady()
				local at = TWTest.Spot() + Vector(0, 0, 400)
				local prop = TWTest.SpawnProp(state, at, Angle(0, 0, 0), CRATE)
				local layers = {}
				local _, rhae = TW.Matter.Stop(at + Vector(-100, 0, 0), at + Vector(100, 0, 0), 1e5, { Layers = layers })
				expect(ACF.Check(prop) ~= false).to.beTrue()
				expect(layers[1].By).to.equal("armour")
				local sum = 0
				for _, hit in ipairs(ACF.GetConvexHits(prop, layers[1].Ent:GetPos() - Vector(30, 0, 0), Vector(1, 0, 0))) do
					sum = sum + hit.GeoThick * hit.ArmorType.KineticMul
				end
				expect(sum > 0 and math.abs(rhae - sum) < 0.05 * sum).to.beTrue()
			end,
		},
		{
			name = "A drum burns and explodes as its model and the engine say; a crate does neither",
			when = function() return Ready() end,
			coroutine = true,
			func = function(state)
				TWTest.WaitForReady()
				local drum, can, crate = TWTest.SpawnProp(state, nil, nil, DRUM), TWTest.SpawnProp(state, nil, nil, GASCAN), TWTest.SpawnProp(state, nil, nil, CRATE)
				local o = TW.Matter.Object(drum)
				local damage, radius = Engine(drum)
				expect(o.Burns).to.beTrue()
				expect(o.Blast.Damage).to.equal(damage)
				expect(o.Blast.Radius).to.equal(radius)
				expect(damage > 0 and radius > 0).to.beTrue()
				damage, radius = Engine(can)
				local c = TW.Matter.Object(can)
				expect(c.Blast.Damage).to.equal(damage)
				expect(c.Blast.Radius).to.equal(radius)
				local w = TW.Matter.Object(crate)
				expect(w.Blast).to.equal(nil)
				expect(Engine(crate)).to.equal(0)
				expect(w.Burns).to.equal(false)
			end,
		},
		{
			name = "Mass is the physics object's, and a frozen prop is not movable until it is freed",
			when = function() return Ready() end,
			coroutine = true,
			func = function(state)
				TWTest.WaitForReady()
				local prop = TWTest.SpawnProp(state, nil, nil, DRUM)
				local phys = prop:GetPhysicsObject()
				local o = TW.Matter.Object(prop)
				expect(o.Mass).to.equal(phys:GetMass())
				expect(o.Mass > 0).to.beTrue()
				expect(o.Movable).to.equal(false)
				phys:EnableMotion(true)
				expect(TW.Matter.Object(prop).Movable).to.beTrue()
				expect(TW.Matter.Object(prop).Burning).to.equal(false)
				prop:Ignite(5)
				expect(TW.Matter.Object(prop).Burning).to.beTrue()
				prop:Extinguish()
				expect(TW.Matter.Object(game.GetWorld()).Movable).to.equal(false)
			end,
		},
	},
}

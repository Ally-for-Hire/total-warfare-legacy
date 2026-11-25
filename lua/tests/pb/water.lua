-- PB's water test against the engine: Units.Wet(x, y, ground, true) is util.PointContents 24 u over the ground, and a
-- cached answer equals a fresh one. Samples are 256 u apart, so each is the first query of its own 128 u cache cell.
-- On a dry map (PB.Nav.HasWater == false) Wet answers false without asking the engine, which the comparison allows.
local function RawWet(x, y, ground)
	return bit.band(util.PointContents(Vector(x, y, ground + 24)), CONTENTS_WATER) ~= 0
end

return {
	groupName = "PB: Water test",

	cases = {
		{
			name = "Wet agrees with the engine's point contents around the spawn area",
			when = function() return PB.Units.Wet ~= nil and PB.Units.GroundAt ~= nil end,
			func = function()
				PB.Units.WetReset()
				local spot = PBTest.Spot()
				local dryMap = PB.Nav and PB.Nav.HasWater == false
				local samples = 0
				for col = -4, 4 do
					for row = -4, 4 do
						local x, y = spot.x + col * 256, spot.y + row * 256
						local ground = PB.Units.GroundAt(x, y, spot.z)
						if ground then
							samples = samples + 1
							local wet = PB.Units.Wet(x, y, ground, true)
							expect(wet).to.equal(not dryMap and RawWet(x, y, ground))
							expect(PB.Units.Wet(x, y, ground, true)).to.equal(wet) -- cached
						end
					end
				end
				expect(samples).to.beGreaterThan(0)
			end,
		},
	},
}

-- Faked drive takeover with the engine's own LocalToWorld / WorldToLocal (the headless mock turns by yaw only): while
-- PB moves a vehicle, every free part keeps the offset from the baseplate recorded at takeover, with the hull pitched
-- and rolled; parented parts follow their parent and are not moved by PB; hand-back unfreezes what PB froze.
local PLATE = "models/hunter/plates/plate1x2.mdl"

-- A unit table with what FakeBegin / FakeStep read, around a baseplate and three parts (one parented), all frozen.
-- FakeModel is overridden on the instance: the test hull has no ACF engine, and a 300 kW / 20 t tank should move.
local function BuildUnit(state)
	local ground = PBTest.Spot()
	local bp = PBTest.SpawnProp(state, ground + Vector(0, 0, 40), Angle(0, 30, 0), PLATE)
	local partA = PBTest.SpawnProp(state, bp:LocalToWorld(Vector(30, 10, 20)), bp:LocalToWorldAngles(Angle(0, 15, 0)))
	local partB = PBTest.SpawnProp(state, bp:LocalToWorld(Vector(-35, -12, 25)), bp:LocalToWorldAngles(Angle(5, -40, 10)))
	local child = PBTest.SpawnProp(state, partA:LocalToWorld(Vector(0, 0, 30)), partA:GetAngles())
	child:SetParent(partA)
	local unit = setmetatable({ Alive = true, Baseplate = bp, Ents = { bp, partA, partB, child }, Footprint = 150, MassNow = 20000,
		Wheeled = false }, PB.Units.Meta)
	unit.FakeModel = function() return PB.FakeDrive.Model(300, 20000, true, 120, 70) end
	return unit, bp, partA, partB, child
end

-- Worst position (u) and angle (deg) error of the free parts against their recorded offsets from the baseplate.
local function OffsetError(unit, bp)
	local worstPos, worstAng = 0, 0
	for _, part in ipairs(unit.FakeSet) do
		local localPos, localAng = WorldToLocal(part.E:GetPos(), part.E:GetAngles(), bp:GetPos(), bp:GetAngles())
		worstPos = math.max(worstPos, localPos:Distance(part.Pos))
		worstAng = math.max(worstAng, PBTest.AngDiff(localAng, part.Ang))
	end
	return worstPos, worstAng
end

return {
	groupName = "PB: Faked drive takeover",

	afterEach = function(state)
		if state.Unit and state.Unit.Fake then state.Unit:FakeEnd() end
		PBTest.Cleanup(state)
	end,

	cases = {
		{
			name = "Takeover records the free parts only and freezes them",
			when = function() return PB.FakeDrive ~= nil and PB.Units.Meta.FakeBegin ~= nil end,
			func = function(state)
				local unit, _, _, _, child = BuildUnit(state)
				state.Unit = unit
				expect(unit:FakeBegin(CurTime())).to.beTrue()
				expect(#unit.FakeSet).to.equal(3)
				for _, part in ipairs(unit.FakeSet) do
					expect(part.E).notTo.equal(child)
					expect(part.E:GetPhysicsObject():IsMotionEnabled()).to.beFalse()
				end
			end,
		},
		{
			name = "Driving keeps every part's offset from the pitched and rolled baseplate",
			when = function() return PB.FakeDrive ~= nil and PB.Units.Meta.FakeBegin ~= nil end,
			func = function(state)
				local unit, bp, partA, _, child = BuildUnit(state)
				state.Unit = unit
				local cLocal = partA:WorldToLocal(child:GetPos())
				local now = CurTime()
				expect(unit:FakeBegin(now)).to.beTrue()
				local start = bp:GetPos()
				unit.FakeState.P, unit.FakeState.R = 10, -8 -- a tilted hull, decaying toward the flat ground below
				unit.CmdThr, unit.CmdTurn = 1, 0.5
				for i = 1, 10 do
					unit:FakeStep(now + i * 0.1)
					if i == 1 then -- the step really placed a tilted hull (pitch is stored nose-up, Angle.p is nose-down)
						expect(math.abs(bp:GetAngles().p)).to.beGreaterThan(1)
						expect(math.abs(bp:GetAngles().r)).to.beGreaterThan(1)
					end
					local posErr, angErr = OffsetError(unit, bp)
					expect(posErr).to.beLessThan(0.5)
					expect(angErr).to.beLessThan(0.5)
				end
				expect(bp:GetPos():Distance(start)).to.beGreaterThan(5)
				expect(partA:WorldToLocal(child:GetPos()):Distance(cLocal)).to.beLessThan(0.5) -- the parented part rode along
			end,
		},
		{
			name = "Hand-back unfreezes every part PB froze and leaves a part frozen before the takeover frozen",
			when = function() return PB.FakeDrive ~= nil and PB.Units.Meta.FakeBegin ~= nil end,
			func = function(state)
				local unit, bp, partA, partB = BuildUnit(state)
				state.Unit = unit
				bp:GetPhysicsObject():EnableMotion(true) -- a driving vehicle: free parts move, one was frozen by its owner
				partA:GetPhysicsObject():EnableMotion(true)
				expect(unit:FakeBegin(CurTime())).to.beTrue()
				unit:FakeEnd()
				expect(unit.Fake).to.beFalse()
				expect(bp:GetPhysicsObject():IsMotionEnabled()).to.beTrue()
				expect(partA:GetPhysicsObject():IsMotionEnabled()).to.beTrue()
				expect(partB:GetPhysicsObject():IsMotionEnabled()).to.beFalse()
			end,
		},
		{
			name = "A player's inserted vehicle or one without a baseplate is never taken over",
			when = function() return PB.FakeDrive ~= nil and PB.Units.Meta.FakeBegin ~= nil end,
			func = function(state)
				local unit = BuildUnit(state)
				unit.Inserted = true
				expect(unit:FakeBegin(CurTime())).to.beFalse()
				unit.Inserted, unit.Baseplate = nil, NULL
				expect(unit:FakeBegin(CurTime())).to.beFalse()
			end,
		},
	},
}

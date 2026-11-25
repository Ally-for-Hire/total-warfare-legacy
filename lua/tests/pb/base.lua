-- The pb_base entity in a real server: identity (auto name, colour, persist id) as NetworkVars, a pasted copy never
-- sharing an identity, and removal dropping every base-keyed table (the leak pb_debug_mem found: dead bases kept their
-- infantry pinners). Production is held off for the whole group: pb_max_units 0 and pb_infantry 0, restored after.
local function Hold(state)
	PBTest.SetConvar(state, "pb_max_units", 0)
	PBTest.SetConvar(state, "pb_infantry", 0)
end

local function IsActive(base)
	for _, activeBase in ipairs(PB.ActiveBases()) do
		if activeBase == base then return true end
	end
	return false
end

return {
	groupName = "PB: Base entity",

	beforeEach = Hold,
	afterEach = PBTest.Cleanup,

	cases = {
		{
			name = "Two new bases register with distinct auto names, colours and identities",
			func = function(state)
				local spot = PBTest.Spot()
				local a = PBTest.SpawnBase(state, spot + Vector(-300, 0, 10))
				local b = PBTest.SpawnBase(state, spot + Vector(300, 0, 10))
				expect(IsActive(a)).to.beTrue()
				expect(IsActive(b)).to.beTrue()
				expect(a:GetFactionName()).notTo.equal("")
				expect(a:GetFactionName()).notTo.equal(b:GetFactionName())
				expect(a:GetFactionColor()).notTo.equal(b:GetFactionColor())
				expect(a:GetPersistID()).notTo.equal("")
				expect(a:GetPersistID()).notTo.equal(b:GetPersistID())
			end,
		},
		{
			name = "A pasted copy carrying another base's identity gets its own on the next tick",
			async = true,
			coroutine = true,
			timeout = 5,
			func = function(state)
				PBTest.WaitForReady()
				local spot = PBTest.Spot()
				local a = PBTest.SpawnBase(state, spot + Vector(-300, 300, 10))
				local copy = ents.Create("pb_base")
				copy:SetPos(spot + Vector(300, 300, 10))
				copy:SetPersistID(a:GetPersistID())
				copy:Spawn()
				PBTest.Track(state, copy)
				expect(PBTest.WaitUntil(function() return copy:GetPersistID() ~= a:GetPersistID() end)).to.beTrue()
				expect(copy:GetPersistID()).notTo.equal("")
				done()
			end,
		},
		{
			name = "Removing a base unregisters it and drops its base-keyed state",
			async = true,
			coroutine = true,
			timeout = 5,
			func = function(state)
				PBTest.WaitForReady()
				local base = PBTest.SpawnBase(state, PBTest.Spot() + Vector(0, -300, 10))
				local inf, intel = PB.Infantry, PB.Intel
				if inf and inf.Pinners then inf.Pinners[base] = {} end
				if intel and intel.ByBase then intel.ByBase[base] = {} end
				base:Remove()
				expect(PBTest.WaitTicks(1)).to.beTrue()
				expect(IsActive(base)).to.beFalse()
				if inf and inf.Pinners then expect(rawget(inf.Pinners, base)).to.beNil() end
				if intel and intel.ByBase then expect(rawget(intel.ByBase, base)).to.beNil() end
				done()
			end,
		},
		{
			name = "The base's vehicle cap reaches clients as a NetworkVar and follows the global cap",
			async = true,
			coroutine = true,
			timeout = 10,
			func = function(state)
				PBTest.WaitForReady()
				local base = PBTest.SpawnBase(state, PBTest.Spot() + Vector(0, 300, 10))
				expect(base.GetCapNow).to.exist()
				base:SetCapNow(5) -- stale: the commander's next pass must replace it with the real cap (pb_max_units 0)
				expect(PBTest.WaitUntil(function() return base:GetCapNow() == 0 end, 8)).to.beTrue()
				done()
			end,
		},
	},
}

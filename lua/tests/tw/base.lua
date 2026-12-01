-- The tw_base entity in a real server: identity (auto name, colour, persist id) as NetworkVars, a pasted copy never
-- sharing an identity, and removal dropping every base-keyed table (the leak tw_debug_mem found: dead bases kept their
-- infantry pinners). Production is held off for the whole group: tw_max_units 0 and tw_infantry 0, restored after.
local function Hold(state)
	TWTest.SetConvar(state, "tw_max_units", 0)
	TWTest.SetConvar(state, "tw_infantry", 0)
end

local function IsActive(base)
	for _, activeBase in ipairs(TW.ActiveBases()) do
		if activeBase == base then return true end
	end
	return false
end

return {
	groupName = "TW: Base entity",

	beforeEach = Hold,
	afterEach = TWTest.Cleanup,

	cases = {
		{
			name = "Two new bases register with distinct auto names, colours and identities",
			func = function(state)
				local spot = TWTest.Spot()
				local a = TWTest.SpawnBase(state, spot + Vector(-300, 0, 10))
				local b = TWTest.SpawnBase(state, spot + Vector(300, 0, 10))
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
				TWTest.WaitForReady()
				local spot = TWTest.Spot()
				local a = TWTest.SpawnBase(state, spot + Vector(-300, 300, 10))
				local copy = ents.Create("tw_base")
				copy:SetPos(spot + Vector(300, 300, 10))
				copy:SetPersistID(a:GetPersistID())
				copy:Spawn()
				TWTest.Track(state, copy)
				expect(TWTest.WaitUntil(function() return copy:GetPersistID() ~= a:GetPersistID() end)).to.beTrue()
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
				TWTest.WaitForReady()
				local base = TWTest.SpawnBase(state, TWTest.Spot() + Vector(0, -300, 10))
				local inf, intel = TW.Infantry, TW.Intel
				if inf and inf.Pinners then inf.Pinners[base] = {} end
				if intel and intel.ByBase then intel.ByBase[base] = {} end
				base:Remove()
				expect(TWTest.WaitTicks(1)).to.beTrue()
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
				TWTest.WaitForReady()
				local base = TWTest.SpawnBase(state, TWTest.Spot() + Vector(0, 300, 10))
				expect(base.GetCapNow).to.exist()
				base:SetCapNow(5) -- stale: the commander's next pass must replace it with the real cap (tw_max_units 0)
				expect(TWTest.WaitUntil(function() return base:GetCapNow() == 0 end, 8)).to.beTrue()
				done()
			end,
		},
	},
}

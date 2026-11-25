-- The paste's mass modifier against the installed ACF and CFW (sv_paste.lua ApplyMod): the installed "mass" entity
-- modifier, ACF's PhysObj:SetMass detour and CFW's mass detour all run for real. A part ACF marks as its own with an
-- ACF table but no ACF mass yet is skipped without an error and keeps its mass; with no ACF table the asked mass is
-- set; once ACF knows the part's mass, ACF's mass wins over the asked one. ACF installs its detour one second after
-- Initialize, after GLuaTest has started, so every case first waits for it and checks it is the live SetMass.
local function Mass(ent) return ent:GetPhysicsObject():GetMass() end

local function Apply(ent, mass)
	local errorsBefore = PB.Paste.Stats.ModErrors
	PB.Paste.ApplyMod({}, ent, "mass", { Mass = mass })
	return PB.Paste.Stats.ModErrors - errorsBefore
end

local function Ready() return ACF ~= nil and duplicator.EntityModifiers.mass ~= nil and PB.Paste.ApplyMod ~= nil end

-- True once ACF's detour is the live PhysObj:SetMass. A helper outside a case has no expect (GLuaTest gives it to the
-- case function only), so the case asserts the answer.
local function WaitForAcfDetour()
	PBTest.WaitForReady()
	if not PBTest.WaitUntil(function() return ACF.Contraption ~= nil and ACF.Contraption.Detours ~= nil end, 5) then
		return false
	end
	local sourceFile = debug.getinfo(FindMetaTable("PhysObj").SetMass, "S").short_src
	return string.find(sourceFile, "contraption_sv", 1, true) ~= nil
end

return {
	groupName = "PB: Paste mass with ACF",

	afterEach = PBTest.Cleanup,

	cases = {
		{
			name = "An ACF part without its ACF mass yet is skipped without an error and keeps its mass",
			when = Ready,
			async = true,
			coroutine = true,
			timeout = 8,
			func = function(state)
				expect(WaitForAcfDetour()).to.beTrue()
				local ent = PBTest.SpawnProp(state)
				local mass = Mass(ent)
				ent.IsACFEntity, ent.ACF = true, {}
				expect(Apply(ent, mass + 25)).to.equal(0)
				expect(math.abs(Mass(ent) - mass)).to.beLessThan(0.01)
				done()
			end,
		},
		{
			name = "An ACF entity without an ACF table gets the asked mass",
			when = Ready,
			async = true,
			coroutine = true,
			timeout = 8,
			func = function(state)
				expect(WaitForAcfDetour()).to.beTrue()
				local ent = PBTest.SpawnProp(state)
				ent.IsACFEntity = true
				expect(Apply(ent, 50)).to.equal(0)
				expect(math.abs(Mass(ent) - 50)).to.beLessThan(0.01)
				done()
			end,
		},
		{
			name = "Once ACF knows the part's mass, ACF's mass replaces the asked one",
			when = Ready,
			async = true,
			coroutine = true,
			timeout = 8,
			func = function(state)
				expect(WaitForAcfDetour()).to.beTrue()
				local ent = PBTest.SpawnProp(state)
				ent.IsACFEntity, ent.ACF = true, { Mass = 80 }
				expect(Apply(ent, 50)).to.equal(0)
				expect(math.abs(Mass(ent) - 80)).to.beLessThan(0.01)
				done()
			end,
		},
	},
}

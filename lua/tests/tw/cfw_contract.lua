-- The CFW data TW reads, pinned against the installed CFW: Entity:CFW_GetContraption(), con.ents (set of entities),
-- con.entsbyclass[class] (set per class; TW's part list, FakeModel and Insert read it) and CFW.Contraptions (set of
-- contraptions; the infantry target scan walks it). A CFW change that breaks one of these breaks TW silently, because
-- every TW read is guarded, so this group is where it shows.
local function Weld(a, b) return constraint.Weld(a, b, 0, 0, 0, true, false) end

local function SameCon(a, b)
	local con = a:CFW_GetContraption()
	return con ~= nil and b:CFW_GetContraption() == con
end

return {
	groupName = "TW: CFW contract",

	afterEach = TWTest.Cleanup,

	cases = {
		{
			name = "Welded props share one contraption that lists them in ents and entsbyclass",
			when = function() return CFW ~= nil end,
			async = true,
			coroutine = true,
			timeout = 5,
			func = function(state)
				TWTest.WaitForReady()
				local a, b = TWTest.SpawnProp(state), TWTest.SpawnProp(state)
				Weld(a, b)
				expect(TWTest.WaitUntil(function() return SameCon(a, b) end)).to.beTrue()
				local con = a:CFW_GetContraption()
				expect(con.ents[a]).to.beTrue()
				expect(con.ents[b]).to.beTrue()
				expect(istable(con.entsbyclass)).to.beTrue()
				expect(con.entsbyclass.prop_physics[a]).to.beTrue()
				expect(con.entsbyclass.prop_physics[b]).to.beTrue()
				expect(CFW.Contraptions[con]).to.beTrue()
				done()
			end,
		},
		{
			name = "TW's guarded read (Infantry.ConOf) returns the contraption, and nil for the world",
			when = function() return CFW ~= nil and TW.Infantry ~= nil and TW.Infantry.ConOf ~= nil end,
			async = true,
			coroutine = true,
			timeout = 5,
			func = function(state)
				TWTest.WaitForReady()
				local a, b = TWTest.SpawnProp(state), TWTest.SpawnProp(state)
				Weld(a, b)
				TWTest.WaitUntil(function() return SameCon(a, b) end)
				expect(TW.Infantry.ConOf(a)).to.equal(a:CFW_GetContraption())
				expect(TW.Infantry.ConOf(game.GetWorld())).to.beNil()
				done()
			end,
		},
		{
			name = "Removing a part takes it out of ents and entsbyclass",
			when = function() return CFW ~= nil end,
			async = true,
			coroutine = true,
			timeout = 5,
			func = function(state)
				TWTest.WaitForReady()
				local a, b, c = TWTest.SpawnProp(state), TWTest.SpawnProp(state), TWTest.SpawnProp(state)
				Weld(a, b)
				Weld(b, c)
				TWTest.WaitUntil(function() return SameCon(a, b) and SameCon(b, c) end)
				local con = a:CFW_GetContraption()
				c:Remove()
				expect(TWTest.WaitUntil(function() return not con.ents[c] end)).to.beTrue()
				expect(con.entsbyclass.prop_physics[c]).to.beNil()
				expect(con.ents[a]).to.beTrue()
				done()
			end,
		},
	},
}

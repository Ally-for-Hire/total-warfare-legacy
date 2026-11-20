-- Per-map persistence on the real file system: until the map's save has been read once, a save writes nothing (a base
-- spawned in the first seconds must not overwrite the previous session's file before it is read) and is deferred; once
-- read, saving writes. Each case puts P.Loaded / P.SaveWanted back as they were.
local MAP_FILE = "pb_bases/maps/" .. game.GetMap() .. ".json"

local function Keep(state)
	local p = PB.Persist
	state.Loaded, state.SaveWanted = p.Loaded, p.SaveWanted
end

local function Restore(state)
	local p = PB.Persist
	p.Loaded, p.SaveWanted = state.Loaded, state.SaveWanted
end

return {
	groupName = "PB: Persistence",

	beforeEach = Keep,
	afterEach = Restore,

	cases = {
		{
			name = "A save before the first load writes nothing and is deferred",
			func = function()
				local p = PB.Persist
				local before = file.Read(MAP_FILE, "DATA")
				p.Loaded, p.SaveWanted = false, nil
				expect(p.Save()).to.beFalse()
				expect(p.SaveWanted).to.beTrue()
				expect(file.Read(MAP_FILE, "DATA")).to.equal(before)
			end,
		},
		{
			name = "After the load, a save writes the map file",
			func = function()
				local p = PB.Persist
				p.Loaded = true
				expect(p.Save()).to.beTrue()
				expect(file.Exists(MAP_FILE, "DATA")).to.beTrue()
			end,
		},
	},
}

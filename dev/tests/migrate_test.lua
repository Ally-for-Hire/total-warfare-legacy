-- Carry-over from PB NPC Bases (sv_migrate.lua): copies what the old data folders hold into the new, once, never over a
-- file already there, and never deletes anything.
return function(check, root)
	local saved = { file = file }
	local disk = { ["pb_bases/maps/gm_a.json"] = "A", ["pb_bases/maps/gm_b.json"] = "B", ["pb_bases/vehicles.json"] = "V",
		["pb/brains/x.json"] = "BR", ["pb_bases/debug/skip.json"] = "D", ["tw_bases/maps/gm_b.json"] = "KEEP" }
	local dirs = {}
	file = {
		Exists = function(path) return disk[path] ~= nil or dirs[path] == true end,
		Read = function(path) return disk[path] end,
		Write = function(path, data) disk[path] = data end,
		CreateDir = function(path) dirs[path] = true end,
		Find = function(pattern)
			local dir, out = pattern:gsub("/%*$", ""), {}
			for path in pairs(disk) do
				local parent, name = path:match("^(.*)/([^/]+)$")
				if parent == dir then out[#out + 1] = name end
			end
			table.sort(out)
			return out, {}
		end,
	}
	TW.Migrate = nil
	dofile(root .. "lua/tw/sv_migrate.lua")
	local m = TW.Migrate
	check(disk["tw_bases/maps/gm_a.json"] == "A" and disk["tw_bases/vehicles.json"] == "V" and disk["tw/brains/x.json"] == "BR",
		"migrate: saved bases, the vehicle library and brains are carried into the new folders")
	check(disk["tw_bases/maps/gm_b.json"] == "KEEP", "migrate: a file the new folder already has is never overwritten")
	check(disk["tw_bases/debug/skip.json"] == nil and disk["pb_bases/maps/gm_a.json"] == "A", "migrate: debug recordings are not carried and nothing is deleted")
	check(disk[m.MARKER] ~= nil and m.Run() == nil, "migrate: it runs once")
	disk["pb_bases/maps/gm_c.json"] = "C"
	m.Run()
	check(disk["tw_bases/maps/gm_c.json"] == nil, "migrate: files saved by the old mod after the carry-over are not copied again")
	file = saved.file
end

-- Dev only: the owner's ACF-3 volumetric test beds 2, 3 and 4 become the whole roster (bundled dupes off). -> pb_live/lib.json
local vehicles, ROOT, out = PB.Vehicles, "advdupe2/00 ACF/ACF3 Volumetric/", {}
for _, file in ipairs({ "testbed 2/3 ready for testing.txt", "testbed 3/12 rated against 130mm now.txt", "testbed 4/19 signifigantly optimized armor.txt" }) do
	local ok, err = vehicles.Add(ROOT .. file, "Testbed " .. string.sub(file, 9, 9))
	out[#out + 1] = { File = file, OK = ok, Err = err }
end
for _, entry in pairs(vehicles.Library) do if entry.Bundled then entry.Enabled = false end end
vehicles.Save()
for _, entry in pairs(vehicles.Library) do
	if entry.Enabled then
		local decoded = vehicles.Decode(entry)
		out[#out + 1] = { Name = entry.Name, Enabled = true, Decoded = decoded ~= nil, Error = entry.Error and tostring(entry.Error), Paper = entry.Paper, Price = vehicles.Price(entry), Role = vehicles.Role(entry) }
	end
end
file.Write("pb_live/lib.json", util.TableToJSON(out, true))
print("[PB smoke] wrote pb_live/lib.json")

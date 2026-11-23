-- Dev only: the owner's ACF-3 volumetric test beds 2, 3 and 4 become the whole roster (bundled dupes off). -> pb_live/lib.json
local V, ROOT, out = PB.Vehicles, "advdupe2/00 ACF/ACF3 Volumetric/", {}
for _, f in ipairs({ "testbed 2/3 ready for testing.txt", "testbed 3/12 rated against 130mm now.txt", "testbed 4/19 signifigantly optimized armor.txt" }) do
	local ok, err = V.Add(ROOT .. f, "Testbed " .. string.sub(f, 9, 9))
	out[#out + 1] = { File = f, OK = ok, Err = err }
end
for _, e in pairs(V.Library) do if e.Bundled then e.Enabled = false end end
V.Save()
for _, e in pairs(V.Library) do
	if e.Enabled then
		local dec = V.Decode(e)
		out[#out + 1] = { Name = e.Name, Enabled = true, Decoded = dec ~= nil, Error = e.Error and tostring(e.Error), Paper = e.Paper, Price = V.Price(e), Role = V.Role(e) }
	end
end
file.Write("pb_live/lib.json", util.TableToJSON(out, true))
print("[PB smoke] wrote pb_live/lib.json")

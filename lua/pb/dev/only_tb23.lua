-- Dev only: roster = test beds 2 and 3 (4 off) to judge them alone.
for _, vehicle in pairs(PB.Vehicles.Library) do if vehicle.Name == "Testbed 4" then vehicle.Enabled = false end end
print("[PB smoke] testbed 4 off")

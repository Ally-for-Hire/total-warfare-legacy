-- Dev only: roster = test beds 2 and 3 (4 off) to judge them alone.
for _, e in pairs(PB.Vehicles.Library) do if e.Name == "Testbed 4" then e.Enabled = false end end
print("[PB smoke] testbed 4 off")

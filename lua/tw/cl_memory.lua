-- Battlefield memory (client): the chronicle and place names of the war so far, for the menu, and the scorch marks on the
-- ground (cl_scars.lua). One snapshot (sh_memory.lua); its text is built once, on receipt.
TW.Memory = TW.Memory or {}
local M = TW.Memory
M.Places = M.Places or {} -- grid name -> { Text, X, Y }
M.View = M.View or {} -- chronicle lines, oldest first: { Day, Text }

local function Placed(name) local place = M.Places[name] return place and place.Text or nil end

net.Receive(TW.Net.Memory, function()
	local snap = M.ReadSnapshot(net)
	if not snap then return end
	M.Places = {}
	for _, p in ipairs(snap.Places) do
		local text = M.PlaceText({ Kind = p.Kind, Idx = p.Idx, Side = p.Side })
		if text then M.Places[p.R] = { Text = text, X = p.X, Y = p.Y } end
	end
	M.View = {}
	for i, entry in ipairs(snap.Lines) do M.View[i] = { Day = entry.Day, Text = M.Line(entry, Placed) } end
	if M.SetScars then M.SetScars(snap.Scars) end -- drawn by cl_scars.lua
end)

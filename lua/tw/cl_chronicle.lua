-- The chronicle (client): the newest remembered events of this map, newest first, in a stock window. Opened with tw_chronicle.
-- The lines come from the snapshot cl_memory.lua keeps (their text is built once, on receipt).
local M = TW.Memory
local Panel

local function Open()
	if IsValid(Panel) then Panel:Remove() end
	Panel = vgui.Create("DFrame")
	Panel:SetTitle(TW.L("memory.panel.title", "Chronicle"))
	Panel:SetSize(640, 420)
	Panel:Center()
	Panel:MakePopup()
	local list = Panel:Add("DListView")
	list:Dock(FILL)
	list:SetSortable(false)
	list:AddColumn("Day"):SetFixedWidth(60)
	list:AddColumn("Event")
	if #M.View == 0 then list:AddLine("", TW.L("memory.panel.empty", "Nothing has been recorded on this map yet.")) end
	for i = #M.View, 1, -1 do list:AddLine(M.View[i].Day, M.View[i].Text) end
end

concommand.Add("tw_chronicle", Open, nil, "Open the chronicle: what this map's war has left behind, newest first.")

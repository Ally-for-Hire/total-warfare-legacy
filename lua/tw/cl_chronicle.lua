-- The chronicle (client): the newest remembered events of this map, newest first, in a TW panel. Opened with tw_chronicle.
-- The lines come from the snapshot cl_memory.lua keeps (their text is built once, on receipt).
local M = TW.Memory
local UI = TW.UI
local Px, C = UI.Px, UI.C
local Panel

local function Open()
	if IsValid(Panel) then Panel:Remove() end
	Panel = vgui.Create("DFrame")
	Panel:SetSkin("TWLux")
	Panel:SetTitle(TW.L("memory.panel.title", "Chronicle"))
	Panel:SetSize(Px(760), Px(520))
	Panel:Center()
	Panel:MakePopup()
	local scroll = UI.Scroll(Panel)
	if #M.View == 0 then
		local empty = scroll:Add("DPanel")
		empty:Dock(TOP)
		empty:SetTall(Px(40))
		local text = TW.L("memory.panel.empty", "Nothing has been recorded on this map yet.")
		empty.Paint = function(_, _, h) UI.Text(text, "TWUI.Body", Px(12), h / 2, C.Dim, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER) end
		return
	end
	for i = #M.View, 1, -1 do
		local line = M.View[i]
		local day = TW.L("memory.panel.day", "DAY %d", line.Day)
		local row = scroll:Add("DPanel")
		row:Dock(TOP)
		row:DockMargin(0, 0, 0, Px(2))
		row:SetTall(Px(34))
		row.Paint = function(_, w, h)
			UI.Rect(0, 0, w, h, C.Raised)
			UI.Text(day, "TWUI.Caps", Px(12), h / 2, C.Accent, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
			UI.Text(line.Text, "TWUI.Small", Px(86), h / 2, C.Text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
		end
	end
end

concommand.Add("tw_chronicle", Open, nil, "Open the chronicle: what this map's war has left behind, newest first.")

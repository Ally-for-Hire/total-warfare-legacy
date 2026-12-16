-- TW Command area, War map: the war from above, territory and regions on it (cl_warmap.lua). Area plumbing and helpers: cl_menu_kit.lua; the frame: cl_menu.lua.
local K = TW.MenuKit
local LT, UI, C, Px, ButtonRow, Card, FindRow, Split = K.LT, K.UI, K.C, K.Px, K.ButtonRow, K.Card, K.FindRow, K.Split

local function BuildBattlefield(page, panels)
	page:Add("TWUI_Head"):Set(LT("War map"), LT("The whole war from above"), LT("Bases, territory and every unit, live. Click a region to select it; scroll to zoom, drag to pan."))
	local fill, side = Split(page, RIGHT, 360)
	local map = fill:Add("TWUI_WarMap")
	map:Dock(FILL)

	local scroll = UI.Scroll(side)
	local atlasCard = Card(scroll, "The atlas")
	ButtonRow(atlasCard, { { "This map's war before you", function() RunConsoleCommand("tw_atlas") end, "primary" } })
	local selCard = Card(scroll, "Selected region")
	local selInfo = selCard:Add("DLabel")
	selInfo:Dock(TOP)
	selInfo:SetFont("TWUI.Body")
	selInfo:SetTextColor(C.Dim)
	selInfo:SetWrap(true)
	selInfo:SetAutoStretchVertical(true)
	selInfo:DockMargin(0, 0, 0, Px(8))
	local pingRow = ButtonRow(selCard, { { "Push here", function() if map.Sel then RunConsoleCommand("tw_ping", tostring(map.Sel)) end end, "primary" },
		{ "Ignore it", function() if map.Sel then RunConsoleCommand("tw_ping", tostring(map.Sel), "ignore") end end } })

	-- Regions come from the territory itself (sv_regions.lua): nothing to place or remove, only to push for or leave.
	local last
	local function describeRegion()
		local region = map.Sel and last and FindRow(last.Regions or {}, "Id", map.Sel)
		selCard:SetTitle(LT("Selected region"), region and region.Name or LT("none"))
		selInfo:SetText(region and (LT("Held by %s.", region.Owner or "?") .. (region.Contested and (" " .. LT("Fought over right now.")) or ""))
			or LT("Click a region on the map."))
		pingRow:SetEnabled(region ~= nil and last.MyFaction ~= nil and last.MyFaction ~= "")
	end
	map.OnSelect = function() describeRegion() end
	page.Focus = function(ent) map:Select(tonumber(ent)) end

	panels.Battlefield = function(state)
		last = state
		if map.Sel and not FindRow(state.Regions or {}, "Id", map.Sel) then map.Sel = nil end
		describeRegion()
	end
end

K.Area(3, "battlefield", "Map", BuildBattlefield, "Play")

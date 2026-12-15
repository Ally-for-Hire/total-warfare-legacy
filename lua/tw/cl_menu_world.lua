-- TW Command area, World: what the war leaves on the map and what moves it between battles: the chronicle and the
-- battlefield memory (sh_memory.lua), the director's radio talk, the generals' banter. Its rows are the Settings
-- area's own (cl_menu_settings.lua K.SettingRows over the spec's world and camera pages), so a setting shown here is the
-- same control, kept in step the same way.
local K = TW.MenuKit
local LT, ButtonRow, Card, Note, C = K.LT, K.ButtonRow, K.Card, K.Note, K.C
local Spec = TW.MenuSpec

local function BuildWorld(page, panels, frame)
	page:Add("TWUI_Head"):Set(LT("Records"), LT("Watch the war and what it leaves"),
		LT("The chronicle, the places the war has named, hulks, scorch marks and ruins, and the director that stirs the world between battles."))
	local scroll = K.UI.Scroll(page)
	local ctx = { Bound = {}, Admin = {} }

	-- Spectating: the battle cam (cl_battlecam.lua), open to all.
	local watch = Card(scroll, "Watch the war")
	Note(watch, LT("Sit back and watch the war like a TV broadcast. Any key brings you back."), C.Dim)
	local function Show() if IsValid(frame) then frame:Close() end RunConsoleCommand("tw_battlecam") end
	ButtonRow(watch, { { "Watch the show", Show, "primary" } })

	local ledger = Card(scroll, "Debrief")
	Note(ledger, LT("What each side fielded, lost and killed since the last debrief, with the best and worst equipment. It prints to chat and console."), C.Dim)
	ctx.Admin[#ctx.Admin + 1] = ButtonRow(ledger, { { "Read the debrief now", function() RunConsoleCommand("tw_debrief") end } })

	local memory = Card(scroll, "Battlefield memory")
	Note(memory, LT("Kept per map: regions changing hands, posts overrun, assaults, days won, wrecks and cook-offs, and the places that earned a name."), C.Dim)
	ButtonRow(memory, { { "Open the chronicle", function() RunConsoleCommand("tw_chronicle") end, "primary" } })
	ctx.Admin[#ctx.Admin + 1] = ButtonRow(memory, { { "Forget this map's war", function() RunConsoleCommand("tw_memory_clear") end, "danger" } })

	K.SettingRows(scroll, "World rules", "admins", Spec.Rows("world"), ctx)
	K.SettingRows(scroll, "Your view", "just for you", Spec.Rows("camera"), ctx)

	panels.World = function(state) K.SettingSync(ctx, state) end
end

K.Area(6, "world", "Records", BuildWorld, "Watch")

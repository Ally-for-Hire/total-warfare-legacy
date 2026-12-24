-- What the server tells a player outside the menu: war notes and the generals' radio lines. Total Warfare draws nothing
-- flat on the screen; these go to the console (notes also to chat with tw_chat_news 1).

TW = TW or {}

local CCV = TW.ClientCV -- the player's own settings (sh_config.lua ClientVar)
local WHITE = Color(255, 255, 255)

hook.Remove("HUDPaint", "TW_Hud") -- a reload drops what an earlier copy of this file drew

net.Receive(TW.Net.Say, function()
	net.ReadUInt(MAX_EDICT_BITS) -- the speaking side's base
	local who, text = net.ReadString(), net.ReadString()
	TW.MsgC(Color(200, 200, 200), "[TW radio] " .. who .. ": " .. text .. "\n")
end)

net.Receive(TW.Net.Note, function()
	local message, col = net.ReadString(), net.ReadColor(false)
	net.ReadBool() -- the war's news
	-- Nothing TW says reaches the chat unless asked for (tw_chat_news, a debug aid): the console keeps it, and no
	-- "[TW]" tone ever reaches a player.
	if not (CCV.ChatNews and CCV.ChatNews:GetBool() and CCV.Hud:GetBool()) then
		TW.MsgC(col, "[TW] ", WHITE, message, "\n")
		return
	end
	chat.AddText(col, message)
end)

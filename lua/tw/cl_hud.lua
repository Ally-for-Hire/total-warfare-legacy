-- What the server tells a player outside the menu: war notes and the generals' radio lines. Total Warfare draws nothing
-- flat on the screen; these go to the console (with tw_debug_print 1), never to the chat.

TW = TW or {}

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
	TW.MsgC(col, "[TW] ", WHITE, message, "\n")
end)

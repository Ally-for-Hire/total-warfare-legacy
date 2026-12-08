-- What TW knows, level 2, the client's part (sv_know.lua): this machine tells the server once what content it has, so
-- the server uses a part only if every player can see it.
local function Report()
	local _, spropsDirs = file.Find("models/sprops/*", "GAME")
	net.Start("TW_Know_Install")
	net.WriteBool(#spropsDirs > 0)
	net.WriteBool(file.Exists("models/hunter.mdl", "GAME"))
	local have = {} -- every kind model (TW.Arch) this machine has, so a kind is fielded only where all can see it
	for _, def in pairs(TW.Arch and TW.Arch.ByName or {}) do
		for _, mdl in ipairs(def.Models) do if #have < 64 and file.Exists(mdl, "GAME") then have[#have + 1] = mdl end end
	end
	net.WriteUInt(#have, 8)
	for _, mdl in ipairs(have) do net.WriteString(mdl) end
	net.SendToServer()
end
hook.Add("InitPostEntity", "TW_Know", Report)
-- Loaded after joining (a live reload): wait for the message name the server just added to reach this client.
if IsValid(LocalPlayer()) then timer.Simple(2, Report) end

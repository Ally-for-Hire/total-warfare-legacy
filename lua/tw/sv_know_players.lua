-- What each side knows of the players, level 6 Minds (dev/FOUNDATIONS.md "Level 6 finished"): a side a player is
-- hostile to knows him as it knows an enemy side, under his own name, where its fighters last saw him (here) or heard
-- his shot (sv_know.lua's listener). The record stays when he breaks sight, so the side searches where he was.
local K = TW.Know
local InWords = TW.Rules.In

--- Is ply someone side's fighters treat as an enemy? (the side's bases, sv_factions.lua TW.PlayerHostileTo)
function K.HostileTo(ply, side)
	for _, base in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		if base.GetFactionName and base:GetFactionName() == side then return TW.PlayerHostileTo(ply, base) end
	end
	return false
end

--- The name a player is known by in a side's Known.
function K.PlayerKey(ply) return "player " .. ply:UserID() end

--- Each side that sees a hostile player's cell now notes where he is (called from sv_know.lua's observer sync).
function K.NotePlayers(now)
	for _, ply in ipairs(player.GetHumans()) do
		local o = K.Players[ply:UserID()]
		if o and o.Cell then
			for name, s in pairs(K.Sides) do
				if s.Now and InWords(s.Now, o.Cell) and K.HostileTo(ply, name) then
					local x, y, z = ply:GetPos():Unpack()
					s.Known[K.PlayerKey(ply)] = { T = now, X = x, Y = y, Z = z }
				end
			end
		end
	end
end

return K

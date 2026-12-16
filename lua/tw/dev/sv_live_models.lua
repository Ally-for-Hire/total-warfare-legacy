-- Dev tool: lists the stock models under a few folders into data/tw_live/models.json so building kits name only models
-- that exist (`tw_live_models`). Host or console only. Reads the mounted game content; changes nothing.
local DIRS = { "props_combine", "props_c17", "props_wasteland", "props_junk", "props_building_details", "props_debris",
	"props_docks", "props_interiors", "props_trainstation", "props_canal", "props_lab", "props_citizen_tech" }

-- tw_live_bounds was removed (it froze a live game); this clears a copy still registered in a running session.
concommand.Remove("tw_live_bounds")
timer.Remove("TW_LiveBounds")

local function Allowed(ply) return not IsValid(ply) or ply:IsListenServerHost() end

concommand.Add("tw_live_models", function(ply)
	if not Allowed(ply) then return end
	local out = {}
	for _, dir in ipairs(DIRS) do
		local files = file.Find("models/" .. dir .. "/*.mdl", "GAME")
		table.sort(files)
		out[dir] = files
	end
	file.Write("tw_live/models.json", util.TableToJSON(out))
	MsgN("[TW-live] models listed")
end)

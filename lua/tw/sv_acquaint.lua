-- What each side remembers of a player, across maps (dev/VISION.md: places forget, souls forget, only the chronicle
-- remembers): how often its leaders have spoken to him, how many of its men he has killed, and where. A greeting reads it
-- (sv_reason.lua), so a side met on an earlier map knows him on this one. Kept in data/tw_bases/souls.json, bounded.
if not SERVER then return end

TW.Acquaint = TW.Acquaint or {}
local Q = TW.Acquaint
local pairs, type, math, tostring = pairs, type, math, tostring

local FILE, SAVE_GAP = "tw_bases/souls.json", 15
local PLAYERS, SIDES, COUNT, TEXT, BYTES = 64, 16, 9999, 64, 262144

local function Text(v) return type(v) == "string" and string.sub((string.gsub(v, "[%c]", " ")), 1, TEXT) or "" end
local function Count(v) return type(v) == "number" and v == v and math.max(0, math.min(COUNT, math.floor(v))) or 0 end
-- a prefix keeps the engine's JSON reader from turning a SteamID64 key into a rounded number
local function Key(ply) return "p:" .. tostring(ply:SteamID64() or ply:Nick()) end

--- The stored table made safe: { [player] = { [side] = { Met, Killed, Place } } }.
function Q.Clean(data)
	local out, players = {}, 0
	if type(data) ~= "table" then return out end
	for who, sides in pairs(data) do
		if players < PLAYERS and type(who) == "string" and type(sides) == "table" then
			local kept, n = {}, 0
			for side, r in pairs(sides) do
				if n < SIDES and type(side) == "string" and type(r) == "table" then
					kept[Text(side)], n = { Met = Count(r.Met), Killed = Count(r.Killed), Place = Text(r.Place) }, n + 1
				end
			end
			out[Text(who)], players = kept, players + 1
		end
	end
	return out
end

local function Load()
	if Q.Data then return Q.Data end
	local raw = (file.Size(FILE, "DATA") or -1) <= BYTES and file.Read(FILE, "DATA")
	Q.Data = Q.Clean(raw and util.JSONToTable(raw) or nil)
	return Q.Data
end

function Q.Save()
	timer.Remove("TW_Acquaint")
	if not Q.Data then return end
	file.CreateDir("tw_bases")
	file.Write(FILE, util.TableToJSON(Q.Data))
end

--- What Side remembers of Ply ({ Met, Killed, Place }), or nil.
function Q.Of(ply, side)
	local sides = Load()[Key(ply)]
	return sides and sides[Text(side)] or nil
end

local function Held(t)
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n
end

local function Record(ply, side)
	local data, key = Load(), Key(ply)
	side = Text(side)
	if not data[key] then
		if Held(data) >= PLAYERS then return nil end
		data[key] = {}
	end
	if not data[key][side] then
		if Held(data[key]) >= SIDES then return nil end
		data[key][side] = { Met = 0, Killed = 0, Place = "" }
	end
	if not timer.Exists("TW_Acquaint") then timer.Create("TW_Acquaint", SAVE_GAP, 1, Q.Save) end
	return data[key][side]
end

--- One of Side's leaders has spoken to him at Place. Place is kept until blood gives a better one.
function Q.Met(ply, side, place)
	local r = Record(ply, side)
	if not r then return end
	r.Met = math.min(COUNT, r.Met + 1)
	if r.Killed == 0 and place then r.Place = Text(place) end
end

--- He has killed one of Side's men at Place.
function Q.Killed(ply, side, place)
	local r = Record(ply, side)
	if not r then return end
	r.Killed = math.min(COUNT, r.Killed + 1)
	if place then r.Place = Text(place) end
end

hook.Add("TW_NPCKilled", "TW_Acquaint", function(npc, attacker)
	local squad = npc.TW_Squad
	if not (squad and IsValid(squad.Base) and IsValid(attacker) and attacker:IsPlayer() and not attacker:IsBot()) then return end
	Q.Killed(attacker, squad.Base:GetFactionName(), TW.Atlas and TW.Atlas.NameOf and TW.Atlas.NameOf(npc:GetPos()))
end)
hook.Add("ShutDown", "TW_Acquaint", function() if timer.Exists("TW_Acquaint") then Q.Save() end end)

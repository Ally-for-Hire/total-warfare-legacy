-- ACF counts a contraption as occupied when Contraption.ACF_TrackPlayers holds a valid entity (acf/contraption/
-- track_contraption_players_sv.lua): its lethal check (require_player_in_contraption_sv.lua) reads only that table, and
-- a contraption split asks each tracked entry for GetVehicle to assign it to the piece it sits in. A TW vehicle's seated
-- ACF crew are real bodies in the contraption, so they are registered there, exactly where a seated player would be.
-- ACF.KillPlayer and ACF.RecordKill act on real Players only, so crew deaths reach the kill feed through TW, not ACF.
TW = TW or {}
local Occ = {}
TW.Occupant = Occ

local function Self(crew) return crew end -- the crew entity is in the contraption: it is its own "vehicle" for a split

--- The living ACF crew of a contraption, from CFW's class index.
function Occ.Crew(contraption)
	local out = {}
	local set = type(contraption) == "table" and type(contraption.entsbyclass) == "table" and contraption.entsbyclass.acf_crew
	for crew in pairs(type(set) == "table" and set or {}) do
		if IsValid(crew) and crew.IsAlive ~= false then out[#out + 1] = crew end
	end
	return out
end

--- Register the contraption's living crew as its tracked occupants. Safe to call again: it only adds what is missing and
--- drops what has died. Returns how many are tracked.
function Occ.Ensure(contraption)
	if type(contraption) ~= "table" then return 0 end
	local tracked = contraption.ACF_TrackPlayers
	if type(tracked) ~= "table" then tracked = {} contraption.ACF_TrackPlayers = tracked end
	local alive, count = {}, 0
	for _, crew in ipairs(Occ.Crew(contraption)) do
		alive[crew] = true
		if not crew.GetVehicle then crew.GetVehicle = Self end -- real players have it; ACF calls it on every entry at a split
		if not tracked[crew] then tracked[crew] = true end
		count = count + 1
	end
	for crew in pairs(alive) do crew.TW_CrewOccupant = true end
	-- a crew member who died or left stops being an occupant; a real player in the table is never touched
	for entry in pairs(tracked) do if not alive[entry] and entry.TW_CrewOccupant then tracked[entry] = nil end end
	return count
end

--- Take TW's crew out of a contraption's tracked table (a unit despawning leaves nothing behind).
function Occ.Release(contraption)
	local tracked = type(contraption) == "table" and contraption.ACF_TrackPlayers
	if type(tracked) ~= "table" then return end
	for entry in pairs(tracked) do if entry.TW_CrewOccupant then tracked[entry] = nil end end
end

return Occ

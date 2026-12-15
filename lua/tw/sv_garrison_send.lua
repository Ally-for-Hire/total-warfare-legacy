-- Spare squads are sent to hold the map's places (sv_garrison.lua mans them once they get there). Without this a place
-- was manned only when a squad happened to stop beside it, which on a big map is never (gm_marsh: nearest 2000 u). A
-- side takes only the places nearer its base than any enemy's, with at most one squad in SHARE.

TW = TW or {}
local G = TW.Garrison or {}
TW.Garrison = G
local IsValid, ipairs, math, Vector = IsValid, ipairs, math, Vector

G.SHARE, G.TRAVEL, G.ENOUGH = 4, 9000, 3

local function Mine(base, place)
	local own = base:GetPos():DistToSqr(place.Pos)
	for _, other in ipairs(TW.ActiveBases()) do
		if TW.BasesHostile(base, other) and other:GetPos():DistToSqr(place.Pos) < own then return false end
	end
	return true
end

--- Gives a spare squad a place to hold, or keeps it on the one it has. False when it has nothing to do with places.
function G.Send(squad)
	local places, base, from = G.Places, squad.Base, squad.Pos
	if not (places and from and IsValid(base)) or squad.Swarm or squad.Tech or squad.Role == "at" or #squad.Members < G.ENOUGH then return false end
	local held = squad.Order and squad.Order.Place
	if held then
		for _, place in ipairs(places) do if place == held then return true end end -- a new floor map drops the old places
	end
	local taken, ours = {}, 0
	for _, other in ipairs(TW.Infantry.Squads) do
		local place = other ~= squad and other.Order and other.Order.Place
		if place then
			taken[place] = true
			if other.Base == base then ours = ours + 1 end
		end
	end
	if ours >= math.max(1, math.floor(#TW.Infantry.ForBase(base) / G.SHARE)) then return false end
	local best, near
	for _, place in ipairs(places) do
		if not taken[place] and (not place.By or place.By == squad) then
			local d = from:Distance(place.Pos)
			if d < G.TRAVEL and (not near or d < near) and Mine(base, place) then best, near = place, d end
		end
	end
	if not best then return false end
	TW.Infantry.SetOrder(squad, { Type = "garrison", Place = best, Pos = Vector(best.Pos.x, best.Pos.y, best.Ground) })
	return true
end

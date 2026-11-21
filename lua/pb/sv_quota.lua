-- The vehicle cap rules (review P1-5): one place decides whether a base may field another vehicle. The commander buys
-- through AtCap and the general's "waiting will not strengthen the army" reads the same AtCap, so the two can no longer
-- disagree. Used counts live vehicles plus queued pastes: a queued paste already holds its slot.
--
-- The global cap is shared: a base at or over its share, ceil(cap / active bases), takes no slot while another active
-- base is below its share (and below its own cap). Without this the first base to fill the cap held every slot for good
-- (live, gm_construct: four dormant vehicles on one side, none on the other, for 27+ minutes).

PB.Quota = PB.Quota or {}
local Q = PB.Quota

--- The governor-scaled global vehicle cap.
function Q.GlobalCap() return PB.Gov and PB.Gov.MaxUnits() or PB.CV.MaxUnits:GetInt() end
--- Vehicles holding a slot of the global cap: live ones and queued pastes.
function Q.Used() return #PB.Units.All() + #PB.Vehicles.Queue end
function Q.Share(global, nb) return math.max(1, math.ceil(global / math.max(nb or 1, 1))) end
--- Another active base below min(Share, its own cap), or nil.
function Q.Starved(base, share)
	for _, b in ipairs(PB.ActiveBases()) do
		if b ~= base and b:GetBaseActive() and b:GetUnitCount() < math.min(share, b:GetMaxUnits()) then return b end
	end
end
--- Is Base held back by the fair share (at or over it while a rival is starved)? Also returns the share.
function Q.OverShare(base, own)
	local nb = #PB.ActiveBases()
	if nb < 2 then return false end
	local share = Q.Share(Q.GlobalCap(), nb)
	return own >= share and Q.Starved(base, share) ~= nil, share
end
--- May Base not field another vehicle? Own counts its live vehicles plus purchases still pending.
function Q.AtCap(base, own)
	return own >= base:GetMaxUnits() or Q.Used() >= Q.GlobalCap() or Q.OverShare(base, own) or false
end

--- How many vehicles Base may field now (what the HUD shows, not the base's paper cap): its own cap, what the global
--- cap leaves after the other bases' vehicles, held to its fair share while a rival is short of its own.
function Q.CapNow(base, own)
	local global = Q.GlobalCap()
	if global <= 0 then return 0 end -- no vehicles at all: the fair share's floor of 1 must not hand one out
	local eff = math.min(base:GetMaxUnits(), math.max(own, global - (Q.Used() - own)))
	local nb = #PB.ActiveBases()
	if nb > 1 then
		local share = Q.Share(global, nb)
		if own < share then eff = math.max(eff, math.min(base:GetMaxUnits(), share)) -- owed its share: rivals hand slots back
		elseif Q.Starved(base, share) then eff = math.min(eff, math.max(own, share)) end
	end
	return math.max(0, eff)
end

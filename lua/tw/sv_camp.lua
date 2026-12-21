-- Two traits a preset can give a side (sh_presets.lua), checked every EVERY s.
-- Hidden camp (side Hidden): the base starts unknown to its enemies (NW2 bool TW_Hidden). Their generals do not aim at
-- it (sv_warplan.lua, sv_intel.lua), their routes do not steer round it (sv_unit_route.lua) and their players cannot go
-- there from the menu (sv_net.lua base_goto). It is found when an enemy vehicle, squad or joined player comes within
-- REVEAL_R, or once a siege touches it; then every side knows, and hears which part of the map it is in.
-- Escalation (side Escalate): an occupier that loses ground hits back harder. The most regions it has held is kept;
-- each STEPS share of that peak lost raises its level one step, never down, up to #STEPS (NW2 int TW_Escalation):
-- its income rises by INCOME of its starting rate and PURSE supply arrives at once, and every side hears what comes.

TW = TW or {}
TW.Camp = TW.Camp or {}
local C = TW.Camp

C.EVERY, C.REVEAL_R = 2, 2500
C.STEPS = { 0.2, 0.4, 0.6 }
C.INCOME, C.PURSE, C.PEAK_MIN = 0.25, 120, 3
C.WORDS = { "patrols double on the roads", "armour rolls out of the depots", "it throws in everything it has" }

--- Whether Base's camp is still unknown to its enemies.
function C.Hidden(base) return base.GetNW2Bool ~= nil and base:GetNW2Bool("TW_Hidden", false) end

--- Whether side Viewer (a base; nil: no side) may know where Base is: always its own and its friends.
function C.Known(base, viewer)
	return not C.Hidden(base) or viewer == base or (IsValid(viewer) and not TW.BasesHostile(base, viewer))
end

--- The escalation level for an occupier whose peak was Peak regions and holds Held now.
function C.Level(peak, held)
	if peak < C.PEAK_MIN then return 0 end
	local lost, level = (peak - held) / peak, 0
	for i, share in ipairs(C.STEPS) do if lost >= share then level = i end end
	return level
end

--- Makes Base's camp known to everyone and says roughly where it is.
function C.Reveal(base)
	if not C.Hidden(base) then return end
	base:SetNW2Bool("TW_Hidden", false)
	local where = ""
	local cands = TW.WarNavCandidates and TW.WarNavCandidates(nil, nil)
	if cands and #cands > 0 then
		local cx, cy = TW.NetCheck.WarCenter(cands)
		local pos = base:GetPos()
		where = ", in the " .. TW.NetCheck.Compass(pos.x - cx, pos.y - cy) .. " of the map"
	end
	if TW.Notify then TW.Notify(base:GetFactionName() .. "'s hidden camp has been found" .. where .. ".", Color(255, 150, 60)) end
	hook.Run("TW_CampFound", base)
end

--- Raises an escalating Base's level to Level: more income, a purse, and the news.
function C.Escalate(base, esc, level)
	local presets = TW.Presets
	for step = esc.Level + 1, level do
		base:SetIncomeMult(math.min(presets.INCOME_MAX, base:GetIncomeMult() + esc.Income * C.INCOME))
		base:SetPoints(math.max(base:GetPoints(), math.min(base:GetPoints() + C.PURSE, presets.POINTS_MAX)))
		if TW.Notify then TW.Notify(base:GetFactionName() .. " escalates (" .. step .. " of " .. #C.STEPS .. "): " .. C.WORDS[step] .. ".", Color(255, 110, 90)) end
	end
	esc.Level = level
	base:SetNW2Int("TW_Escalation", level)
end

--- One pass: hidden camps an enemy has come near are found; escalating sides that lost ground step up.
function C.Tick()
	local units, squads, players = TW.Units.All(), TW.Infantry and TW.Infantry.Squads or {}, player.GetHumans()
	for _, base in ipairs(TW.ActiveBases()) do
		local trait = base.TW_Preset
		if trait and C.Hidden(base) then
			local foe = TW.Siege.Weigh(base, C.REVEAL_R, units, squads, players, TW.BasesHostile, TW.PlayerBase)
			if foe > 0 or TW.Siege.Hold(base) < TW.Siege.HOLD_MAX then C.Reveal(base) end
		end
		if trait and trait.Escalate and not base.TW_FallAt then
			local esc = base.TW_Escalate
			if not esc then esc = { Peak = 0, Level = 0, Income = base:GetIncomeMult() } base.TW_Escalate = esc end
			local held = base:GetRegionsHeld()
			esc.Peak = math.max(esc.Peak, held)
			local level = C.Level(esc.Peak, held)
			if level > esc.Level then C.Escalate(base, esc, level) end
		end
	end
end

if timer and timer.Create then
	timer.Create("TW_Camp", C.EVERY, 0, function()
		if TW.CV.Enabled:GetBool() then C.Tick() end
	end)
end

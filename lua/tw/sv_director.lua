-- World director: an unseen presence over the map that soldiers and players come to believe in.
-- Every D.EVERY s it reads a snapshot of the war (each side's share of the map, how long since a region changed hands, how
-- many have died lately) and derives a temper: Watching, Restless (stalemate), Wrathful (one side dominant) or Merciful
-- (one side near collapse). A deck of entries { Id, Rest, Want(ctx), Begin } says what it may do in that temper: crows on a
-- fresh hulk, a smouldering wreck, radio talk about a named place, civilians walking to an old wreck and back. It only
-- leaves signs: nothing here moves supply, fire or soldiers between sides, so no side is helped or held back.
-- Everything that chooses (temper, Want scores, the pick) is pure and runs headless; the engine side below wraps each call
-- so the director can never break a war.

TW = TW or {}
TW.Director = TW.Director or {}
local D = TW.Director

D.EVERY = 25

-- Temper thresholds (shares are 0..1 of the map's worth)
D.MERCY_LOW, D.MERCY_TOP = 0.07, 0.35      -- Merciful: the weakest side holds at most this, the strongest at least that
D.WRATH_TOP, D.WRATH_LEAD = 0.45, 0.7      -- Wrathful: the strongest holds this much and this share of the two leaders' ground
D.STALE_IDLE, D.STALE_DEATHS = 300, 4      -- Restless: no region changed hands for this long, this many recent deaths ...
D.STALE_LEAD_LOW, D.STALE_LEAD_HIGH = 0.35, 0.65 -- ... and the two leaders' ground is this even
D.DEATH_KEEP = 0.9                         -- recent deaths keep this much of their weight at every check

D.TEMPERS = { Watching = "Watching", Restless = "Restless", Wrathful = "Wrathful", Merciful = "Merciful" }

local function Share(v) return type(v) == "number" and v == v and v > 0 and v < math.huge and math.min(v, 1) or 0 end

--- Indices of the strongest and weakest of Shares, then the strongest, second strongest and weakest values (sanitized).
function D.Spread(shares)
	local topI, lowI, top, second, low = 1, 1, -1, -1, 2
	for i = 1, #shares do
		local v = Share(shares[i])
		if v > top then second, top, topI = top, v, i elseif v > second then second = v end
		if v < low then low, lowI = v, i end
	end
	return topI, lowI, math.max(top, 0), math.max(second, 0), math.min(low, 1)
end

--- The temper for ctx { Shares = { each side's share }, Hostile = two sides are at war, Idle = seconds since a region
--- changed hands, Deaths = recent deaths }. Merciful outranks Wrathful (a side near collapse is spared even when the other
--- dominates), Wrathful outranks Restless.
function D.Temper(ctx)
	local shares = ctx and ctx.Shares
	if not (shares and #shares >= 2 and ctx.Hostile) then return D.TEMPERS.Watching end
	local _, _, top, second, low = D.Spread(shares)
	local lead = top + second > 0 and top / (top + second) or 0.5
	if low <= D.MERCY_LOW and top >= D.MERCY_TOP then return D.TEMPERS.Merciful end
	if top >= D.WRATH_TOP and lead >= D.WRATH_LEAD then return D.TEMPERS.Wrathful end
	if (tonumber(ctx.Idle) or 0) >= D.STALE_IDLE and (tonumber(ctx.Deaths) or 0) >= D.STALE_DEATHS
		and lead >= D.STALE_LEAD_LOW and lead <= D.STALE_LEAD_HIGH then return D.TEMPERS.Restless end
	return D.TEMPERS.Watching
end

--- The entry of Deck to run now, or nil: those whose own Rest has passed and whose Want(ctx) gives a positive score. One
--- is chosen at random by score. Last[id] holds when each last ran; Rand(n) returns 1..n (math.random by default).
function D.Choose(deck, ctx, last, now, rand)
	local ready, scores, total = {}, {}, 0
	for _, e in ipairs(deck) do
		if now - (last[e.Id] or -math.huge) >= e.Rest then
			local score = e.Want(ctx)
			if type(score) == "number" and score > 0 then
				ready[#ready + 1], scores[#ready + 1] = e, score
				total = total + score
			end
		end
	end
	if total <= 0 then return nil end
	local roll = (rand or math.random)(1000) / 1000 * total
	for i, e in ipairs(ready) do
		roll = roll - scores[i]
		if roll <= 0 then return e end
	end
	return ready[#ready]
end

--- A radio line for a side of Voice ("overwatch" speaks like a machine, anything else like people) about Place, where
--- Kind of event happened. Variant picks among phrasings (1..3).
function D.RadioLine(voice, kind, place, variant)
	variant = ((variant or 1) - 1) % 3 + 1
	if voice == "overwatch" then
		if kind == "cookoff" or kind == "wreck" then
			return ({ TW.L("director.ow.loss1", "Overwatch acknowledges asset loss at %s. Sector remains active.", place),
				TW.L("director.ow.loss2", "Attention ground units: %s is a confirmed hazard zone.", place),
				TW.L("director.ow.loss3", "Salvage teams are not to enter %s. Containment in effect.", place) })[variant]
		end
		return ({ TW.L("director.ow.sector1", "Attention: %s is designated a restricted sector.", place),
			TW.L("director.ow.sector2", "Report all non-citizen movement near %s.", place),
			TW.L("director.ow.sector3", "Sector %s: anti-citizen activity expected. Amputate on sight.", place) })[variant]
	end
	if kind == "cookoff" or kind == "wreck" then
		return ({ TW.L("director.radio.loss1", "Anyone still out by %s? Never mind. I saw the smoke.", place),
			TW.L("director.radio.loss2", "Steer clear of %s. Still burning out there.", place),
			TW.L("director.radio.loss3", "We lost good people at %s. Don't forget it.", place) })[variant]
	end
	return ({ TW.L("director.radio.place1", "They're calling it %s now. Wonder who started that.", place),
		TW.L("director.radio.place2", "Keep your head down past %s. Snipers like the view.", place),
		TW.L("director.radio.place3", "Heard %s changed hands again. Third time this week.", place) })[variant]
end

-- The deck. Want is pure: it reads only the snapshot (D.Snapshot) ---------------------------------------------------------

local T = D.TEMPERS
-- The engine side of each entry is defined below; the deck names it through these upvalues.
local RadioTalk

local DECK = {
	{ Id = "radio", Rest = 150,
		Want = function(c) return c.Radio and 2 or nil end,
		Begin = function(c) return RadioTalk(c.Radio) end },
}
D.Deck = DECK

-- Engine side -----------------------------------------------------------------------------------------------------------

local Mem = function() return TW.Memory end
D.Last = D.Last or {}
D.LastTaken = D.LastTaken or CurTime()
D.Deaths = D.Deaths or 0

--- Runs Fn(...) so that a failure is reported and stops there. Returns true and its result, or false.
local function Try(label, fn, ...)
	local ok, result = pcall(fn, ...)
	if not ok then ErrorNoHalt("[TW] director " .. label .. ": " .. tostring(result) .. "\n") return false end
	return true, result
end

local function Enabled()
	local cv = TW.CV and TW.CV.Director
	return (not cv or cv:GetBool()) and Mem() ~= nil and #(TW.ActiveBases and TW.ActiveBases() or {}) > 0
end

local function VoiceOf(base)
	local faction = IsValid(base) and TW.FactionData and TW.FactionData.OfBase(base)
	return faction and faction.Voice
end

--- Sends Text as Base's radio to every player whose HUD is on.
local function Radio(base, text)
	if not (IsValid(base) and TW.Net.Say and text) then return end
	local recipients = {}
	for _, human in ipairs(player.GetHumans()) do
		if human:GetInfoNum("tw_hud", 1) ~= 0 then recipients[#recipients + 1] = human end
	end
	if #recipients == 0 then return end
	net.Start(TW.Net.Say)
	net.WriteUInt(base:EntIndex(), MAX_EDICT_BITS)
	net.WriteString(base:GetFactionName():sub(1, 60))
	net.WriteString(text:sub(1, 200))
	net.Send(recipients)
end

RadioTalk = function(entry)
	local bases = TW.ActiveBases()
	local base = bases[math.random(#bases)]
	local m = Mem()
	local rec = m.Regions and m.Regions[entry.Region]
	local place = rec and rec.N and m.PlaceText and m.PlaceText(rec.N) or entry.Region
	Radio(base, D.RadioLine(VoiceOf(base), entry.Kind, place, math.random(3)))
end

--- ctx for now: Shares and Bases (parallel), Hostile, Idle, Deaths, Temper and Radio (a chronicle entry to talk about).
function D.Snapshot(now)
	local bases, shares, sectors = TW.ActiveBases(), {}, TW.Sectors
	local ready, hostile = sectors and sectors.Total and sectors.Total > 0, false
	for i, base in ipairs(bases) do
		shares[i] = ready and sectors.Share(base) or 0
		for j = 1, i - 1 do if TW.BasesHostile(base, bases[j]) then hostile = true end end
	end
	local ctx = { Now = now, Bases = bases, Shares = shares, Hostile = hostile and ready or false, Idle = now - D.LastTaken, Deaths = D.Deaths }
	ctx.Temper = D.Temper(ctx)
	local chron = Mem().Chronicle or {}
	for i = #chron, math.max(1, #chron - 8), -1 do
		local e = chron[i]
		if e.Region ~= "" and e.Kind ~= "day" and e.Kind ~= "event" then ctx.Radio = e break end
	end
	return ctx
end

function D.Think()
	if not Enabled() then return end
	local now = CurTime()
	local ok, ctx = Try("snapshot", D.Snapshot, now)
	D.Deaths = D.Deaths * D.DEATH_KEEP
	if not ok then return end
	local entry = D.Choose(DECK, ctx, D.Last, now)
	if not entry then return end
	D.Last[entry.Id] = now
	Try(entry.Id, entry.Begin, ctx)
end

--- Runs the deck entry Id now, whatever the rests say. Returns true, or false and why.
function D.Force(id)
	local entry
	for _, e in ipairs(DECK) do if e.Id == id then entry = e end end
	if not entry then return false, "no such entry" end
	if not Enabled() then return false, "director off or no war" end
	local now = CurTime()
	local ok, ctx = Try("snapshot", D.Snapshot, now)
	if not ok then return false, "snapshot failed" end
	local wantOk, score = Try(entry.Id .. " want", entry.Want, ctx)
	if not (wantOk and type(score) == "number" and score > 0) then return false, "nothing to act on" end
	if not Try(entry.Id, entry.Begin, ctx) then return false, "it failed" end
	D.Last[entry.Id] = now
	return true
end

concommand.Add("tw_director_force", function(ply, _, args)
	if not TW.Allowed(ply, "debug") then return end
	local ok, why = D.Force(tostring(args[1] or ""))
	local text = "[TW] director " .. tostring(args[1]) .. ": " .. (ok and "started" or tostring(why))
	if IsValid(ply) then ply:PrintMessage(HUD_PRINTCONSOLE, text) else print(text) end
end, nil, "Run a director entry now (radio).")

local function Died() D.Deaths = D.Deaths + 1 end
hook.Add("TW_RegionTaken", "TW_Director", function() D.LastTaken = CurTime() end)
hook.Add("TW_UnitDied", "TW_Director", Died)
hook.Add("TW_NPCKilled", "TW_Director", Died)

timer.Create("TW_Director", D.EVERY, 0, D.Think)

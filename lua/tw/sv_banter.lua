-- General banter: the generals trash-talk each other on a fading HUD radio feed (cl_hud.lua, not the chat box), and
-- every line is a true signal of what the speaker's general just decided (sv_general.lua raises the intent; dev/docs/GENERAL.md). Kinds:
--   objective  picked a zone to take next        assault  launched the attack on it
--   forced     attacking under strength anyway    took     captured it
--   timeout    the attack stalled, regrouping     fallback pulled back from it to regroup
--   abandon    let a threatened zone of its own go
--   hunt       sent units after one enemy raider ({zone} is what it hunts: "your artillery")
--   rearm      a unit of its own rearmed at a zone it holds (sv_resupply.lua): that zone feeds its army
-- The rival general sometimes answers. Lines are rate-limited per general (tw_banter_gap) and in total (GLOBAL_GAP),
-- so the feed stays readable; an important intent (took, assault, fallback) may speak sooner than the per-general gap.

TW.Banter = TW.Banter or {}
local Banter = TW.Banter

local GLOBAL_GAP, IMPORTANT_GAP, REPLY_CHANCE, REPLY_DELAY = 6, 8, 0.6, { 3, 6 }
local IMPORTANT = { took = true, assault = true, fallback = true, forced = true }

-- {zone} the zone, {foe} the rival faction, {me} the speaker's faction.
Banter.LINES = {
	objective = {
		"{zone} looks lonely. We're coming to keep it company.",
		"Next stop: {zone}. {foe}, you might want to start packing.",
		"Marking {zone} on the map. In our colours.",
		"{zone}. Mine. Soon. Just thought you'd like to know, {foe}.",
	},
	assault = {
		"Going in on {zone} now. Hope you brought spare tracks, {foe}.",
		"All units, {zone}, go go go. {foe}, smile for the gun cameras.",
		"Knock knock, {foe}. It's us. At {zone}. With guns.",
		"Assault on {zone} is live. Don't bother calling for help.",
	},
	forced = {
		"Waited long enough. Everyone into {zone}, ready or not.",
		"Odds at {zone}? Never heard of rivalState. Attack!",
		"It's not a good plan, {foe}, but it's the plan. {zone}, now.",
	},
	took = {
		"{zone} is ours. Leave the keys under the mat, {foe}.",
		"Flag's up at {zone}. Try to look surprised.",
		"Thanks for keeping {zone} warm for us, {foe}.",
		"{zone} taken. That's going in the highlight reel.",
	},
	timeout = {
		"Traffic on the way to {zone}. Regrouping. Don't get excited.",
		"Small delay at {zone}. Someone took a wrong turn. Again.",
		"Pulling the {zone} attack together again. Enjoy the break, {foe}.",
	},
	fallback = {
		"Falling back from {zone}. Tactically. Very tactically.",
		"Strategic retreat from {zone}. It's called strategy, {foe}, look it up.",
		"We're leaving {zone} for now. Not running. Brisk walking.",
	},
	hunt = {
		"I see {zone}, {foe}. So do my gunners.",
		"Sending a welcome party for {zone}.",
		"{zone} wandered off alone. Bad idea, {foe}.",
	},
	abandon = {
		"Keep {zone}, {foe}. It was ugly anyway.",
		"{zone}? Not worth the fuel. Take it.",
		"Letting {zone} go. Our tanks have better things to do.",
	},
	rearm = {
		"Topped off at {zone} and heading straight back, {foe}.",
		"{zone} depot's open. Fresh shells for everyone but you, {foe}.",
		"Rearmed at {zone}. Thanks for not taking it, {foe}.",
	},
}

-- What the rival says back to each kind (the rival is {me} here; {foe} is the first speaker).
Banter.REPLIES = {
	objective = {
		"Come to {zone} then. We'll put the kettle on.",
		"{zone}? We've been waiting for you there all day, {foe}.",
		"Bold of you to announce it, {foe}.",
	},
	assault = {
		"We see you coming at {zone}. Wave at the AT team.",
		"Hold {zone}! Let them come to us.",
		"Cute assault, {foe}. Let's see it survive {zone}.",
	},
	forced = {
		"That's not an attack, {foe}, that's a donation.",
		"Under strength at {zone}? We'll take the free kills.",
	},
	took = {
		"Enjoy {zone} while it lasts, {foe}.",
		"Rent's due at {zone} tomorrow. We're collecting.",
		"Fine, have {zone}. We'll be back for it.",
	},
	timeout = {
		"Lost already, {foe}? {zone} is right there.",
		"Need directions to {zone}? We'll draw you a map.",
	},
	fallback = {
		"Run along, {foe}! {zone} says bye.",
		"Look at them go. {zone} holds!",
		"Retreat noted. {zone} stays ours.",
	},
	hunt = {
		"Come and get it. {zone} bites back.",
		"Good luck catching {zone}, {foe}.",
	},
	rearm = {
		"Then {zone} is the first thing we hit.",
		"Noted, {foe}. {zone} just went on the target list.",
	},
	abandon = {
		"Free real estate. Thanks for {zone}, {foe}.",
		"{zone} with no fight? We'll take it.",
	},
}

local Enabled, Gap = TW.CV.Banter, TW.CV.BanterGap

--- Fills a line's placeholders.
function Banter.Fill(line, me, foe, zone)
	return (line:gsub("{(%a+)}", { me = me, foe = foe, zone = zone }))
end

--- A line for Kind from List (Banter.LINES or Banter.REPLIES), not the one this speaker said last for that kind when another
--- exists. Rand(n) picks 1..n (math.random by default).
function Banter.Pick(list, kind, last, rand)
	local opts = list[kind]
	if not opts or #opts == 0 then return nil end
	rand = rand or math.random
	local index = rand(#opts)
	if #opts > 1 and opts[index] == last then index = index % #opts + 1 end
	return opts[index]
end

--- Decides whether Speaker (a state table) may talk now about Kind; updates its clock when it may.
function Banter.MayTalk(speaker, kind, now, gap)
	if now - (Banter.LastAny or -1e9) < GLOBAL_GAP then return false end
	local wait = IMPORTANT[kind] and math.min(gap, IMPORTANT_GAP) or gap
	if now - (speaker.At or -1e9) < wait then return false end
	speaker.At, Banter.LastAny = now, now
	return true
end

local function Rival(base)
	for _, other in ipairs(TW.ActiveBases and TW.ActiveBases() or {}) do
		if other ~= base and IsValid(other) and TW.BasesHostile(other, base) and other:GetFactionName() ~= base:GetFactionName() then return other end
	end
end

--- Sends Text as Base's line to every player whose HUD is on; Intel: only to those who also asked for faction intel.
function Banter.Send(base, text, intel)
	if not TW.Net.Say then return end
	local recipients = {}
	for _, human in ipairs(player.GetHumans()) do
		if human:GetInfoNum("tw_hud", 1) ~= 0 and (not intel or human:GetInfoNum("tw_hud_intel", 0) ~= 0) then recipients[#recipients + 1] = human end
	end
	if #recipients == 0 then return end
	net.Start(TW.Net.Say)
	net.WriteUInt(base:EntIndex(), MAX_EDICT_BITS)
	net.WriteString(base:GetFactionName():sub(1, 60))
	net.WriteString(text:sub(1, 200))
	net.Send(recipients)
end

-- Banter is a faction's decisions, so it goes only to players with faction intel on.
local function Say(base, text)
	Banter.Said = (Banter.Said or 0) + 1
	Banter.Send(base, text, true)
end

Banter.State = Banter.State or {} -- [faction name] = { At = last line time, Last = { [kind] = last line } }
local function StateOf(base)
	local factionName = base:GetFactionName()
	local state = Banter.State[factionName] or { Last = {} }
	Banter.State[factionName] = state
	return state
end

--- The general of Base decided Kind about the zone named Zone: say so, with style; the rival may answer (only when
--- MayReply(rival) is true, if given: a reply must be true too).
function Banter.Intent(base, kind, zone, mayReply)
	if not (Enabled:GetBool() and IsValid(base) and Banter.LINES[kind]) then return end
	local now = CurTime()
	local speaker = StateOf(base)
	if not Banter.MayTalk(speaker, kind, now, Gap:GetFloat()) then return end
	local rival = Rival(base)
	local foeName = rival and rival:GetFactionName() or "enemy"
	zone = tostring(zone or "that zone")
	local line = Banter.Pick(Banter.LINES, kind, speaker.Last[kind])
	speaker.Last[kind] = line
	Say(base, Banter.Fill(line, base:GetFactionName(), foeName, zone))
	if not (rival and Banter.REPLIES[kind] and (not mayReply or mayReply(rival)) and math.random() < REPLY_CHANCE) then return end
	timer.Simple(math.Rand(REPLY_DELAY[1], REPLY_DELAY[2]), function()
		if not (Enabled:GetBool() and IsValid(rival) and IsValid(base)) then return end
		local rivalState = StateOf(rival)
		local reply = Banter.Pick(Banter.REPLIES, kind, rivalState.Last["r:" .. kind])
		rivalState.Last["r:" .. kind], rivalState.At, Banter.LastAny = reply, CurTime(), CurTime()
		Say(rival, Banter.Fill(reply, rival:GetFactionName(), base:GetFactionName(), zone))
	end)
end

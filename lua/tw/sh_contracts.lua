-- The prototype's contracts, wave 0 (dev/PLAN_PROTOTYPE.md section 2): the shapes the lanes meet at, frozen here as
-- pure stubs that load and do nothing harmful. A lane fills a stub in its own files; the shapes do not change.
--   School   "combine" | "resistance" | "infestation" per faction (from its Look and Id)
--   Premise  { Seed, Forces = { [side] = { Origin, Purpose = { Verb, Place }, School } } }
--   Soul     { Id, Name, Nature, Strength, Deeds }            (a player is a soul too: one rule for everyone)
--   Event    { T, Kind, Who, Whom, With, Where = { X, Y, Z }, Cost }
--   Say      TW.Voice.Say(speaker, kind, ctx) -> the text line (stub: text only, no sound)
-- Reading is the fifth contract and exists (sv_reading.lua R.Spot, R.Tally).
TW = TW or {}
TW.Contracts = TW.Contracts or {}
local C = TW.Contracts

C.SCHOOLS = { combine = "combine", police = "combine", overwatch = "combine", civil_protection = "combine",
	rebels = "resistance", resistance = "resistance", citizens = "resistance",
	zombies = "infestation", antlions = "infestation", headcrabs = "infestation", xen = "infestation" }
C.ORIGINS = { native = true, sent = true, drifted = true, emerged = true }
C.ORIGIN_OF = { hold = "sent", raid = "native", emerge = "emerged" } -- stub: origin from the side's nature
C.EVENT_KINDS = { death = true }
C.MAX_TEXT, C.MAX_DEEDS = 48, 32

local function Text(v, max)
	if type(v) ~= "string" then return "" end
	v = v:gsub("[%c|]", "")
	return #v > (max or C.MAX_TEXT) and v:sub(1, max or C.MAX_TEXT) or v
end
local function Num(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end
C.Text = Text

--- The school of a faction record ({ Id, Look }) or a name; "combine" when nothing is known (the default dress).
function C.School(faction)
	if type(faction) == "table" then
		return C.SCHOOLS[tostring(faction.Look or ""):lower()] or C.SCHOOLS[tostring(faction.Id or ""):lower()] or "combine"
	end
	return C.SCHOOLS[(tostring(faction or ""):match("^(%S+)") or ""):lower()] or "combine"
end

--- A premise for these sides (a list of names). Purpose(seed, map, side) is the rule's (sv_rules.lua R.Purpose) when
--- given; the stub's place is the side's home. Lane L2 replaces the body, not the shape.
function C.Premise(seed, map, sides, purpose)
	local out = { Seed = math.floor(tonumber(seed) or 0), Forces = {} }
	for _, side in ipairs(type(sides) == "table" and sides or {}) do
		local name = Text(side, 32)
		if name ~= "" then
			local verb = purpose and purpose(out.Seed, map, name) or "hold"
			out.Forces[name] = { Origin = C.ORIGIN_OF[verb] or "native", Purpose = { Verb = verb, Place = "home" }, School = C.School(name) }
		end
	end
	return out
end

--- A sanitized soul, or nil. Strength is a number >= 0; Deeds is a bounded list of event indices.
function C.Soul(s)
	if type(s) ~= "table" then return nil end
	local id = Text(s.Id, 64)
	if id == "" then return nil end
	local deeds = {}
	for _, d in ipairs(type(s.Deeds) == "table" and s.Deeds or {}) do
		if Num(d) and #deeds < C.MAX_DEEDS then deeds[#deeds + 1] = math.floor(d) end
	end
	local name = Text(s.Name)
	return { Id = id, Name = name ~= "" and name or "Unknown", Nature = Text(s.Nature, 16), Strength = Num(s.Strength) and math.max(0, s.Strength) or 0, Deeds = deeds }
end

--- The soul of a player: his account id and the name he plays under. Same shape as a leader's soul.
function C.PlayerSoul(steamId, nick)
	return C.Soul({ Id = "player:" .. Text(steamId, 40), Name = nick, Nature = "player" })
end

--- A sanitized event, or nil. Who and Whom are soul ids or side names; Where is a point in the world.
function C.Event(e)
	if type(e) ~= "table" or not C.EVENT_KINDS[e.Kind] then return nil end
	local w = type(e.Where) == "table" and e.Where or {}
	if not (Num(w.X) and Num(w.Y) and Num(w.Z)) then return nil end
	return { T = Num(e.T) and e.T or 0, Kind = e.Kind, Who = Text(e.Who, 64), Whom = Text(e.Whom, 64), With = Text(e.With),
		Where = { X = math.floor(w.X), Y = math.floor(w.Y), Z = math.floor(w.Z) }, Cost = Num(e.Cost) and math.max(0, e.Cost) or 0 }
end

--- One rule for every death (F7-1): who killed whom, where, with what. Killer and victim are each a soul id when they
--- have a soul (a player, a named leader) and their side's name otherwise; nothing about a player is special.
function C.Death(t, victim, killer, pos, with)
	return C.Event({ T = t, Kind = "death", Who = killer, Whom = victim, With = with, Where = pos })
end

--- The chronicle line for an event, naming souls by name. Souls: { [id] = soul }.
function C.Line(e, souls)
	if not e then return "" end
	local function Named(id) local s = souls and souls[id] return s and s.Name or id end
	local who = e.Who ~= "" and Named(e.Who) or "someone"
	if e.Kind == "death" then
		return ("%s killed %s at %d %d."):format(who, Named(e.Whom), e.Where.X, e.Where.Y)
	end
	return ""
end

--- Say stub (lane L5 owns the real one in sv_voice.lua): returns the text line; prints only when asked to.
function C.Say(speaker, kind, ctx)
	local line = Text(type(ctx) == "table" and ctx.Text or kind, 120)
	if C.Verbose and print then TW.Print(("[TW] say %s: %s"):format(Text(speaker, 32), line)) end
	return line
end
TW.Voice = TW.Voice or {}
TW.Voice.Say = TW.Voice.Say or C.Say

return C

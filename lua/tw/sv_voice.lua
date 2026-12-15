-- The one voice (dev/docs/REDESIGN.md section 3, phase 2): every happening the war tells goes through TW.Tell. Tell records
-- it in Memory's chronicle when Memory keeps that kind, then says it the way TW.Voice.Lines[kind] reads: the words (a TW.L
-- literal), the colour and who hears it. A line equal to the last one told for the same kind and subject is held for
-- V.HOLD s, so a happening told again without changing is not repeated. A kind with no line is recorded and nothing is said.
TW = TW or {}
local V = TW.Voice or {}
TW.Voice = V
V.HOLD = 30
V.MAX_HELD = 128
V.Held = V.Held or {} -- [kind .. subject] = { Text, Until }
V.HeldN = V.HeldN or 0

local function Fail(what, err) if ErrorNoHalt then ErrorNoHalt("[TW] voice " .. what .. ": " .. tostring(err) .. "\n") end end
local function NameOf(side) return side and side.GetFactionName and side:GetFactionName() or "" end
local function ColorOf(side) return side and side.GetColorObj and side:GetColorObj() or nil end

-- Each line: Say(facts) -> the text (a TW.L literal, so l10n.py finds it); To: "all" (the war's news), "side" (Facts.Side's
-- players) or "admin" (editors); Each: a discrete happening (a crate claimed), said every time and never held. Facts.Side
-- is a base; Facts.Pos a Vector.
V.Lines = V.Lines or {}
local L = V.Lines
L.counter = { To = "all", Say = function(f) return TW.L("events.counter", "%s counter-attacks to retake its post.", NameOf(f.Side)) end }
L.counter_end = { To = "all", Say = function(f) return TW.L("events.counter_end", "%s calls off the counter-attack.", NameOf(f.Side)) end }
L.offensive = { To = "all", Say = function(f) return TW.L("events.offensive", "%s launches a general offensive.", NameOf(f.Side)) end }
L.offensive_end = { To = "all", Say = function(f) return TW.L("events.offensive_end", "%s ends its offensive.", NameOf(f.Side)) end }
L.last_stand = { To = "all", Say = function(f) return TW.L("events.last_stand", "%s falls back to its HQ for a last stand.", NameOf(f.Side)) end }
L.last_stand_end = { To = "all", Say = function(f) return TW.L("events.last_stand_end", "%s holds: the last stand is over.", NameOf(f.Side)) end }
-- Forward posts (sv_expand.lua). Facts.Place is the region's name, so two posts told close together are both said.
local function PlaceOf(f) return type(f.Place) == "string" and f.Place or TW.L("voice.the_front", "the front") end
-- Fortifications (sv_fort.lua): a side begins a fort on its frontier; Facts.Why is the reason line (sv_fort_why.lua).
L.fort_begun = { To = "side", Say = function(f) return TW.L("fort.begun", "We dig in at %s: %s.", PlaceOf(f), type(f.Why) == "string" and f.Why or "") end }
L.post_built = { To = "all", Say = function(f) return TW.L("expand.post_built", "%s builds a forward post at %s.", NameOf(f.Side), PlaceOf(f)) end }
L.post_fell = { To = "all", Say = function(f) return TW.L("expand.post_fell", "%s overruns a %s forward post at %s.", NameOf(f.Side), NameOf(f.Owner), PlaceOf(f)) end }
L.nest_built = { To = "all", Each = true, Say = function(f) return TW.L("emplace.nest_built", "%s digs in a %s at a forward post.", NameOf(f.Side), tostring(f.What or "?")) end }
L.gun_emplaced = { To = "all", Each = true, Say = function(f) return TW.L("emplace.gun_emplaced", "%s emplaces a %s at a forward post.", NameOf(f.Side), tostring(f.What or "?")) end }
-- Assaults (sv_assault.lua): Facts.Side is the attacker, Facts.Place the region.
L.assault_launched = { To = "all", Say = function(f) return TW.L("assault.launched", "%s launches an assault on %s.", NameOf(f.Side), PlaceOf(f)) end }
L.assault_taken = { To = "all", Say = function(f) return TW.L("assault.taken", "%s takes %s.", NameOf(f.Side), PlaceOf(f)) end }
L.assault_over = { To = "all", Say = function(f) return TW.L("assault.over", "%s's assault on %s is over.", NameOf(f.Side), PlaceOf(f)) end }
-- Supply crates and salvage (sv_drop.lua): Facts.Supply is the amount, Facts.Who a player's name when one did it.
local function Supply(f) return math.floor(tonumber(f.Supply) or 0) end
L.drop_landed = { To = "all", Each = true, Say = function(f) return TW.L("drop.landed", "Supply cache on %s: the first side to reach it gets %d supply.", PlaceOf(f), Supply(f)) end }
L.drop_claimed = { To = "all", Each = true, Say = function(f)
	if type(f.Who) == "string" then return TW.L("drop.claimed_by", "%s (%s) claimed the supply drop: +%d supply.", f.Who, NameOf(f.Side), Supply(f)) end
	return TW.L("drop.claimed", "%s claimed the supply drop: +%d supply.", NameOf(f.Side), Supply(f))
end }
L.salvaged = { To = "side", Each = true, Say = function(f)
	local who = type(f.Who) == "string" and f.Who or TW.L("drop.your_infantry", "Your infantry")
	return TW.L("drop.salvaged", "%s salvaged the %s wreck: +%d supply.", who, tostring(f.Wreck or "?"), Supply(f))
end }
-- A doctrine's arsenal evolving after losses (told by the vehicle provider): Facts.Doctrine (its id), Deaths, Facing (Front, Side,
-- Rear, Top: the armour thickened; none for a plain rework), Share (0..1 of the hits from it), Material (its new face), Ammo.
local FACING = {
	Front = function() return TW.L("doctrine.front", "front") end,
	Side = function() return TW.L("doctrine.side", "side") end,
	Rear = function() return TW.L("doctrine.rear", "rear") end,
	Top = function() return TW.L("doctrine.roof", "roof") end,
}
L.doctrine_evolved = { To = "all", Each = true, Say = function(f)
	local name = tostring(f.Doctrine or "?")
	name = name:sub(1, 1):upper() .. name:sub(2)
	local deaths, word = math.floor(tonumber(f.Deaths) or 0), FACING[f.Facing]
	local text = word and TW.L("doctrine.thickened", "%s engineers thickened the %s armour after losing %d vehicles, %d%% of the hits from the %s",
		name, word(), deaths, math.floor((tonumber(f.Share) or 0) * 100), word())
		or TW.L("doctrine.reworked", "%s engineers reworked their designs after losing %d vehicles", name, deaths)
	if word and type(f.Material) == "string" then
		text = text .. TW.L("doctrine.refaced", ", and refaced the %s in %s", word(), f.Material == "RHA" and TW.L("doctrine.plain_steel", "plain steel") or f.Material)
	end
	if f.Ammo then text = text .. TW.L("doctrine.ammo", ", and changed which rounds load first") end
	return text .. "."
end }


--- The words, the colour and who hears Kind told with Facts, or nil when the kind has no line.
function V.Line(kind, facts)
	local line = L[kind]
	if not line then return nil end
	facts = facts or {}
	local ok, text = pcall(line.Say, facts)
	if not ok then Fail(kind, text) return nil end
	if type(text) ~= "string" or text == "" then return nil end
	return text, facts.Color or ColorOf(facts.Side), line.To or "all"
end

--- True when Text was told for Key within V.HOLD s of Now (it is then not told again); otherwise remembers it and is false.
function V.Hold(key, text, now)
	local held = V.Held[key]
	if held and held.Text == text and now < held.Until then return true end
	if not held then
		if V.HeldN >= V.MAX_HELD then V.Held, V.HeldN = {}, 0 end
		V.HeldN = V.HeldN + 1
	end
	V.Held[key] = { Text = text, Until = now + V.HOLD }
	return false
end

-- Where a kind goes in the chronicle: its own kind, an "event" naming it, or nowhere.
local function Record(kind, facts)
	local memory = TW.Memory
	if not (memory and memory.Record and facts.Pos) then return end
	local chronicle = facts.Chronicle or {}
	if memory.KindIdx and memory.KindIdx[kind] then return memory.Record(kind, facts.Pos, chronicle) end
	if memory.Events and memory.Events[kind] then
		chronicle.Unit = kind
		return memory.Record("event", facts.Pos, chronicle)
	end
end

local function Send(text, color, to, side)
	if to == "side" then
		if side and TW.NotifySide then TW.NotifySide(side, text, color) end
	elseif TW.Notify then
		TW.Notify(text, color, to == "admin")
	end
end

--- Tells Kind: records it, then says it unless the same line for the same subject is held. Facts: Side, Pos, Color,
--- Chronicle (the entry's facts). Returns the text said, or nil.
function TW.Tell(kind, facts)
	facts = type(facts) == "table" and facts or {}
	local okRecord, why = pcall(Record, kind, facts)
	if not okRecord then Fail("record " .. tostring(kind), why) end
	local text, color, to = V.Line(kind, facts)
	if not text then return nil end
	local subject = facts.Side and facts.Side.EntIndex and facts.Side:EntIndex() or 0
	if not L[kind].Each and V.Hold(kind .. "#" .. tostring(subject), text, CurTime and CurTime() or os.clock()) then return nil end
	Send(text, color, to, facts.Side)
	if hook and hook.Run then hook.Run("TW_Told", kind, facts, text) end
	return text
end

-- Everyone has a reason, and says it. Once a second each squad's leader is given a name, what he is doing and why
-- (sv_reason_words.lua), networked on the man himself (cl_reason.lua draws it). A leader who comes to see a player
-- greets him by name, aloud. It only reads the war: no order, target or decision changes here.
-- tw_reason 0: none. tw_reason 2: also greet bots and, with tw_debug_print 1, print each new line (testing).
if not SERVER then return end

TW.Reason = TW.Reason or {}
local S = TW.Reason -- the words (sv_reason_words.lua) live in the same table
local IsValid, CurTime, ipairs, pairs = IsValid, CurTime, ipairs, pairs

local CV = CreateConVar("tw_reason", "1", FCVAR_ARCHIVE, "1 = each squad leader shows who he is and why he is there, and greets players by name. 2 = greet bots too and log it (testing).", 0, 2)

local GREET_DIST, GREET_AGAIN, GREET_GAP = 600, 240, 12
-- One stock Half-Life 2 line per voice, for a greeting that is a warning and for one that is not.
S.VOICES = {
	combine = { hostile = "npc/combine_soldier/vo/contact.wav", friendly = "npc/combine_soldier/vo/copythat.wav" },
	male = { hostile = "vo/npc/male01/watchout.wav", friendly = "vo/npc/male01/hi01.wav" },
	female = { hostile = "vo/npc/female01/watchout.wav", friendly = "vo/npc/female01/hi01.wav" },
}

S.Tagged = S.Tagged or {} -- [soldier] = the tag he carries
S.Kills = S.Kills or {}   -- [player key][side name] = men of that side this player has killed in this war
S.Met = S.Met or {}       -- [player key][leader name] = when that leader may greet him again
S.Quiet = S.Quiet or {}   -- [player key] = when the next greeting may reach him

local function Key(ply) return ply:SteamID64() or ply:Nick() end
local function Clean(text, max) return (tostring(text or ""):gsub("[%c]", " "):sub(1, max)) end

--- The man who speaks for Squad: its named commander when he walks with it, else its officer, else whoever is left.
function S.Leader(squad)
	local nem = TW.Nemesis
	local npc = squad.NemId and nem and nem.Field[squad.NemId]
	if IsValid(npc) and npc.TW_Squad == squad and npc:Health() > 0 then return npc end
	if IsValid(squad.Officer) and squad.Officer:Health() > 0 then return squad.Officer end
	for _, member in ipairs(squad.Members) do
		if IsValid(member) and member:Health() > 0 then return member end
	end
end

--- His name, and his commander record when he is one of the remembered.
local function NameOf(npc)
	local nem = TW.Nemesis
	if npc.TW_Nem and nem then
		local o = nem.Find(npc.TW_Nem)
		if o then return nem.RankName(o) .. " " .. o.Name, o end
	end
	return TW.L("reason.sergeant", "Sergeant %s", TW.Folk.Of(npc).Name)
end

local function PlaceAt(pos)
	local atlas = TW.Atlas
	if not (atlas and atlas.History and atlas.World and pos) then return nil end
	local cell = atlas.CellOf(atlas.World.Grid, pos.x, pos.y)
	return cell and atlas.World.Land[cell] or nil
end

--- The facts of Squad's leader at npc, for the words.
function S.Facts(squad, npc)
	local order, atlas = squad.Order, TW.Atlas
	local pos = order and order.Pos
	local f = {
		Here = atlas and atlas.NameOf and atlas.NameOf(npc:GetPos()) or nil,
		Armour = squad.Escort ~= nil,
	}
	if order then
		f.Type, f.Rule, f.Wreck, f.Probe = order.Type, order.Rule, order.Wreck ~= nil, order.Probe ~= nil
		f.Goal = pos and atlas and atlas.NameOf and atlas.NameOf(pos) or nil
		f.Near = pos ~= nil and npc:GetPos():DistToSqr(pos) < S.NEAR * S.NEAR
		if order.Type == "escort_player" and IsValid(squad.EscortPly) then f.Who = squad.EscortPly:Nick() end
		if order.Visit and IsValid(order.Visit) then f.Visit, f.Known, f.Who = true, order.Known, order.Visit:Nick() end
	end
	return f
end

--- Why Squad is there: what the ground it is bound for (else stands on) means to its side, or what it was sent to do.
function S.Why(squad, npc)
	local atlas, side = TW.Atlas, squad.Base:GetFactionName()
	local order = squad.Order
	local place = PlaceAt(order and order.Pos) or PlaceAt(npc:GetPos())
	local past = place and S.Past(atlas.History, atlas.Live, place, side, atlas.World.Places[place].Name)
	if past then return past end
	local rules = TW.Rules and TW.Rules.Now
	return S.Purpose(rules and rules.Purposes[side]) or ""
end

local function Log(...)
	if CV:GetInt() >= 2 then TW.MsgN("[TW] reason: " .. string.format(...)) end
end

local function Untag(npc)
	S.Tagged[npc] = nil
	if IsValid(npc) then npc:SetNW2String("TW_Tag", "") npc:SetNW2String("TW_Said", "") end
end

local function Tag(squad, npc)
	local name, officer = NameOf(npc)
	local facts = S.Facts(squad, npc)
	local doing, why = S.Doing(facts), S.Why(squad, npc)
	local color = squad.Base:GetColorObj()
	local tag = table.concat({ Clean(name, 48), color.r .. " " .. color.g .. " " .. color.b, Clean(doing, 90), Clean(why, 120) }, "\n")
	if S.Tagged[npc] ~= tag then
		S.Tagged[npc] = tag
		npc:SetNW2String("TW_Tag", tag)
		Log("%s (%s): %s. %s", name, squad.Base:GetFactionName(), doing, why)
	end
	return name, officer, doing
end

local function Voice(npc, squad, hostile)
	local nem, data = TW.Nemesis, TW.FactionData
	local school = nem and nem.School and nem.School(data and data.OfBase(squad.Base) or squad.Base:GetFactionName())
	local voice = S.VOICES[school == "combine" and "combine" or string.find(string.lower(npc:GetModel() or ""), "female", 1, true) and "female" or "male"]
	npc:EmitSound(hostile and voice.hostile or voice.friendly, 75)
end

local function Sees(npc, ply)
	return not util.TraceLine({ start = npc:GetPos() + Vector(0, 0, 60), endpos = ply:EyePos(), mask = MASK_BLOCKLOS_AND_NPCS, filter = { npc, ply } }).Hit
end

-- The nearest leader who sees him speaks first; one greeting at a time, each leader once in a long while. A man sent to
-- find him (sv_arrive.lua) speaks before any other, as soon as he is near enough.
local function Greet(ply, leaders)
	local key, now = Key(ply), CurTime()
	if not ply:Alive() or ply:GetObserverMode() ~= OBS_MODE_NONE then return end
	local at, met = ply:GetPos(), S.Met[key] or {}
	S.Met[key] = met
	local quiet = (S.Quiet[key] or 0) > now or TW.Arrive ~= nil and TW.Arrive.Awaited ~= nil and TW.Arrive.Awaited(ply)
	local best, bestD
	for _, l in ipairs(leaders) do
		local d, envoy = l.Npc:GetPos():DistToSqr(at), l.Squad.Visit == ply
		local may = envoy or not quiet and (met[l.Name] or 0) <= now
		if envoy and d < GREET_DIST * GREET_DIST then d = -1 end
		if d < GREET_DIST * GREET_DIST and may and (not bestD or d < bestD) and Sees(l.Npc, ply) then best, bestD = l, d end
	end
	if not best then return end
	local side, base = best.Squad.Base:GetFactionName(), best.Squad.Base
	local arrive, book = best.Squad.Visit == ply and TW.Arrive, TW.Acquaint
	local ground = TW.Atlas and TW.Atlas.NameOf and TW.Atlas.NameOf(at) or nil
	local hostile
	if arrive then hostile = arrive.WouldHunt(ply, base) else hostile = TW.PlayerHostileTo(ply, base) end
	local line = S.Greet({ Nick = Clean(ply:Nick(), 32), Hostile = hostile, Kills = S.Kills[key] and S.Kills[key][side],
		Grudge = best.Officer and best.Officer.Grudges["player:" .. ply:Nick()], Met = met[best.Name] ~= nil, Doing = best.Doing,
		Visit = arrive and (ground or TW.L("reason.this_ground", "this ground")) or nil, Known = book and book.Of(ply, side) })
	if arrive then arrive.Spoke(best.Squad) end
	if book and (CV:GetInt() >= 2 or not ply:IsBot()) then book.Met(ply, side, ground) end
	met[best.Name], S.Quiet[key] = now + GREET_AGAIN, now + GREET_GAP
	S.Seq = (S.Seq or 0) + 1
	best.Npc:SetNW2String("TW_Said", S.Seq .. "\n" .. Clean(line, 160))
	Voice(best.Npc, best.Squad, hostile)
	Log("%s says to %s: %s", best.Name, ply:Nick(), line)
end

function S.Think()
	if CV:GetInt() == 0 or not TW.CV.Enabled:GetBool() then
		for npc in pairs(S.Tagged) do Untag(npc) end
		return
	end
	local leaders, speaking = {}, {}
	for _, squad in ipairs(TW.Infantry.Squads) do
		-- creatures have no words, and a captive has no purpose of his own
		if IsValid(squad.Base) and not squad.Swarm and not squad.Captive then
			local npc = S.Leader(squad)
			if npc then
				local name, officer, doing = Tag(squad, npc)
				speaking[npc] = true
				if not npc:GetNoDraw() then leaders[#leaders + 1] = { Npc = npc, Squad = squad, Name = name, Officer = officer, Doing = doing } end
			end
		end
	end
	for npc in pairs(S.Tagged) do if not speaking[npc] then Untag(npc) end end
	for _, ply in ipairs(CV:GetInt() >= 2 and player.GetAll() or player.GetHumans()) do Greet(ply, leaders) end
end

timer.Create("TW_Reason", 1, 0, S.Think)

hook.Add("TW_NPCKilled", "TW_Reason", function(npc, attacker)
	local squad = npc.TW_Squad
	if not (IsValid(attacker) and attacker:IsPlayer() and squad and IsValid(squad.Base)) then return end
	local key, side = Key(attacker), squad.Base:GetFactionName()
	S.Kills[key] = S.Kills[key] or {}
	S.Kills[key][side] = (S.Kills[key][side] or 0) + 1
end)

-- A new war forgets the old one's blood.
hook.Add("PostCleanupMap", "TW_Reason", function() S.Tagged, S.Kills, S.Met, S.Quiet = {}, {}, {}, {} end)

return S

-- Commanders (the nemesis layer): every side is led by named people who are remembered. A side has a warlord and a few
-- officers; they rise on what they do, are cut down and carried off with scars (or die for good), hold grudges and take
-- each other's place. Their temperament changes how the side fights (N.Doctrine, N.Orders), never only how it is told.
-- Pure rules and words only, no engine calls: sv_nemesis.lua keeps the roster, cl_nemesis*.lua draws it.
-- An officer is a soul (sh_contracts.lua): Id, Name, Nature (temperament), Strength (renown), Deeds.
TW = TW or {}
local N = TW.Nemesis or {}
TW.Nemesis = N

N.VERSION, N.NET, N.ASK = 1, "tw_nemesis", "tw_nemesis_ask"
N.OFFICERS = 4           -- the warlord and three under them
N.MAX_FACTIONS, N.MAX_SCARS, N.MAX_STORY, N.MAX_FALLEN, N.MAX_GRUDGES, N.MAX_TROPHIES = 16, 6, 40, 8, 8, 6
N.RANK_AT = { 0, 12, 35, 80, 160 } -- renown at which each rank is reached

local Ranks = {
	combine = { "Enforcer", "Sector Sergeant", "Warden", "Overseer", "Marshal" },
	resistance = { "Runner", "Cell Sergeant", "Captain", "Commandant", "Old Man" },
	brood = { "Stray", "Stalker", "Alpha", "Sire", "Mother" },
	army = { "Sergeant", "Lieutenant", "Captain", "Major", "Colonel" },
}

local First = {
	resistance = { "Marta", "Ilya", "Bram", "Odette", "Kasimir", "Rhea", "Tomas", "Vesna", "Anton", "Perrin", "Hana", "Gregor", "Lida", "Osip", "Ruta", "Casper" },
	army = { "Dane", "Reyes", "Kovac", "Mercer", "Sato", "Vance", "Okafor", "Lindqvist", "Brandt", "Petrov", "Hale", "Ferreira", "Novak", "Adair", "Quill", "Stroud" },
	combine = { "Vigil", "Ash", "Lathe", "Cinder", "Pale", "Anvil", "Sable", "Hollow", "Grist", "Verdict", "Tallow", "Rivet" },
	brood = { "Gullet", "Husk", "Mire", "Chitter", "Bloat", "Splinter", "Marrow", "Silt", "Rot", "Clatter", "Maw", "Sump" },
}
local Last = {
	resistance = { "Vasko", "Holm", "Drozd", "Kettle", "Marek", "Sallow", "Brisk", "Orlov", "Fenn", "Duda", "Coyle", "Harrow" },
	army = { "", }, -- soldiers go by one name and their rank
}

-- Where they came from: never explained, only hinted at.
local Origins = {
	resistance = {
		"Walked out of the pump house the winter it flooded. Alone.",
		"Taught school until the school was requisitioned.",
		"Carries a ration card that belongs to someone else.",
		"Says the sirens used to mean something different.",
		"Buried nine people along the east dike and counted wrong.",
		"Ran salt past the checkpoints before there were checkpoints.",
		"Still winds a watch that stopped on the day of the evacuation.",
	},
	army = {
		"Deployed for six weeks. That was a long time ago.",
		"The unit on this soldier's patch was struck from the rolls.",
		"Last orders arrived water-damaged. Follows them anyway.",
		"Signed for forty men and returned with the paperwork.",
		"Will not say what was in the second convoy.",
		"Keeps a map with this valley drawn before it was built.",
	},
	combine = {
		"Designation reissued. The previous holder is not on file.",
		"Memory audit: two gaps, both listed as acceptable.",
		"Requested transfer to this sector. Cannot recall why.",
		"Voice modulator damaged. Has declined replacement.",
		"Reports a recurring image of a kitchen. Flagged, retained.",
		"Awarded for a pacification nobody can locate.",
	},
	brood = {
		"Came up through the drain after the water went black.",
		"Wears a wristwatch. Does not have a wrist.",
		"The others will not feed until it has.",
		"Returns to one doorway each night and waits.",
		"Hunters found its old nest lined with letters.",
		"Answers to a name when it hears one. Nobody knows which.",
	},
}

N.Mottoes = {
	resistance = { "WE REMEMBER THE WATER", "NOBODY IS COMING", "HOLD THE DRY GROUND", "OURS BEFORE THEM" },
	army = { "LAST ORDER STANDS", "NO ONE ROTATES OUT", "HOLD FOR RELIEF", "STILL IN THE FIELD" },
	combine = { "ORDER IS MERCY", "REPORT. COMPLY.", "THE SECTOR IS CALM", "NOTHING IS MISSING" },
	brood = { "", "", "", "" },
}

-- Temperaments: what a commander does with an army. Doctrine moves the side's profile (sh_doctrine.lua), Orders the
-- general's numbers (sv_general.lua). Each has a tell a watcher can see.
N.TEMPERS = { "butcher", "mason", "fox", "hound", "warden", "gambler" }
N.Temper = {
	butcher = { Label = "Butcher", Tell = "Attacks with thin odds and rarely breaks off.",
		Doctrine = { PushShare = { mul = 0.7 }, PushLead = { add = -0.08 }, CounterFor = { mul = 1.5 }, MainEvery = { add = -1 } },
		Orders = { AssaultRatio = 1.2, FallbackRatio = 0.65, ReserveFrac = 0.05 } },
	mason = { Label = "Mason", Tell = "Walls up every held yard before moving an inch.",
		Doctrine = { FortCells = { add = 4 }, FortPerCell = { add = 1 }, Posts = { add = 1 }, PushLead = { add = 0.08 } },
		Orders = { AssaultRatio = 2, DefendRatio = 1.8, ReserveFrac = 0.2 } },
	fox = { Label = "Fox", Tell = "Raids the edges, will not stand in a fair fight.",
		Doctrine = { MainEvery = { add = 2 }, CounterFor = { mul = 0.6 }, FortCells = { add = -2 } },
		Orders = { FallbackRatio = 1.15, EvadeRatio = 0.9, PressureFrac = 0.35 } },
	hound = { Label = "Hound", Tell = "Hunts whoever drew blood, however far they run.",
		Doctrine = { CounterFor = { mul = 1.4 }, PostReserve = { add = -40 } },
		Orders = { HuntMin = 45, HuntTol = 1500, RampageToll = 220 } },
	warden = { Label = "Warden", Tell = "Keeps men back and answers every probe in force.",
		Doctrine = { Posts = { add = 1 }, PostReserve = { add = 60 }, PushShare = { mul = 1.2 } },
		Orders = { ReserveFrac = 0.25, LocalFrac = 0.6, DefendRatio = 1.7 } },
	gambler = { Label = "Gambler", Tell = "Throws the reserve in and spends everything today.",
		Doctrine = { PushShare = { mul = 0.8 }, PostReserve = { mul = 0 }, Posts = { add = 1 } },
		Orders = { AssaultRatio = 1.2, ReserveFrac = 0, ProbeCost = 140 } },
}
-- A side whose warlord has just fallen hesitates: no new offensives, late attacks, early retreats.
N.HEADLESS = { Doctrine = { PushShare = { set = 1 }, PushLead = { set = 1 } }, Orders = { AssaultRatio = 2.6, FallbackRatio = 1.2, ReserveFrac = 0.3 } }
N.GRUDGE_BURNS = 3 -- grudge heat at which a warlord stops being careful

-- Offensives: a warlord marches on one enemy for PUSH_FOR s, then rests as long as their temperament asks.
N.PUSH_FIRST, N.PUSH_FOR = 20, 180
N.REST = { butcher = 60, gambler = 60, hound = 120, fox = 150, warden = 300, mason = 360 }

--- The enemy a warlord marches on: the one they hate most, else the nearest. Foes = { { Name, Dist }, ... }.
function N.PickTarget(chief, foes)
	local best, heat
	for _, foe in ipairs(foes) do
		local h = chief.Grudges[foe.Name] or 0
		if not best or h > heat or h == heat and foe.Dist < best.Dist then best, heat = foe, h end
	end
	return best
end

--- The school a faction's people are drawn from.
function N.School(faction)
	local key = type(faction) == "table" and tostring(faction.Look or faction.Id or ""):lower() or tostring(faction or ""):lower()
	if key == "combine" or key == "police" or key == "overwatch" then return "combine" end
	if key == "rebels" or key == "resistance" or key == "citizens" then return "resistance" end
	if key == "zombies" or key == "antlions" or key == "headcrabs" or key == "xen" then return "brood" end
	return "army"
end

local SIGNS = { "army", "combine", "resistance", "brood" }

--- Which emblem each side flies ({ [Name] = emblem }): its school's, or the first one nobody flies when a side of the
--- same school (first by name) already has it. By name, so the order the sides arrive in changes nothing.
function N.Emblems(sides)
	local order, out, used = {}, {}, {}
	for i, side in ipairs(sides) do order[i] = side end
	table.sort(order, function(a, b) return a.Name < b.Name end)
	for _, side in ipairs(order) do
		if not used[side.School] then out[side.Name], used[side.School] = side.School, true end
	end
	for _, side in ipairs(order) do
		if not out[side.Name] then
			local free = side.School
			for _, sign in ipairs(SIGNS) do if not used[sign] then free = sign break end end
			out[side.Name], used[free] = free, true
		end
	end
	return out
end

local function Pick(list, rand) return list[math.min(#list, math.floor(rand() * #list) + 1)] end

local function NameFor(school, rand, taken)
	local name
	for _ = 1, 12 do
		if school == "resistance" then name = Pick(First.resistance, rand) .. " " .. Pick(Last.resistance, rand)
		elseif school == "combine" then name = Pick(First.combine, rand) .. "-" .. math.floor(rand() * 89 + 11)
		elseif school == "brood" then name = "the " .. Pick(First.brood, rand)
		else name = Pick(First.army, rand) end
		if not (taken and taken[name]) then break end
	end
	return name
end

--- A new officer of School. Rand: () -> [0,1). Renown: where they start. Taken: names already in use.
function N.NewOfficer(id, school, rand, renown, taken)
	school = Ranks[school] and school or "army"
	local origin
	for _ = 1, 12 do -- two of one side do not share a past
		origin = Pick(Origins[school], rand)
		if not (taken and taken[origin]) then break end
	end
	return { Id = id, School = school, Name = NameFor(school, rand, taken), Nature = Pick(N.TEMPERS, rand), Strength = renown or 0,
		Origin = origin, Epithet = "", Kills = 0, Wrecks = 0, Falls = 0, Scars = {}, Grudges = {}, Trophies = {}, Deeds = {} }
end

function N.Rank(o)
	for i = #N.RANK_AT, 1, -1 do if (o.Strength or 0) >= N.RANK_AT[i] then return i end end
	return 1
end

function N.RankName(o) return (Ranks[o.School] or Ranks.army)[N.Rank(o)] end

--- "Captain Marta Vasko, the Drowned".
function N.Title(o)
	local title = N.RankName(o) .. " " .. o.Name
	if o.Epithet ~= "" then title = title .. ", " .. o.Epithet end
	return title
end

N.WORTH = { kill = 1, own_kill = 2, wreck = 6, assault = 10, repulsed = 4, post = 8, slew = 25, wounded = 3, day = 20, stand = 8 }

--- Credits O with one deed. Returns the new rank when the deed promoted them.
function N.Deed(o, kind)
	local before = N.Rank(o)
	o.Strength = math.min(100000, (o.Strength or 0) + (N.WORTH[kind] or 0))
	if kind == "kill" or kind == "own_kill" then o.Kills = o.Kills + 1 end
	if kind == "wreck" then o.Wrecks = o.Wrecks + 1 end
	if o.Epithet == "" then
		if o.Wrecks >= 3 then o.Epithet = "the Wreckmaker"
		elseif o.Kills >= 25 then o.Epithet = "the Reaper of the Line" end
	end
	local after = N.Rank(o)
	if after > before then return after end
end

local SCARS = {
	water = { { "Pulled out of the water grey and not breathing. Coughs still.", "the Drowned" }, { "Marsh rot took two fingers.", "Eightfingers" } },
	blast = { { "Half the face burned in the blast.", "the Burnt" }, { "Shrapnel still moving under the skin.", "Ironside" }, { "Deaf on the left since the shell.", "the Deaf" } },
	bullet = { { "A round through the jaw. Speaks through wire.", "Wirejaw" }, { "Lost an eye to a rifle shot.", "One-Eye" }, { "Walks on a pinned leg.", "the Limper" } },
	claws = { { "Throat laid open by claws, stitched with fishing line.", "the Stitched" }, { "Bitten. Insists it was not deep.", "the Bitten" } },
}

--- What becomes of O, cut down by Cause ("water", "blast", "bullet", "claws"): "dead", or "wounded" and the new scar.
--- Each scar already carried makes the next fall likelier to be the last.
function N.Fate(o, cause, rand)
	o.Falls = o.Falls + 1
	if rand() < math.min(0.7, 0.15 + 0.12 * #o.Scars) then return "dead" end
	local list = SCARS[cause] or SCARS.bullet
	local scar = Pick(list, rand)
	if #o.Scars >= N.MAX_SCARS then table.remove(o.Scars, 1) end
	o.Scars[#o.Scars + 1] = scar[1]
	if o.Epithet == "" then o.Epithet = scar[2] end
	return "wounded", scar[1]
end

--- O holds more against Key (a faction's name or "player:<name>"). Keeps the MAX_GRUDGES hottest.
function N.Grudge(o, key, heat)
	if type(key) ~= "string" or key == "" then return end
	o.Grudges[key] = math.min(9, (o.Grudges[key] or 0) + (heat or 1))
	local count, coldest = 0
	for k, v in pairs(o.Grudges) do
		count = count + 1
		if k ~= key and (not coldest or v < o.Grudges[coldest]) then coldest = k end
	end
	if count > N.MAX_GRUDGES and coldest then o.Grudges[coldest] = nil end
end

--- The warlord of Officers given the current one's id: they keep the seat until gone, or until a rival has half again
--- their renown and 20 more. Returns the officer and whether the seat was taken from a living holder.
function N.Chief(officers, chiefId)
	local chief, best
	for _, o in ipairs(officers) do
		if o.Id == chiefId then chief = o end
		if not best or o.Strength > best.Strength then best = o end
	end
	if not chief then return best, false end
	if best ~= chief and best.Strength > chief.Strength * 1.5 + 20 then return best, true end
	return chief, false
end

local function Move(value, how)
	if how.set then return how.set end
	return (value or 0) * (how.mul or 1) + (how.add or 0)
end

-- Fields that stay whole numbers, and the least each may be.
local WHOLE = { FortCells = 0, FortPerCell = 0, Posts = 0, PostReserve = 0, MainEvery = 1, CounterFor = 20 }

--- Profile (sh_doctrine.lua) as a warlord of temperament Temper runs it: a view over it with the moved fields. A side that
--- builds nothing (settler) or a warless field stays as it is; a profile with no posts or forts never gains them.
function N.Doctrine(profile, temper, headless)
	local out = setmetatable({}, { __index = profile })
	if not profile or (profile.PushShare or 0) >= 1 then return profile end
	local moves = headless and N.HEADLESS.Doctrine or N.Temper[temper] and N.Temper[temper].Doctrine
	for field, how in pairs(moves or {}) do
		local value = profile[field]
		if type(value) == "number" and not ((field == "Posts" or field == "FortCells" or field == "FortPerCell") and value == 0) then
			value = Move(value, how)
			if WHOLE[field] then value = math.max(WHOLE[field], math.floor(value + 0.5)) end
			out[field] = value
		end
	end
	return out
end

--- The general's numbers under that warlord. Heat: the warlord's hottest grudge against a side now on the field.
function N.Orders(temper, headless, heat)
	local from = headless and N.HEADLESS.Orders or N.Temper[temper] and N.Temper[temper].Orders or {}
	local out = {}
	for k, v in pairs(from) do out[k] = v end
	if not headless and (heat or 0) >= N.GRUDGE_BURNS then
		out.AssaultRatio = math.max(1.1, (out.AssaultRatio or 1.5) - 0.3)
		out.FallbackRatio = math.max(0.6, (out.FallbackRatio or 0.9) - 0.15)
	end
	return out
end

local Lines = {
	march = {
		resistance = { "We're going to %s. Boots on.", "Enough waiting. %s, today." },
		army = { "Advance on %s. Move out.", "Objective is %s. Raiders lead." },
		combine = { "Offensive authorised against %s.", "%s scheduled for correction." },
		brood = { "Every throat on the channel turns toward %s.", "A dragging sound, heading for %s." },
	},
	arrive = {
		resistance = { "Eyes up. I'm on the line.", "Stay low in the reeds. I'll tell you when.", "Same ground. Different day. Move." },
		army = { "Taking the field. Close it up.", "On me. Check your spacing.", "We hold until relieved." },
		combine = { "Command element deployed. Resume order.", "I am present. Deviation will cease.", "Sector under direct supervision." },
		brood = { "A long, wet breathing on the open channel.", "Something taps the microphone. Twice.", "The channel fills with chittering." },
	},
	rival = {
		resistance = { "%s. Still breathing? I can fix that.", "That's %s out there. Nobody else shoots." },
		army = { "Contact is %s. This one's mine.", "%s again. I owe that one." },
		combine = { "Subject %s identified. Priority raised.", "%s: previous correction was insufficient." },
		brood = { "A voice, badly copied, saying: %s.", "The channel repeats %s, over and over." },
	},
	player = {
		resistance = { "You. I remember what you did. So does this leg.", "%s. Come on. I've been waiting." },
		army = { "That's %s. All rifles, that one first.", "%s, you should not have left me alive." },
		combine = { "Anticitizen %s recognised. Containment authorised.", "%s. Your file has been reopened." },
		brood = { "It says %s. In your voice.", "Something is calling for %s." },
	},
	returned = {
		resistance = { "Did you miss me? Back to work.", "Takes more than that." },
		army = { "Returned to duty. Don't ask.", "Patched. Moving." },
		combine = { "Unit repaired. Memory of incident retained.", "Resuming command." },
		brood = { "The same breathing, slower now.", "It has come back wrong." },
	},
	rise = {
		resistance = { "Somebody has to. It's me.", "No speeches. Dig." },
		army = { "I have command.", "New orders. Mine." },
		combine = { "Authority transferred. Continuity maintained.", "Predecessor deprecated." },
		brood = { "The others go quiet, then answer.", "A new voice. The rest follow it." },
	},
}

--- A line O would say of Kind about Subject.
function N.Line(o, kind, subject, rand)
	local set = Lines[kind] and Lines[kind][o.School]
	if not set then return "" end
	local text = Pick(set, rand)
	if text:find("%s", 1, true) then text = text:format(tostring(subject or "you")) end
	return text
end

-- Gear worn on the back is fitted to the model that wears it (cl_nemesis.lua measures its torso hitboxes).
N.GEAR_GAP, N.GEAR_DEEPEST, N.GEAR_UPRIGHT = 0, 14, 0.8
N.GEAR_TRIM = { group03 = -2.2 } -- model path part -> how much looser its torso hitboxes are than its back

--- How far behind the spine bone gear must sit, from how upright the torso is (1 = straight) and the depths of its
--- hitbox corners behind that bone. Nil when this body should wear nothing: bent over, no torso, or not man-shaped.
function N.Fit(upright, depths)
	if upright < N.GEAR_UPRIGHT or #depths == 0 then return nil end
	local deepest = 0
	for _, d in ipairs(depths) do deepest = math.max(deepest, d) end
	if deepest > N.GEAR_DEEPEST then return nil end
	return deepest + N.GEAR_GAP
end

local function Str(v, max) if type(v) ~= "string" then return "" end return (v:gsub("%c", "")):sub(1, max) end
local function Num(v, lo, hi) v = tonumber(v) if not v or v ~= v then return lo end return math.max(lo, math.min(hi, v)) end
local function List(v, max, each)
	local out = {}
	for _, item in ipairs(type(v) == "table" and v or {}) do
		local clean = each(item)
		if clean ~= nil then out[#out + 1] = clean end
	end
	while #out > max do table.remove(out, 1) end
	return out
end

local function CleanOfficer(o)
	if type(o) ~= "table" or Str(o.Id, 16) == "" or Str(o.Name, 40) == "" then return nil end
	local grudges, count = {}, 0
	for k, v in pairs(type(o.Grudges) == "table" and o.Grudges or {}) do
		if count < N.MAX_GRUDGES and type(k) == "string" then grudges[Str(k, 48)], count = Num(v, 0, 9), count + 1 end
	end
	return { Id = Str(o.Id, 16), Name = Str(o.Name, 40), School = Ranks[o.School] and o.School or "army", Nature = N.Temper[o.Nature] and o.Nature or "warden",
		Strength = Num(o.Strength, 0, 100000), Origin = Str(o.Origin, 120), Epithet = Str(o.Epithet, 32), Kills = Num(o.Kills, 0, 1e6), Wrecks = Num(o.Wrecks, 0, 1e6),
		Falls = Num(o.Falls, 0, 1e6), Scars = List(o.Scars, N.MAX_SCARS, function(s) return type(s) == "string" and Str(s, 100) or nil end),
		Grudges = grudges, Trophies = List(o.Trophies, N.MAX_TROPHIES, function(s) return type(s) == "string" and Str(s, 60) or nil end), Deeds = {},
		Rival = Str(o.Rival, 16) ~= "" and Str(o.Rival, 16) or nil }
end

--- A saved state made safe: { Next, Sides = { [side name] = { Chief, Officers, Fallen, Story } } }.
function N.Clean(data)
	local out = { Version = N.VERSION, Next = 1, Sides = {} }
	if type(data) ~= "table" or type(data.Sides) ~= "table" then return out end
	out.Next = math.floor(Num(data.Next, 1, 1e9))
	local count = 0
	for name, side in pairs(data.Sides) do
		if count >= N.MAX_FACTIONS then break end
		if type(name) == "string" and type(side) == "table" then
			count = count + 1
			local officers = {}
			for _, o in ipairs(type(side.Officers) == "table" and side.Officers or {}) do
				local clean = #officers < N.OFFICERS and CleanOfficer(o)
				if clean then officers[#officers + 1] = clean end
			end
			out.Sides[Str(name, 48)] = { Chief = Str(side.Chief, 16), Officers = officers,
				Fallen = List(side.Fallen, N.MAX_FALLEN, function(s) return type(s) == "string" and Str(s, 120) or nil end),
				Story = List(side.Story, N.MAX_STORY, function(s) return type(s) == "string" and Str(s, 160) or nil end) }
		end
	end
	return out
end

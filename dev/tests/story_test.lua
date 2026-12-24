-- The story a preset tells (sh_presets.lua, sv_presets.lua): an invader lands at the map's edge (sv_war_place.lua via
-- TW.NetCheck.EdgePoint), a base falls when its enemies hold its yard and the war is won (sv_siege.lua), a hidden camp
-- is found and an occupier escalates (sv_camp.lua), thieves take vehicles left standing (sv_steal.lua), and squads
-- ride with the player and point the way (sv_hitch.lua).
return function(check, root)
	local saved = {
		Match = TW.Match, Arrive = TW.Arrive, Nearest = TW.NearestEnemyBase, Presets = TW.Presets, Siege = TW.Siege, Camp = TW.Camp, Steal = TW.Steal, Hitch = TW.Hitch, War = TW.War, Escort = TW.Escort,
		Units = TW.Units, Infantry = TW.Infantry, ActiveBases = TW.ActiveBases, BasesHostile = TW.BasesHostile, PlayerBase = TW.PlayerBase,
		Notify = TW.Notify, NotifySide = TW.NotifySide, NotifyPlayer = TW.NotifyPlayer, WarNav = TW.WarNavCandidates, Convars = TW.Convars, Unregister = TW.UnregisterBase,
		Color = Color, SetGlobal2String = SetGlobal2String, Humans = player.GetHumans, random = math.random,
	}
	Color = Color or function(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
	local globals = {}
	SetGlobal2String = function(key, value) globals[key] = value end
	local said, sideSaid, plySaid = {}, {}, {}
	TW.Notify = function(text) said[#said + 1] = text end
	TW.NotifySide = function(base, text) sideSaid[#sideSaid + 1] = { base, text } end
	TW.NotifyPlayer = function(ply, text) plySaid[#plySaid + 1] = { ply, text } end
	local function Said(list, piece)
		for _, line in ipairs(list) do if string.find(type(line) == "table" and line[2] or line, piece, 1, true) then return true end end
		return false
	end

	-- Bases ---------------------------------------------------------------------------------------------------------
	local bases = {}
	local function Base(name, x, y, alliance)
		local b = { Valid = true, name = name, pos = Vector(x, y, 0), active = true, nw = {}, alliance = alliance or 0, points = 100, income = 1, held = 0, war = true }
		function b:GetPos() return self.pos end
		function b:GetExclusion() return 600 end
		function b:GetFactionName() return self.name end
		function b:GetWarMade() return self.war end
		function b:SetBaseActive(v) self.active = v end
		function b:GetBaseActive() return self.active end
		function b:GetAlliance() return self.alliance end
		function b:SetNW2Bool(k, v) self.nw[k] = v end
		function b:GetNW2Bool(k, d) if self.nw[k] == nil then return d end return self.nw[k] end
		function b:SetNW2Float(k, v) self.nw[k] = v end
		function b:SetNW2Int(k, v) self.nw[k] = v end
		function b:GetPoints() return self.points end
		function b:SetPoints(v) self.points = v end
		function b:GetIncomeMult() return self.income end
		function b:SetIncomeMult(v) self.income = v end
		function b:GetRegionsHeld() return self.held end
		function b:Remove() self.Valid = false end
		bases[#bases + 1] = b
		return b
	end
	TW.ActiveBases = function()
		local out = {}
		for _, b in ipairs(bases) do if b.Valid ~= false and not b.Unregistered then out[#out + 1] = b end end
		return out
	end
	TW.UnregisterBase = function(b) b.Unregistered = true end
	TW.BasesHostile = function(a, b)
		if a == b or not (IsValid(a) and IsValid(b)) then return false end
		return a.alliance == 0 or a.alliance ~= b.alliance
	end
	local joined = {}
	TW.PlayerBase = function(ply) return joined[ply] end

	-- Presets: the story's flags are where the story needs them -------------------------------------------------------
	dofile(root .. "lua/tw/sh_presets.lua")
	local P = TW.Presets
	local edges, nextOk = 0, true
	for _, side in ipairs(P.Find("invasion").Sides) do if side.Edge then edges = edges + 1 end end
	for _, preset in ipairs(P.List) do
		check(preset.Coming == nil, "presets: " .. preset.Id .. " lacks nothing it promises")
		for _, id in pairs(preset.Next or {}) do if not P.Find(id) then nextOk = false end end
	end
	check(edges == 1 and P.Find("invasion").Sides[2].Edge == true, "presets: the invader (and only it) lands at the edge")
	check(nextOk and P.Find("invasion").Next[1] == "rebellion", "presets: every next war exists; a rebel win in the invasion leads to the rebellion")
	local splinter = P.Find("rebellion").Sides[2]
	check(splinter.Hidden and splinter.Thieves and not P.Find("rebellion").Sides[1].Hidden, "presets: the splinter hides and steals, the rebels do neither")
	check(P.Find("occupation").Sides[1].Escalate == true, "presets: the occupier escalates")

	-- Starting a preset passes the edge side and gives each base its side's flags.
	local started
	TW.War = { Start = function(_, args) started = args end, End = function() end, Say = function() end }
	TW.Convars = {}
	dofile(root .. "lua/tw/sv_presets.lua")
	P.Start({}, "invasion")
	check(started and started.edge == 2 and started.preset == "invasion" and started.sides == 2, "presets: the invasion starts with its invader landing at the edge")
	-- A war running: it ends first, and its bases have left the list when the new one is placed.
	local countAtStart
	started, bases = nil, { { Valid = true } }
	TW.War.End = function() bases = {} end
	TW.War.Start = function(_, args) started, countAtStart = args, #TW.ActiveBases() end
	P.Start({ Valid = true }, "rebellion")
	check(started and started.preset == "rebellion" and countAtStart == 0, "presets: a running war ends first, then the new one starts")
	local rebels, splinterBase = Base("Resistance", 0, 0), Base("The Splinter", 5000, 0)
	function rebels:TakeFaction() end
	function rebels:ApplyConfig() end
	splinterBase.TakeFaction, splinterBase.ApplyConfig = rebels.TakeFaction, rebels.ApplyConfig
	P.ApplySides({ rebels, splinterBase }, P.Find("rebellion"))
	check(splinterBase.TW_Preset.Side == 2 and splinterBase.TW_Preset.Thieves and splinterBase.nw.TW_Hidden == true and rebels.nw.TW_Hidden == false,
		"presets: each base learns its side and flags; only the splinter's camp is hidden")
	bases = {}

	-- Landing: the far edge or corner of the open ground, named by compass ---------------------------------------------
	local NC = TW.NetCheck
	local cands = { Vector(0, 0, 0), Vector(4000, 100, 0), Vector(-3000, 0, 0), Vector(100, 3500, 0), Vector(2500, 2600, 0) }
	local east, ne = NC.EdgePoint(cands, 0, 0, 0), NC.EdgePoint(cands, 0, 0, 45)
	check(east.x == 4000 and ne.x == 2500 and NC.EdgePoint({}, 0, 0, 0) == nil, "landing: the open ground farthest toward the side, or the corner")
	check(NC.Compass(1, 0) == "east" and NC.Compass(0, 1) == "north" and NC.Compass(-1, -1) == "south-west" and NC.Compass(1, -0.1) == "east",
		"landing: the compass names the side it landed on")

	-- Siege -----------------------------------------------------------------------------------------------------------
	dofile(root .. "lua/tw/sv_siege.lua")
	dofile(root .. "lua/tw/sv_match.lua")
	hook.Remove("TW_WarWon", "TW_Match") -- it writes a file
	local S = TW.Siege
	check(S.Step(100, 6, 0, 2) < 100 and S.Step(100, 6, 3, 2) == 100 and S.Step(50, 0, 0, 2) == 52 and S.Step(99.5, 0, 0, 2) == 100,
		"siege: enemies alone in the yard wear the hold down; any defender holds it; an empty yard mends")
	check(S.Step(100, 1000, 0, 1) == S.Step(100, S.CAP, 0, 1) and S.Step(0.01, 50, 0, 2) == 0, "siege: the drain is capped and stops at 0")
	check(S.Crossed(80, 70) == 75 and S.Crossed(97, 30) == 50 and S.Crossed(70, 60) == nil and S.Crossed(40, 60) == nil, "siege: the lowest mark passed going down is told, once")
	local units, squads = {}, {}
	TW.Units = { All = function() return units end, ForBase = function(b) local out = {} for _, u in ipairs(units) do if u.Base == b and u.Alive then out[#out + 1] = u end end return out end }
	TW.Infantry = { Squads = squads, SetOrder = function(s, o) s.Order = o end, Attach = function(s, u) s.Escort = u end }
	local rebelsB, combine = Base("Resistance", 0, 0), Base("Combine", 8000, 0)
	rebelsB.TW_Preset, combine.TW_Preset = { Id = "invasion", Side = 1 }, { Id = "invasion", Side = 2 }
	local function Unit(base, x, y)
		local u = { Base = base, Pos = Vector(x, y, 0), Alive = true, Activated = true, Vel = Vector(0, 0, 0), LastHit = -100, Ents = {} }
		function u:SetOrder(o) self.Order = o if o and o.Type == "retreat" then self.Errand = nil end end
		units[#units + 1] = u
		return u
	end
	local function Squad(base, x, y, men)
		local members = {}
		for i = 1, men do members[i] = { Valid = true, GetPos = function() return Vector(x, y, 0) end } end
		local s = { Base = base, Pos = Vector(x, y, 0), Members = members }
		squads[#squads + 1] = s
		return s
	end
	local rebelTank, rebelSquad = Unit(rebelsB, 7700, 0), Squad(rebelsB, 7800, 200, 4)
	local foe, friend = S.Weigh(combine, 900, units, squads, {}, TW.BasesHostile, TW.PlayerBase)
	check(foe == S.UNIT + 4 * S.SOLDIER and friend == 0, "siege: a vehicle and four men count against the base")
	local guard = Squad(combine, 8100, 0, 2)
	foe, friend = S.Weigh(combine, 900, units, squads, {}, TW.BasesHostile, TW.PlayerBase)
	check(friend == 2, "siege: its own men count for it")
	table.remove(squads)
	guard.Members = {}
	-- Hits: an enemy's shot wears it down, a friend's does not, a player on no side counts as an enemy.
	local function By(attacker) return { GetAttacker = function() return attacker end } end
	TW.CV = TW.CV or {}
	TW.CV.BaseHealth = { GetFloat = function() return 1000 end }
	TW.TWOwner = function(ent) return ent and ent.TW_Squad and ent.TW_Squad.Base end
	TW.DamageCredit = function(ent) return ent and ent.IsPlayer and ent:IsPlayer() and ent or nil end
	TW.Provoke = function() end
	PrintMessage = function(_, text) error("a siege wrote to the chat: " .. text) end
	local stranger = { Valid = true, IsPlayer = function() return true end }
	local ally = { Valid = true, IsPlayer = function() return false end, TW_Squad = { Base = combine } }
	S.Hit(combine, 200, By(ally))
	S.Hit(combine, 200, By(nil))
	check(S.Hold(combine) == 100, "siege: its own side's shots and stray damage do nothing")
	S.Hit(combine, 250, By(stranger))
	check(S.Hold(combine) == 75, "siege: an enemy's damage comes off its health")
	local match = TW.Match
	check(match.Sides[combine].Hold == 25, "siege: what a player did is known as a player's")
	match.Sides[rebelsB] = { Lean = 0, Edge = 2, Hold = 0, Army = 0 }
	S.Hit(combine, 50, By({ Valid = true, IsPlayer = function() return false end, TW_Squad = { Base = rebelsB } }))
	check(S.Hold(combine) == 65 and match.Sides[combine].Hold == 25, "siege: the weaker side's hits count for more")
	match.Sides = {}
	S.Set(combine, 75, 5)
	combine.LocalToWorld = function(_, v) return Vector(8000 + v.x, v.y, v.z) end
	local gunner = { Base = rebelsB, Pos = Vector(5000, 0, 0), CanSee = function() return true end }
	local own = { Base = combine, Pos = Vector(7900, 0, 0), CanSee = function() return true end }
	check(S.InSight(gunner, 4000) == combine and S.InSight(gunner, 2000) == nil and S.InSight(own, 4000) == nil,
		"siege: a vehicle shells the enemy base in its reach, never its own")
	-- Falling: withdraw, then leave; the war is won and the next war is offered.
	TW.WarNavCandidates = function() return { Vector(9000, 0, 0), Vector(-9000, 0, 0) } end
	local comTank, comSquad = Unit(combine, 8000, 300), Squad(combine, 8200, -300, 3)
	S.Set(combine, 30, 10)
	check(Said(sideSaid, "under attack: 50%") and Said(sideSaid, "base is breaking"), "siege: both sides hear when the hold falls through a mark")
	S.Set(combine, 0, 10)
	check(combine.TW_FallAt == 10 + S.WITHDRAW_S and combine.active == false and combine.nw.TW_Fallen == true,
		"siege: at 0 the base is destroyed, stops buying")
	check(comTank.Order.Type == "retreat" and comTank.Order.Pos.x == 9000 and comTank.Errand == true and comSquad.Order.Withdraw and (comSquad.Errand or 0) > 10,
		"siege: its army withdraws away from the enemy, on an errand its general leaves alone")
	check(rebelTank.Order == nil, "siege: the winner's army is not touched")
	S.Tick(10 + S.WITHDRAW_S - 1)
	check(combine.Valid ~= false, "siege: the fallen base stays while its army withdraws")
	S.Tick(10 + S.WITHDRAW_S)
	check(combine.Unregistered and combine.Valid == false and globals.TW_NextWar == "rebellion", "siege: then it leaves, the war is won, and the rebellion is offered next")
	check(S.NextWar("invasion", 2) == "occupation" and S.NextWar("battle", 1) == nil and S.NextWar("nope", 1) == nil, "siege: the next war follows who won, and only presets that name one")
	local stay = Base("Hand placed", 0, 9000)
	stay.war = false
	-- The clock: past half its time the base doing worst wears down to nothing by the time it is up, and nothing mends.
	units, squads = {}, {}
	TW.Infantry.Squads, stay.TW_Hold, rebelsB.TW_Hold = squads, 40, 90
	match.Now, match.Worst = { N = 2, Falls = 1, End = 1600, From = 1000, Due = 1600 }, stay
	S.Tick(1200)
	check(S.Hold(stay) == 42 and match.Heat(1300) == 0.5, "clock: until then bases mend and nothing burns")
	for now = 1300, 1596, 2 do S.Tick(now) end
	check(S.Hold(stay) > 0 and S.Hold(stay) < 3 and S.Hold(rebelsB) == 92, "clock: the worst base wears down, the other stands")
	S.Tick(1598) S.Tick(1600)
	check(stay.TW_FallAt ~= nil and rebelsB.TW_FallAt == nil, "clock: it falls when the time is up")
	stay.TW_FallAt, stay.TW_Hold, match.Now, match.Worst = nil, nil, nil, nil
	TW.CV.BaseHealth.GetFloat = function() return 0 end
	S.Hit(stay, 5000, By(stranger))
	check(S.Hold(stay) == 100 and not S.Standing(stay), "siege: tw_base_health 0 leaves bases whole")
	TW.CV.BaseHealth.GetFloat = function() return 1000 end
	S.Hit(stay, 5000, By(stranger))
	check(stay.TW_FallAt ~= nil, "siege: a hand-placed base can be destroyed too")
	check(S.Winners({ rebelsB }, TW.BasesHostile) and not S.Winners({}, TW.BasesHostile) and not S.Winners({ rebelsB, stay }, TW.BasesHostile),
		"siege: a war is won only when the bases left are at peace")
	bases, units = {}, {}
	TW.Units.All = function() return units end
	for i = #squads, 1, -1 do squads[i] = nil end

	-- Hidden camp and escalation ---------------------------------------------------------------------------------------
	dofile(root .. "lua/tw/sv_camp.lua")
	local C = TW.Camp
	local home, camp, friendB = Base("Resistance", 0, 0), Base("The Splinter", 6000, 0), Base("Allies", 0, 6000, 7)
	camp.alliance = 7
	camp.TW_Preset = { Hidden = true }
	camp.nw.TW_Hidden = true
	check(not C.Known(camp, home) and C.Known(camp, camp) and C.Known(camp, friendB) and C.Known(home, camp), "camp: a hidden camp is unknown to its enemies only")
	said = {}
	C.Tick()
	check(C.Hidden(camp), "camp: no enemy near, it stays hidden")
	Unit(home, 4000, 0)
	C.Tick()
	check(not C.Hidden(camp) and Said(said, "hidden camp has been found, in the east"), "camp: an enemy coming near finds it, and everyone hears where")
	check(C.Level(2, 0) == 0 and C.Level(10, 9) == 0 and C.Level(10, 8) == 1 and C.Level(10, 6) == 2 and C.Level(10, 1) == 3, "camp: escalation steps with the share of its peak lost")
	local occupier = Base("Combine", 0, -6000)
	occupier.TW_Preset, occupier.income = { Escalate = true }, 1.4
	occupier.held = 10
	C.Tick()
	occupier.held = 5
	said = {}
	C.Tick()
	check(occupier.TW_Escalate.Level == 2 and math.abs(occupier.income - 1.4 * (1 + 2 * C.INCOME)) < 1e-9 and occupier.points == 100 + 2 * C.PURSE
		and occupier.nw.TW_Escalation == 2 and Said(said, "escalates (2 of 3)"), "camp: losing half its ground takes the occupier up two steps at once")
	occupier.held = 9
	C.Tick()
	check(occupier.TW_Escalate.Level == 2, "camp: taking ground back does not calm it")
	bases, units = {}, {}
	TW.Units.All = function() return units end

	-- Theft -----------------------------------------------------------------------------------------------------------
	dofile(root .. "lua/tw/sv_steal.lua")
	local St = TW.Steal
	local owner, thief = Base("Resistance", 0, 0), Base("The Splinter", 9000, 0)
	thief.TW_Preset = { Thieves = true }
	thief.GetColorObj = function() return { r = 200, g = 30, b = 40 } end
	TW.Units.SetFlag = TW.Units.SetFlag or function(plate, base) -- the core run loads the real one (sv_unit_spawn.lua)
		plate:SetNW2String("TW_FlagName", base:GetFactionName())
		plate:SetNW2Vector("TW_FlagColor", Vector(200, 30, 40))
	end
	local mark = Unit(owner, 4000, 0)
	local crew = { Valid = true, GetClass = function() return "acf_baseplate" end, SetNW2String = function(self, k, v) self[k] = v end, SetNW2Vector = function(self, k, v) self[k] = v end }
	mark.Ents = { crew }
	local h = TW.BasesHostile
	check(St.Stealable(mark, thief, 100, squads, h), "steal: an enemy vehicle standing alone can be stolen")
	mark.Vel = Vector(200, 0, 0)
	check(not St.Stealable(mark, thief, 100, squads, h), "steal: not one on the move")
	mark.Vel = Vector(0, 0, 0)
	mark.Target = { Visible = true }
	check(not St.Stealable(mark, thief, 100, squads, h) and St.Stealable(mark, thief, 100, squads, h, true), "steal: a crew with a target is not picked, but does not stop a theft under way")
	mark.Target = nil
	mark.Inserted = true
	check(not St.Stealable(mark, thief, 100, squads, h), "steal: never a player's own vehicle")
	mark.Inserted = nil
	check(not St.Stealable(mark, owner, 100, squads, h), "steal: never its own side's")
	local watchers = Squad(owner, 4200, 0, 3)
	check(not St.Stealable(mark, thief, 100, squads, h), "steal: not one its own squad stands guard by")
	watchers.Members = {}
	local thieves = Squad(thief, 6000, 0, 3)
	local busy = Squad(thief, 5500, 0, 3)
	busy.Errand = 1e9
	check(St.Free(thieves, 100) and not St.Free(busy, 100), "steal: a squad on another errand is not sent")
	St.Tick(100)
	local job = St.Jobs[thief]
	check(job and job.Squad == thieves and job.Unit == mark and thieves.Order.Steal == mark and thieves.Order.Type == "sweep", "steal: the free squad goes for it")
	for _, member in ipairs(thieves.Members) do member.GetPos = function() return Vector(4100, 0, 0) end end
	St.Tick(102)
	St.Tick(102 + St.GRAB_S - 1)
	check(mark.Base == owner, "steal: it takes a while at the hatches")
	sideSaid = {}
	St.Tick(102 + St.GRAB_S)
	check(mark.Base == thief and crew.TW_FlagName == thief:GetFactionName() and thieves.Escort == mark and St.Jobs[thief] == nil and thieves.Errand == nil,
		"steal: it changes sides where it stands, flag and all, the thieves its escort")
	check(crew.TW_FlagColor.x == 200 and crew.TW_FlagColor.z == 40, "steal: the flag carries its new colour, for whoever cannot see the thieves' base")
	check(Said(sideSaid, "stole a") and Said(sideSaid, "Guard the ones that stand still"), "steal: both sides hear of it")
	local mark2 = Unit(owner, 4000, 500)
	thieves.Escort = nil
	St.Tick(200)
	mark2.Vel = Vector(300, 0, 0)
	St.Tick(202)
	check(St.Jobs[thief] == nil and thieves.Errand == nil, "steal: a vehicle that drives off ends the theft")
	bases, units = {}, {}
	TW.Units.All = function() return units end
	for i = #squads, 1, -1 do squads[i] = nil end

	-- Riders ----------------------------------------------------------------------------------------------------------
	dofile(root .. "lua/tw/sv_hitch.lua")
	local H = TW.Hitch
	check(H.Way(H.Rel(1, 0, 10, 0)) == "ahead" and H.Way(H.Rel(1, 0, 0, 10)) == "left" and H.Way(H.Rel(1, 0, 0, -10)) == "right" and H.Way(H.Rel(1, 0, -10, 1)) == "behind",
		"riders: left is counter-clockwise from where the player looks")
	check(H.Way(H.Rel(0, 1, -10, 0)) == "left" and H.Way(H.Rel(-1, 0, 0, 10)) == "right", "riders: the way turns with the player's view")
	check(H.Call("left", 340, "tank") == "Rider: enemy tank on our left, 340 m!", "riders: the call says what, which way and how far")
	local mine, enemy = Base("Resistance", 0, 0), Base("Combine", 9000, 0)
	TW.Escort = { Release = function(s) s.EscortPly, s.Order = nil, nil end, AttackGoal = function() return nil end }
	local plate = { Valid = true, GetParent = function() return NULL end, GetVelocity = function() return { Length2D = function() return 0 end } end }
	local seat = { Valid = true, GetParent = function() return plate end, GetClass = function() return "prop_vehicle_prisoner_pod" end }
	local inCar = true
	local ply = { Valid = true, Alive = function() return true end, InVehicle = function() return inCar end, GetVehicle = function() return seat end,
		GetPos = function() return Vector(0, 0, 0) end, GetAimVector = function() return Vector(1, 0, 0) end }
	joined[ply] = mine
	player.GetHumans = function() return { ply } end
	local riders = Squad(mine, 300, 0, 3)
	local farOff = Squad(mine, 5000, 0, 3)
	math.random = function() return 0.99 end
	H.Tick(100)
	check(riders.EscortPly == nil, "riders: only sometimes")
	math.random = function() return 0 end
	plySaid = {}
	H.Tick(105)
	check(riders.EscortPly == ply and riders.Hitch == 105 + H.LIFE and riders.Order.Type == "escort_player" and farOff.EscortPly == nil and Said(plySaid, "climbing onto your vehicle"),
		"riders: the nearest squad of the player's side climbs on")
	local chairSeat = { Valid = true, GetParent = function() return NULL end, GetClass = function() return "prop_vehicle_prisoner_pod" end }
	local other = { Valid = true, Alive = ply.Alive, InVehicle = function() return true end, GetVehicle = function() return chairSeat end, GetPos = ply.GetPos, GetAimVector = ply.GetAimVector }
	joined[other] = mine
	player.GetHumans = function() return { ply, other } end
	H.Tick(110)
	check(farOff.EscortPly == nil, "riders: nobody rides a chair")
	-- Pointing: an enemy to the left; a gesture and the call, not repeated.
	ACT_SIGNAL_LEFT = 901
	local gestured
	riders.Officer = { Valid = true, SelectWeightedSequence = function() return 1 end, RestartGesture = function(_, act) gestured = act end }
	riders.Riding = true
	Unit(enemy, 0, 2000).Role = "tank"
	plySaid = {}
	H.Tick(115)
	check(gestured == 901 and Said(plySaid, "Rider: enemy tank on our left, 40 m!"), "riders: the leader points left and calls the tank")
	plySaid = {}
	H.Tick(125)
	check(not Said(plySaid, "Rider:"), "riders: the same call is not repeated at once")
	-- Leaving: once the player has been out of the vehicle a while.
	riders.Riding = nil
	inCar = false
	H.Tick(130)
	check(riders.EscortPly == ply, "riders: they wait for a player who just got out")
	plySaid = {}
	H.Tick(130 + H.OUT_S)
	check(riders.EscortPly == nil and riders.Hitch == nil and ply.TW_HitchNext == 130 + H.OUT_S + H.COOLDOWN and Said(plySaid, "hop off"), "riders: then they go back to their unit, and none come for a while")
	ACT_SIGNAL_LEFT = nil
	for _, name in ipairs({ "TW_Siege", "TW_Match", "TW_Camp", "TW_Steal", "TW_Hitch" }) do timer.Remove(name) end -- no later test's clock runs them
	hook.Remove("TW_BaseRemoved", "TW_Steal")
	for _, name in ipairs({ "TW_NPCKilled", "TW_UnitDied", "TW_WarWon" }) do hook.Remove(name, "TW_Match") end
	TW.Match, TW.Arrive, TW.NearestEnemyBase = saved.Match, saved.Arrive, saved.Nearest

	TW.Presets, TW.Siege, TW.Camp, TW.Steal, TW.Hitch, TW.War, TW.Escort = saved.Presets, saved.Siege, saved.Camp, saved.Steal, saved.Hitch, saved.War, saved.Escort
	TW.Units, TW.Infantry, TW.ActiveBases, TW.BasesHostile, TW.PlayerBase = saved.Units, saved.Infantry, saved.ActiveBases, saved.BasesHostile, saved.PlayerBase
	TW.Notify, TW.NotifySide, TW.NotifyPlayer, TW.WarNavCandidates, TW.Convars = saved.Notify, saved.NotifySide, saved.NotifyPlayer, saved.WarNav, saved.Convars
	TW.UnregisterBase = saved.Unregister
	Color, SetGlobal2String, player.GetHumans, math.random = saved.Color, saved.SetGlobal2String, saved.Humans, saved.random
end

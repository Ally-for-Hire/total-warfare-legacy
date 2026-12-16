-- Contracts (sv_contract.lua): each side with players is offered the enemy's most valuable vehicle as a target. Its
-- death pays the side half its price, and a player who kills it gets a contract on their career.
return function(check, root)
	-- Only the pure parts are tested here: the module's game tasks stay unscheduled (the test world has no players or
	-- sides for them).
	local savedCreate = timer.Create
	timer.Create = function() end
	dofile(root .. "lua/tw/sv_campaign.lua")
	dofile(root .. "lua/tw/sv_contract.lua")
	timer.Create = savedCreate
	local ct, camp = TW.Contract, TW.Campaign
	local mine, foe, ally = { Valid = true }, { Valid = true }, { Valid = true }
	local savedHostile = TW.BasesHostile
	TW.BasesHostile = function(a, b) return a ~= b and not (a == mine and b == ally) and not (a == ally and b == mine) end
	local cheap = { Alive = true, Activated = true, Base = foe, Price = 100 }
	local rich = { Alive = true, Activated = true, Base = foe, Price = 900 }
	local friend = { Alive = true, Activated = true, Base = ally, Price = 2000 }
	local dead = { Alive = false, Activated = true, Base = foe, Price = 5000 }
	check(ct.Pick(mine, { cheap, rich, friend, dead }) == rich, "contract: the enemy's most valuable live vehicle is the target")
	check(ct.Pick(mine, { friend }) == nil, "contract: never an ally")
	check(ct.Reward(rich) == 450, "contract: the reward is half the target's price")
	local r = camp.Clean(nil)
	camp.Credit(r, "1", "Ana", "v")
	local rec = camp.Credit(r, "1", "Ana", "c")
	check(rec.CK == 1 and rec.Score == camp.VEHICLE_SCORE + camp.CONTRACT_SCORE, "contract: a contract kill counts on the career on top of the vehicle")
	check(camp.Clean({ Players = { ["1"] = { Name = "A", CK = 2 } } }).Players["1"].Score == 2 * camp.CONTRACT_SCORE, "contract: contract kills survive the save")
	local function Src(f) local h = io.open(root .. f, "rb") local t = h:read("*a") h:close() return t end
	-- The player is a powerful friendly, not the game's focus: no contract mark is drawn.
	check(not Src("lua/tw/cl_hud.lua"):find('"TW_Contract"', 1, true) and not Src("lua/tw/cl_warmap.lua"):find('"TW_Contract"', 1, true),
		"contract: no contract mark on the HUD or the war map")
	-- No vehicle worth it: the officer of the enemy's biggest squad is the contract.
	local function Officer() return { Valid = true, TW_Officer = true, GetPos = function() return Vector(1, 2, 3) end, Health = function() return 50 end } end
	local small = { Base = foe, Members = { 1, 2 }, Officer = Officer() }
	local big = { Base = foe, Members = { 1, 2, 3, 4 }, Officer = Officer() }
	local allied = { Base = ally, Members = { 1, 2, 3, 4, 5 }, Officer = Officer() }
	local headless = { Base = foe, Members = { 1, 2, 3, 4, 5, 6 } }
	local t = ct.PickOfficer(mine, { small, big, allied, headless })
	check(t and t.Npc == big.Officer and t.Base == foe and t.Role == "officer" and t.Alive and t.Pos.z == 3, "contract: an enemy officer is the target when no vehicle is")
	check(ct.Reward(t) == math.floor(ct.OFFICER_PRICE * ct.SHARE), "contract: an officer pays a smaller reward")
	check(ct.PickOfficer(mine, { allied, headless }) == nil, "contract: never an ally's officer or a squad that lost its own")
	-- A squad that surrendered is prisoners (sv_infantry_ride.lua Inf.Surrender): its officer is no bounty.
	local caught = { Base = foe, Members = { 1, 2, 3, 4, 5, 6, 7 }, Officer = Officer(), Captive = true }
	caught.Officer.TW_Squad = caught
	check(ct.PickOfficer(mine, { small, caught }).Npc == small.Officer, "contract: never the officer of a squad that surrendered")
	big.Officer.TW_Squad = big
	big.Captive = true
	check(ct.Live and ct.Live(t).Alive == false, "contract: an officer whose squad surrenders stops being the target")
	local pts = 0
	mine.GetPoints, mine.SetPoints = function() return pts end, function(_, v) pts = v end
	ct.Of[mine] = t
	ct.NPCKilled(big.Officer)
	check(pts == 0, "contract: shooting a prisoner pays no bounty")
	ct.Of[mine], mine.GetPoints, mine.SetPoints = nil, nil, nil
	big.Captive = nil
	TW.BasesHostile = savedHostile
end

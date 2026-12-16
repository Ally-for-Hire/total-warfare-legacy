-- sv_infantry_posts.lua: each gun asks different ground; a holding squad spreads out and splits its arcs; a squad that
-- is fired on turns to face it.
return function(check, root)
	local saved = { Infantry = TW.Infantry, Brush = TW.Brush, Bases = TW.ActiveBases, Add = hook.Add, Trace = util.TraceLine, Contents = util.PointContents }
	TW.Infantry, TW.Brush, TW.ActiveBases = {}, nil, function() return {} end
	hook.Add = function() end
	dofile(root .. "lua/tw/sv_infantry_posts.lua")
	local inf = TW.Infantry
	util.PointContents = function() return 0 end
	util.TraceLine = function(data)
		local o = data.output
		if data.endpos.z < data.start.z - 100 then -- the ground probe
			o.Hit, o.StartSolid, o.HitNormal, o.HitPos = true, false, Vector(0, 0, 1), Vector(data.start.x, data.start.y, 0)
		else
			o.Hit, o.Fraction = false, 1
		end
		return o
	end

	local function Spot(reach, cover, brush, z)
		local s = { Pos = Vector(0, 0, z or 0), Cover = {}, Reach = {}, Brush = brush }
		for i = 1, 8 do s.Reach[i], s.Cover[i] = reach, cover end
		return s
	end

	check("posts: each gun wants its own ground", function()
		local anchor = Vector(0, 0, 0)
		local tower, ditch, thicket = Spot(3000, false, 0, 150), Spot(900, true, 0), Spot(200, false, 2)
		local function Best(role)
			local best, score = nil, -1e9
			for _, s in ipairs({ tower, ditch, thicket }) do
				local v = inf.PostScore(role, s, 1, anchor)
				if v > score then best, score = s, v end
			end
			return best
		end
		assert(inf.PostRole("weapon_crossbow") == "marksman" and Best("marksman") == tower, "the long high view")
		assert(Best("rifle") == ditch, "cover to shoot over")
		assert(Best("close") == thicket, "close brush")
		assert(inf.PostSkill({ Vet = 2 }) == 2 and inf.PostSkill({}) == 0)
	end)

	local function Man(weapon)
		local m = { WeaponClass = weapon, At = Vector(0, 0, 0) }
		m.IsValid = function() return true end
		m.GetPos = function(s) return s.At end
		m.SetLastPosition = function(s, p) s.Sent = p end
		m.SetSchedule = function() end
		return m
	end
	local members = { Man("weapon_smg1"), Man("weapon_smg1"), Man("weapon_ar2"), Man("weapon_smg1") }
	local squad = { Order = { Type = "garrison" }, Pos = Vector(0, 0, 0), Members = members, Base = {} }

	check("posts: a holding squad spreads out and splits its arcs, one man watching behind", function()
		inf.ForgetGround()
		for t = 1, 6 do inf.HoldGround(squad, members, Vector(0, 0, 0), t) end
		for i, m in ipairs(members) do
			assert(m.TW_Post, "man " .. i .. " has a spot")
			for j = 1, i - 1 do assert(m.TW_Post.Pos:DistToSqr(members[j].TW_Post.Pos) >= 100 * 100, "apart") end
		end
		local front = members[3].TW_Post.Dir -- the gunner watches the front
		assert(members[4].TW_Post.Dir == (front + 3) % 8 + 1, "rear guard")
		assert(members[2].TW_Post.Dir ~= front, "an arc of his own")
	end)

	check("posts: fired on, the squad turns that way; a marching squad takes cover too", function()
		squad.Order = { Type = "sweep" }
		assert(not inf.HoldGround(squad, members, Vector(5000, 0, 0), 20), "marching, it holds nothing")
		inf.Alarm(squad, Vector(0, 3000, 0), 21)
		assert(inf.HoldGround(squad, members, Vector(5000, 0, 0), 22), "now it does")
		assert(members[3].TW_Post.Dir == 3, "the gunner faces the shots (+y)")
	end)

	check("posts: any order is held once there, with some taking a knee in the open; busy orders are not", function()
		inf.ForgetGround()
		for _, m in ipairs(members) do m.TW_Post = nil end
		squad.Alarm, squad.Order = nil, { Type = "defend" }
		for t = 30, 35 do inf.HoldGround(squad, members, Vector(0, 0, 0), t) end
		assert(members[1].TW_Post and members[1].TW_Post.Low and not members[3].TW_Post.Low)
		squad.Order = { Type = "retreat" }
		assert(not inf.HoldGround(squad, members, Vector(0, 0, 0), 36))
		local other = { Order = { Type = "defend" }, Pos = Vector(0, 0, 0), Members = { Man("weapon_smg1") }, Base = {} }
		assert(inf.HoldGround(other, other.Members, Vector(0, 0, 0), 37))
		for _, m in ipairs(members) do assert(other.Members[1].TW_Post.Pos:DistToSqr(m.TW_Post.Pos) > 1, "not on another squad's spot") end
	end)

	check("posts: a squad with no walking route to its order takes position where it is", function()
		for _, m in ipairs(members) do m.TW_Post = nil end
		squad.Order = { Type = "garrison" }
		inf.Walkable = function() return false end
		assert(inf.HoldGround(squad, members, Vector(5000, 0, 0), 38))
		assert(members[1].TW_Post.Pos:Distance(squad.Pos) < 700)
		inf.Walkable = nil
	end)

	check("posts: a march that goes nowhere is given up for a while and position taken", function()
		for _, m in ipairs(members) do m.TW_Post = nil end
		squad.Order, squad.Made, squad.Dug = { Type = "last_stand" }, nil, nil
		local held
		for t = 100, 119 do held = inf.HoldGround(squad, members, Vector(5000, 0, 0), t) assert(not held, "still marching") end
		assert(inf.HoldGround(squad, members, Vector(5000, 0, 0), 120), "dug in")
		assert(inf.HoldGround(squad, members, Vector(5000, 0, 0), 150), "and stays")
		assert(not inf.HoldGround(squad, members, Vector(5000, 0, 0), 181), "then tries again")
	end)

	check("posts: a squad with no job holds where it stands", function()
		for _, m in ipairs(members) do m.TW_Post, m.GetEnemy = nil, function() end end
		local idle = { Pos = Vector(0, 0, 0), Members = members, Base = {} }
		for t = 40, 45 do inf.StandGround(idle, members, t) end
		assert(members[1].TW_Post and members[4].TW_Post)
	end)

	TW.Infantry, TW.Brush, TW.ActiveBases, hook.Add, util.TraceLine, util.PointContents =
		saved.Infantry, saved.Brush, saved.Bases, saved.Add, saved.Trace, saved.Contents
end

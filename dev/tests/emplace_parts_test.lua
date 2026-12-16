-- Emplacement parts (sv_emplace_parts.lua): a nest, a mortar pit and a SAM site are each built in three stages (cover,
-- weapon, kit) from installed models, in the side's own materials, mirrored and varied by the post, never from the old
-- stand-ins (a gas canister for a mortar, an air-to-air missile on a crate for a SAM) when anything better is installed.
return function(check, root)
	dofile(root .. "lua/tw/sv_emplace_parts.lua")
	local ep = TW.EmplaceParts
	check(ep and ep.Layout, "emplace parts: the layout exists")
	if not (ep and ep.Layout) then return end
	local all = function() return true end
	local function Pick(parts, role) for _, p in ipairs(parts) do if p.Role == role then return p end end end
	for _, kind in ipairs({ "mg", "mortar", "aa" }) do
		local parts = ep.Layout(kind, "rebels", 1, all)
		local stages, weapons, weapon = {}, 0, nil
		for _, p in ipairs(parts) do
			stages[p.Stage] = true
			if p.Weapon then weapons, weapon = weapons + 1, p end
		end
		check(#parts >= 6 and stages[1] and stages[2] and stages[3], "emplace parts: a " .. kind .. " goes up in three stages (" .. #parts .. " parts)")
		check(weapons == 1 and weapon.Stage == 2, "emplace parts: a " .. kind .. " has one weapon, set in the second stage")
		local stand = weapon and weapon.On and parts[weapon.On]
		check(stand and stand.Stage <= 2 and not stand.On, "emplace parts: a " .. kind .. "'s weapon sits on a stand on the ground")
		local cover = 0
		for _, p in ipairs(parts) do if p.Stage == 1 and p.F > 0 then cover = cover + 1 end end
		check(cover >= 2, "emplace parts: a " .. kind .. " has cover toward the enemy first")
	end
	-- Materials by side, and the real thing first
	local combine, rebels = ep.Layout("mg", "combine", 1, all), ep.Layout("mg", "rebels", 1, all)
	check(Pick(combine, "wall").Model:find("combine_barricade", 1, true) and not Pick(rebels, "wall").Model:find("combine", 1, true),
		"emplace parts: the Combine dig in behind their own barricades, others do not")
	check(Pick(rebels, "gun").Model == "models/machinegun/machinegun_20mm.mdl", "emplace parts: an installed real machine gun is used")
	local noAcf = function(model) return not (model:find("models/machinegun/", 1, true) or model:find("models/missiles/", 1, true) or model:find("models/mortar/", 1, true)) end
	check(Pick(ep.Layout("mg", "rebels", 1, noAcf), "gun").Model == "models/airboatgun.mdl", "emplace parts: without it, the stock mounted gun")
	check(Pick(ep.Layout("aa", "rebels", 1, all), "launcher").Model == "models/missiles/fim_92_4xrk.mdl", "emplace parts: a SAM site is a Stinger rack")
	check(Pick(ep.Layout("mortar", "rebels", 1, noAcf), "tube").Model ~= "models/props_c17/canister01a.mdl", "emplace parts: a mortar is not a gas canister while a tube is installed")
	-- Varied by the post: mirrored, and the same post always the same
	local a, b = ep.Layout("mortar", "rebels", 1, all), ep.Layout("mortar", "rebels", 2, all)
	local mirrored = false
	for i, p in ipairs(a) do if b[i] and p.S ~= 0 and b[i].S == -p.S then mirrored = true end end
	check(mirrored, "emplace parts: posts differ (one is the other's mirror)")
	local again = ep.Layout("mortar", "rebels", 1, all)
	check(again[1].Model == a[1].Model and again[#again].S == a[#a].S, "emplace parts: the same post is laid out the same way")
	check(#ep.Layout("mg", "rebels", 1, function() return false end) == 0, "emplace parts: nothing installed, nothing built")
	-- The pit follows the gun: the weapon and its stand lie inside the cover with room to spare, whatever the gun's size, and a
	-- bigger gun gets a bigger pit. Without the gun's bounds the cover keeps its plan places, which a big gun overruns.
	local function Box(x, y, z) return { mins = { x = -x / 2, y = -y / 2, z = 0 }, maxs = { x = x / 2, y = y / 2, z = z } } end
	local function Pit(gunX, gunY, withBounds)
		local bounds = { ["models/machinegun/machinegun_20mm.mdl"] = Box(gunX, gunY, 40), ["models/props_junk/wood_crate001a.mdl"] = Box(30, 30, 30),
			["models/props_wasteland/barricade002a.mdl"] = Box(64, 34, 64), ["models/props_c17/concrete_barrier001a.mdl"] = Box(21, 112, 48),
			["models/props/de_prodigy/tirestack.mdl"] = Box(40, 40, 40), ["models/props/de_prodigy/tirestack2.mdl"] = Box(40, 40, 40),
			["models/props_c17/oildrum001.mdl"] = Box(30, 30, 40) }
		local parts = ep.Layout("mg", "rebels", 1, all, withBounds and function(m) return bounds[m] end or nil)
		local wall, post, gun = Pick(parts, "wall"), Pick(parts, "post"), Pick(parts, "gun")
		local hf = ep.Half(bounds[wall.Model], wall.Yaw)
		local _, hs = ep.Half(bounds[post.Model], post.Yaw)
		local stand = parts[gun.On]
		return { Rear = wall.F - hf, Inner = math.abs(post.S) - hs, Front = stand.F + gunX / 2, Side = gunY / 2, Wall = wall.F, Post = math.abs(post.S) }
	end
	local small, large = Pit(40, 20, true), Pit(120, 60, true)
	check(small.Front + ep.CLEAR <= small.Rear + 1e-6 and small.Side + ep.CLEAR <= small.Inner + 1e-6, "emplace parts: a small gun sits inside its pit with room to spare")
	check(large.Front + ep.CLEAR <= large.Rear + 1e-6 and large.Side + ep.CLEAR <= large.Inner + 1e-6, "emplace parts: a large gun sits inside its pit with room to spare")
	check(large.Wall > small.Wall and large.Post > small.Post, "emplace parts: a bigger gun gets a bigger pit (wall " .. small.Wall .. " -> " .. large.Wall .. ", posts " .. small.Post .. " -> " .. large.Post .. ")")
	local fixed = Pit(120, 60, false)
	check(not (fixed.Front <= fixed.Rear and fixed.Side <= fixed.Inner), "emplace parts: without the gun's bounds a large gun overruns the plan's fixed pit")
end

-- Emplacement parts: what a machine-gun nest, a mortar pit and a SAM site (sv_emplace.lua) are built from, in three
-- stages a crew is seen working through: cover toward the enemy, then the weapon on its stand, then the kit that says
-- men live there (ammunition, drums, crates, a radio). Each role names models in order of preference and the first
-- installed one is used: the real weapon where an optional pack ships it (a weapons pack's machine gun, mortar and Stinger rack),
-- else a stock Half-Life 2 or PHX part. A side builds in its own materials (keyed by its faction Look, sh_factions.lua).
-- The post's seed mirrors the layout and picks among installed cover and kit models, so no two posts are the same and
-- one post is always the same. Pure Lua: EP.Layout(kind, look, seed, valid) -> parts; sv_emplace.lua places them.
TW = TW or {}
local EP = TW.EmplaceParts or {}
TW.EmplaceParts = EP

-- Cover by faction Look: Combine in its own barricades, rebels in timber, tyres and drums, the rest in concrete.
EP.COVER = {
	combine = { wall = { "models/props_combine/combine_barricade_short02a.mdl", "models/props_combine/combine_barricade_short03a.mdl" },
		post = { "models/props_combine/combine_barricade_short01a.mdl" } },
	rebels = { wall = { "models/props_wasteland/barricade002a.mdl", "models/props_c17/concrete_barrier001a.mdl" },
		post = { "models/props/de_prodigy/tirestack.mdl", "models/props/de_prodigy/tirestack2.mdl", "models/props_c17/oildrum001.mdl" } },
	default = { wall = { "models/props_phx/construct/concrete_barrier00.mdl", "models/props_c17/concrete_barrier001a.mdl" },
		post = { "models/props/de_prodigy/tirestack2.mdl", "models/props/de_prodigy/tirestack.mdl", "models/props_c17/oildrum001.mdl" } },
}
-- Kit and stands, the same for every side.
EP.KIT = {
	stand = { "models/props_junk/wood_crate001a.mdl" },
	pedestal = { "models/props_c17/oildrum001.mdl", "models/props_junk/wood_crate001a.mdl" },
	plate = { "models/props/de_prodigy/wood_pallet_01.mdl", "models/props_junk/wood_pallet001a.mdl" },
	ammo = { "models/props/de_prodigy/ammo_can_02.mdl", "models/props/de_prodigy/ammo_can_01.mdl", "models/props_junk/wood_crate001a.mdl" },
	box = { "models/props_junk/wood_crate002a.mdl", "models/props_junk/wood_crate001a.mdl" },
	drum = { "models/props_c17/oildrum001.mdl" },
	radio = { "models/props/cs_office/radio.mdl" },
}
-- Weapons: { model, pitch } in order of preference (pitch as Source: negative raises the nose; a model drawn upright,
-- like the PHX cannon, leans forward with a positive pitch).
EP.WEAPON = {
	gun = { { "models/machinegun/machinegun_20mm.mdl", 0 }, { "models/airboatgun.mdl", 0 }, { "models/props_combine/bunker_gun01.mdl", 0 } },
	tube = { { "models/mortar/mortar_120mm.mdl", -60 }, { "models/props_phx/misc/smallcannon.mdl", 25 }, { "models/props_c17/canister01a.mdl", 25 } },
	launcher = { { "models/missiles/fim_92_4xrk.mdl", -40 }, { "models/missiles/fim_92_2xrk.mdl", -40 }, { "models/props_phx/amraam.mdl", -40 } },
}
-- Models whose long side runs along their x: turned a quarter so a wall always lies across the line of fire.
EP.LONG_X = { ["models/props_phx/construct/concrete_barrier00.mdl"] = true, ["models/props_wasteland/barricade002a.mdl"] = true }

-- Each part: { role, stage, forward, side, yaw } in the emplacement's frame (x toward the enemy, y to its left), On =
-- the index of the part it stands on, Weapon = the part the gunner fires.
EP.PLANS = {
	mg = {
		{ "wall", 1, 46, 0, 0 }, { "post", 1, 26, 66, 25 }, { "post", 1, 26, -66, -25 },
		{ "stand", 2, 8, 0, 0 }, { "gun", 2, 0, 0, 0, On = 4, Weapon = true },
		{ "ammo", 3, -18, 28, 15 }, { "drum", 3, -38, -34, 0 }, { "box", 3, -44, 30, 80 },
	},
	mortar = {
		{ "wall", 1, 62, 0, 0 }, { "post", 1, 28, 62, 30 }, { "post", 1, 28, -62, -30 }, { "post", 1, -30, 66, -20 },
		{ "plate", 2, 0, 0, 0 }, { "tube", 2, 0, 0, 0, On = 5, Weapon = true },
		{ "ammo", 3, -34, 22, 10 }, { "ammo", 3, -36, -20, -15 }, { "box", 3, -60, -40, 70 },
	},
	aa = {
		{ "wall", 1, 58, 0, 0 }, { "post", 1, 28, 64, 25 }, { "post", 1, 28, -64, -25 },
		{ "pedestal", 2, 0, 0, 0 }, { "launcher", 2, 0, 0, 0, On = 4, Weapon = true },
		{ "box", 3, -42, 32, 80 }, { "radio", 3, 0, 0, 0, On = 6 }, { "ammo", 3, -30, -34, 0 },
	},
}

local function Installed(list, valid)
	local out = {}
	for _, model in ipairs(list or {}) do if valid(model) then out[#out + 1] = model end end
	return out
end

EP.CLEAR = 16 -- room left between the weapon and the cover round it (about a hand and a sleeve)

-- A part's half extent along the emplacement's F (toward the enemy) and S axes once turned Yaw degrees, from its model's
-- Bounds (mins, maxs tables of the model frame); nil when the bounds are unknown.
local function Half(bounds, yaw)
	if not (bounds and bounds.mins and bounds.maxs) then return nil end
	local hx, hy = (bounds.maxs.x - bounds.mins.x) / 2, (bounds.maxs.y - bounds.mins.y) / 2
	local c, s = math.abs(math.cos(math.rad(yaw))), math.abs(math.sin(math.rad(yaw)))
	return hx * c + hy * s, hx * s + hy * c
end
EP.Half = Half

-- The pit round the weapon: the cover's rows moved out until the weapon and what it stands on lie inside, with CLEAR to
-- spare. Wall: its inner face stands CLEAR past the weapon's front. Post: its inner face stands CLEAR off the weapon's
-- side. Rows keep their plan places when the weapon's bounds are unknown.
local function Fit(parts, index, plan, bounds)
	local function Origin(part) -- a part on another stands where that one does
		while part.On and parts[part.On] do part = parts[part.On] end
		return part.F, part.S
	end
	local front, side
	for i, row in ipairs(plan) do
		local at = index[i]
		if at and (row.Weapon or row[1] == "stand" or row[1] == "pedestal" or row[1] == "plate") then
			local part = parts[at]
			local b = bounds(part.Model)
			if b and b.mins and b.maxs then
				local hf, hs = Half(b, part.Yaw)
				local f, sd = Origin(part)
				front = math.max(front or -math.huge, f + (b.maxs.x + b.mins.x) / 2 + hf)
				side = math.max(side or 0, math.abs(sd) + hs)
			end
		end
	end
	if not front then return end
	for i, row in ipairs(plan) do
		local at = index[i]
		local part = at and parts[at]
		if part and (row[1] == "wall" or row[1] == "post") then
			local hf, hs = Half(bounds(part.Model), part.Yaw)
			if hf then
				if row[1] == "wall" then part.F = front + EP.CLEAR + hf
				else part.S = (part.S < 0 and -1 or 1) * (side + EP.CLEAR + hs) end
			end
		end
	end
end

--- The parts of a Kind emplacement for a side of Look, varied by Seed (an integer from the post), with only models
--- Valid(model) accepts: { Role, Stage, F, S, Yaw, Pitch, Model, On, Weapon }. Empty when its weapon or the weapon's
--- stand is not installed; a cover or kit part with no installed model is left out. Bounds (optional, model -> { mins,
--- maxs } or nil) sizes the pit from the weapon it holds (Fit).
function EP.Layout(kind, look, seed, valid, bounds)
	local plan = EP.PLANS[kind]
	if not plan then return {} end
	seed = math.floor(tonumber(seed) or 0)
	local mirror = seed % 2 == 0 and -1 or 1
	local cover = EP.COVER[look] or EP.COVER.default
	local parts, index = {}, {}
	for i, row in ipairs(plan) do
		local role, model, pitch = row[1], nil, 0
		if EP.WEAPON[role] then
			for _, pick in ipairs(EP.WEAPON[role]) do if valid(pick[1]) then model, pitch = pick[1], pick[2] break end end
		else
			local choices = Installed(cover[role] or EP.KIT[role], valid)
			model = choices[1] and choices[(seed + i) % #choices + 1]
		end
		local on = row.On and index[row.On]
		if (row.Weapon or role == "stand" or role == "pedestal" or role == "plate") and not model then return {} end
		if model and (not row.On or on) then
			local yaw = row[5] * mirror + (EP.LONG_X[model] and 90 or 0)
			parts[#parts + 1] = { Role = role, Stage = row[2], F = row[3], S = row[4] * mirror, Yaw = yaw, Pitch = pitch, Model = model,
				On = on, Weapon = row.Weapon or nil }
			index[i] = #parts
		end
	end
	if bounds then Fit(parts, index, plan, bounds) end
	return parts
end

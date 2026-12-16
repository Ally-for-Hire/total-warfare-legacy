-- ACF switches off a part whose body meets another part of the same vehicle (acf/combat/overlap_check_sv.lua), now and then,
-- so a war finds it minutes in. Every generated version 1 design, its turret parts turned all the way round, has none
-- deeper than TOL. Turret ring and gun are exempt there too.
return function(check, root)
	local saved = TW
	TW = { Print = function() end }
	-- an earlier test may leave `file` stubbed without Read; the chassis asks it for the track template
	local files, read = file, file and file.Read
	file = file or {}
	file.Read = read or function() return nil end
	-- the dupe's prop2mesh keys and the build's log line
	local made, crc, pack, json, count = util, util and util.CRC, util and util.Compress, util and util.TableToJSON, table.Count
	util = util or {}
	util.CRC = crc or function(text) return tostring(#text) end
	util.Compress = pack or function(text) return text end
	util.TableToJSON = json or function() return "{}" end
	table.Count = count or function(t)
		local n = 0
		for _ in pairs(t) do n = n + 1 end
		return n
	end
	for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sh_marks", "sv_rounds_table", "sv_rounds", "sv_plates", "sv_slabs", "sv_look", "sv_kit",
		"sv_chassis", "sv_toolkit", "sv_form", "sv_designer", "sv_pack", "sv_foundry", "sv_dress", "sv_dress_skin", "sv_dress_form", "sv_dress_wear" }) do
		dofile(root .. "lua/tw/" .. name .. ".lua")
	end
	local foundry = TW.Foundry
	local missing, first = {}, nil
	local obb = { -- the models' bounds as measured in engine: x0, y0, z0, x1, y1, z1
		["models/chairs_playerstart/sitpose.mdl"] = { -12.4, -27.5, -0.3, 12.4, 10.8, 52.1 },
		["models/acf/core/c_seated_m.mdl"] = { -11.6, -18.2, -0.3, 11.6, 18.2, 46 },
		["models/acf/core/c_seated_s.mdl"] = { -11.6, -25.2, -0.2, 11.6, 24.4, 33 },
		["models/acf/core/t_drive_e.mdl"] = { -4.7, -4.7, -7.6, 4.7, 4.7, 7.7 },
		["models/acf/core/t_drive_h.mdl"] = { -5.7, -5.7, -12.6, 5.7, 5.7, 7.6 },
		["models/acf/core/t_gyro.mdl"] = { -6.2, -6.2, -1.4, 6.2, 6.2, 3.2 },
		["models/props_c17/tv_monitor01.mdl"] = { -7.3, -11.2, -8.3, 7.3, 11.2, 8.3 },
	}
	local function V(t) return t.x, t.y, t.z end
	local function Box(ent)
		local po = ent.PhysicsObjects[0]
		local x, y, z = V(po.Pos)
		local ang = po.Angle or po.Ang
		local ud = ent.ACF_UserData or {}
		local o = obb[ent.Model]
		local lo, hi
		if ud.Size then
			lo, hi = { -ud.Size.x / 2, -ud.Size.y / 2, -ud.Size.z / 2 }, { ud.Size.x / 2, ud.Size.y / 2, ud.Size.z / 2 }
		elseif o then
			local s = ent.Class == "acf_turret_motor" and ud.CompSize or 1
			lo, hi = { o[1] * s, o[2] * s, o[3] * s }, { o[4] * s, o[5] * s, o[6] * s }
		else return nil end
		-- yaw only (crew, motors and crates sit upright; a quarter turn swaps the footprint)
		local yaw = math.rad(ang and ang.y or 0)
		local c, s = math.cos(yaw), math.sin(yaw)
		local pts = {}
		for _, p in ipairs({ { lo[1], lo[2] }, { hi[1], lo[2] }, { hi[1], hi[2] }, { lo[1], hi[2] } }) do
			pts[#pts + 1] = { x + p[1] * c - p[2] * s, y + p[1] * s + p[2] * c }
		end
		return { pts = pts, z0 = z + lo[3], z1 = z + hi[3] }
	end
	local function Depth(a, b) -- least overlap of two convex quads over their edge normals
		local least = math.huge
		for _, poly in ipairs({ a, b }) do
			for i = 1, #poly do
				local p, q = poly[i], poly[i % #poly + 1]
				local nx, ny = q[2] - p[2], p[1] - q[1]
				local len = math.sqrt(nx * nx + ny * ny)
				if len > 1e-6 then
					nx, ny = nx / len, ny / len
					local a0, a1, b0, b1 = math.huge, -math.huge, math.huge, -math.huge
					for _, v in ipairs(a) do local d = v[1] * nx + v[2] * ny a0, a1 = math.min(a0, d), math.max(a1, d) end
					for _, v in ipairs(b) do local d = v[1] * nx + v[2] * ny b0, b1 = math.min(b0, d), math.max(b1, d) end
					least = math.min(least, math.min(a1, b1) - math.max(a0, b0))
					if least <= 0 then return 0 end
				end
			end
		end
		return least
	end
	local function Turned(pts, ax, ay, a)
		local c, s, out = math.cos(a), math.sin(a), {}
		for i, p in ipairs(pts) do
			local dx, dy = p[1] - ax, p[2] - ay
			out[i] = { ax + dx * c - dy * s, ay + dx * s + dy * c }
		end
		return out
	end
	local function Label(ent)
		local ud = ent.ACF_UserData or {}
		return ent.Class:gsub("acf_", "") .. (ud.CrewTypeID and ":" .. ud.CrewTypeID or "")
	end
	local tol = 1
	local total, seen = 0, 0
	local factions = { "combine" }
	for id in pairs(foundry.STYLES) do if id ~= "combine" then factions[#factions + 1] = id end end
	table.sort(factions)
	for _, salt in ipairs({ 1, 2 }) do
		foundry.Salt = salt * 7717
		for _, fid in ipairs(factions) do
			local entries = foundry.Entries({ Id = fid, Name = fid, Roster = {} }, foundry.STYLES[fid])
			local ids = {} for id in pairs(entries) do ids[#ids + 1] = id end table.sort(ids)
			for _, id in ipairs(ids) do
				local recipe = entries[id].Generated
				recipe.Version = 1
				local dupe, why = foundry.Dupe(recipe)
				if not dupe then missing[#missing + 1] = id .. " " .. tostring(why) else
					seen = seen + 1
					local ents, ring = dupe.Entities, nil
					for i, e in pairs(ents) do
						if e.Class == "acf_turret" and tostring(e.ACF_UserData.Turret.Type):find("Horizontal") then ring = i end
					end
					local function InTurret(i)
						local p, guard = ents[i].BuildDupeInfo and ents[i].BuildDupeInfo.DupeParentID, 0
						while p and ents[p] and guard < 10 do
							if p == ring then return true end
							p, guard = ents[p].BuildDupeInfo and ents[p].BuildDupeInfo.DupeParentID, guard + 1
						end
						return false
					end
					local list = {}
					for i, e in pairs(ents) do
						if tostring(e.Class):sub(1, 4) == "acf_" and e.Class ~= "acf_turret" and e.Class ~= "acf_gun" then
							local b = Box(e)
							if b then list[#list + 1] = { i = i, e = e, box = b, turret = ring and InTurret(i) or false } end
						end
					end
					local ax, ay = 0, 0
					if ring then local p = ents[ring].PhysicsObjects[0].Pos ax, ay = p.x, p.y end
					local bad = 0
					for m = 1, #list do
						for n = m + 1, #list do
							local a, b = list[m], list[n]
							if a.turret ~= b.turret then if not a.turret then a, b = b, a end end
							if math.min(a.box.z1, b.box.z1) - math.max(a.box.z0, b.box.z0) > tol then
								local worst, atYaw = 0, 0
								for deg = 0, (a.turret ~= b.turret) and 355 or 0, 5 do
									local d = Depth(a.turret ~= b.turret and Turned(a.box.pts, ax, ay, math.rad(deg)) or a.box.pts, b.box.pts)
									if d > worst then worst, atYaw = d, deg end
								end
								if worst > tol then
									bad = bad + 1
									first = first or (salt .. " " .. id .. " yaw " .. atYaw .. ": " .. Label(a.e) .. " x " .. Label(b.e))
								end
							end
						end
					end
					total = total + bad
				end
			end
		end
	end
	TW = saved
	if files then files.Read = read else file = nil end
	if made then made.CRC, made.Compress, made.TableToJSON = crc, pack, json else util = nil end
	table.Count = count
	check(seen >= 60 and #missing == 0, "overlap: every faction's designs build (" .. seen .. ", " .. #missing .. " missing " .. tostring(missing[1]) .. ")")
	check(total == 0, "overlap: no part of a generated vehicle meets another at any turret bearing (" .. total .. " pairs, first " .. tostring(first) .. ")")
end

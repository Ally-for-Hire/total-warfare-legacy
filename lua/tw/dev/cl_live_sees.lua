-- Dev tool, level 5 of dev/FOUNDATIONS.md (the player sees), the client's part: what this machine actually drew. Run by
-- the server (sv_live_sees.lua). Writes data/tw_live/sees_cl_<tag>.json and data/tw_shots/sees_<tag>.jpg; never moves
-- the player (a view from elsewhere is rendered, not walked to).
local WINDOW, STEP = 3, 0.25 -- seconds read, and how often the soldiers on screen are sampled

local hit = {}
local trace = { mask = MASK_VISIBLE, output = hit }
--- A soldier is on his screen when it is networked to him, drawn, inside the frame, and no wall stands between his eye
--- and its middle. Called only inside a 3D render hook, where ToScreen uses the frame's own view.
local function OnScreen(ent, eye, w, h)
	if ent:IsDormant() or ent:GetNoDraw() then return false end
	local centre = ent:WorldSpaceCenter()
	local s = centre:ToScreen()
	if not s.visible or s.x < 0 or s.y < 0 or s.x > w or s.y > h then return false end
	trace.start, trace.endpos, trace.filter = eye, centre, LocalPlayer()
	util.TraceLine(trace)
	return hit.Fraction > 0.97 or hit.Entity == ent
end

local function Shot(name)
	hook.Add("PostRender", "TW_LiveSeesShot", function()
		hook.Remove("PostRender", "TW_LiveSeesShot")
		file.CreateDir("tw_shots")
		file.Write("tw_shots/sees_" .. name .. ".jpg", render.Capture({ format = "jpeg", x = 0, y = 0, w = ScrW(), h = ScrH(), quality = 85 }))
	end)
end

concommand.Add("tw_live_cl_sees", function(_, _, args)
	local tag = tostring(args[1] or "x"):gsub("[^%w_]", "")
	local samples, frames, nextAt, unfocused = {}, {}, 0, 0
	hook.Add("Think", "TW_LiveSees", function()
		frames[#frames + 1] = RealFrameTime()
		if not system.HasFocus() then unfocused = unfocused + 1 end
	end)
	hook.Add("PostDrawTranslucentRenderables", "TW_LiveSees", function(_, sky, sky3d)
		if sky or sky3d then return end
		local now = CurTime()
		if now < nextAt then return end
		nextAt = now + STEP
		local eye, w, h, seen = EyePos(), ScrW(), ScrH(), {}
		for _, ent in ipairs(ents.FindByClass("tw_soldier")) do
			if OnScreen(ent, eye, w, h) then seen[#seen + 1] = ent:EntIndex() end
		end
		samples[#samples + 1] = { T = now, Seen = seen }
	end)
	timer.Simple(WINDOW, function()
		hook.Remove("Think", "TW_LiveSees")
		hook.Remove("PostDrawTranslucentRenderables", "TW_LiveSees")
		local models, networked = {}, 0 -- every soldier model this machine was sent, and whether it can draw it
		for _, ent in ipairs(ents.FindByClass("tw_soldier")) do
			if not ent:IsDormant() then networked = networked + 1 end
			local mdl = ent:GetModel() or "?"
			local m = models[mdl] or { N = 0, Valid = mdl ~= "models/error.mdl" and util.IsValidModel(mdl) }
			m.N, models[mdl] = m.N + 1, m
		end
		table.sort(frames)
		local n, sum = #frames, 0
		for _, ft in ipairs(frames) do sum = sum + ft end
		local decals = {} -- the engine limits that decide whether a scar can stay on this screen (History, level 6)
		for _, name in ipairs({ "r_decals", "r_decal_overlap_count", "r_decal_overlap_area", "r_decal_cullsize", "mp_decals" }) do
			local cv = GetConVar(name)
			decals[name] = cv and cv:GetString() or "missing"
		end
		local code = CompileString(file.Read("tw/cl_memory.lua", "LUA") or "", "tw/cl_memory.lua", false) -- run the client's copy here
		local loaded, why
		if isfunction(code) then loaded, why = pcall(code) else loaded, why = false, code end
		local mem = TW.Memory or {} -- the scars this client draws (cl_memory.lua, level 6)
		decals.MemoryFile = loaded and "ok" or tostring(why)
		decals.HasSetScars = isfunction(mem.SetScars)
		decals.Textures = {} -- which scorch textures this client has, alone or on a sheet
		for _, name in ipairs({ "decals/scorch1", "decals/scorch2", "decals/scorchfade", "decals/scorch1_subrect", "decals/smscorch1",
			"decals/rollermine_crater", "decals/explosionscorch", "particle/particle_smokegrenade", "particle/particle_noisesphere" }) do
			local m = Material(name)
			local t = m and not m:IsError() and m:GetTexture("$basetexture")
			decals.Textures[name] = t and (t:GetName() .. " " .. t:Width() .. "x" .. t:Height() .. " " .. m:GetShader()) or "missing"
		end
		local src = file.Read("tw/cl_memory.lua", "LUA") or ""
		decals.ClientCopy = { Bytes = #src, HasScars = src:find("SetScars", 1, true) ~= nil }
		local first = mem.ScarList and mem.ScarList[1]
		decals.Scars = { N = mem.ScarList and #mem.ScarList or -1, Off = mem.ScarsOff, Texture = mem.ScarTexture,
			Drawn = mem.ScarsDrawn, First = first and tostring(first.Pos), Light = first and first.Light, Size = first and first.Size }
		file.CreateDir("tw_live")
		file.Write("tw_live/sees_cl_" .. tag .. ".json", util.TableToJSON({ Tag = tag, Samples = samples, Models = models, Decals = decals,
			Networked = networked, Frames = n, AvgMs = n > 0 and sum / n * 1000 or 0, WorstMs = (frames[n] or 0) * 1000,
			FPS = n / WINDOW, Unfocused = unfocused, Eye = { EyePos():Unpack() } }, true))
		Shot(tag)
	end)
end)

-- The glance mailbox's captures (sv_evidence.lua): `tw_live_cl_evidence <id> shot`, `<id> cam x y z pitch yaw`,
-- `<id> burst n seconds` -> data/tw_evidence/out/<id>_<k>.jpg. A cam view is rendered, never walked to. The server has
-- already checked and bounded every argument; they are checked again here, since a console line can come from anywhere.
local function Capture(path, view)
	local name = "TW_Evidence_" .. path -- one hook per picture: two in the same frame must not replace each other
	local warm = view == nil
	hook.Add("PostRender", name, function()
		if not warm then
			-- Some things (tanktracks) move only on the frame after they are drawn: draw the view off screen a frame
			-- early, or an unwatched vehicle is pictured with its tracks where they were last seen.
			warm = true
			render.PushRenderTarget(GetRenderTarget("tw_evidence_warm", ScrW(), ScrH()))
			render.RenderView(view)
			render.PopRenderTarget()
			return
		end
		hook.Remove("PostRender", name)
		if view then render.RenderView(view) end
		file.CreateDir("tw_evidence/out")
		file.Write(path, render.Capture({ format = "jpeg", x = 0, y = 0, w = ScrW(), h = ScrH(), quality = 85 }))
	end)
end
concommand.Add("tw_live_cl_evidence", function(_, _, args)
	local id, kind = tostring(args[1] or ""), args[2]
	if not id:find("^[%w_%-]+$") or #id > 32 then return end
	local out = "tw_evidence/out/" .. id .. "_"
	if kind == "shot" then
		Capture(out .. "1.jpg")
	elseif kind == "cam" then
		local x, y, z, p, yaw = tonumber(args[3]), tonumber(args[4]), tonumber(args[5]), tonumber(args[6]), tonumber(args[7])
		if not (x and y and z and p and yaw) then return end
		Capture(out .. "1.jpg", { origin = Vector(x, y, z), angles = Angle(p, yaw, 0), x = 0, y = 0, w = ScrW(), h = ScrH(),
			fov = 80, drawhud = false, drawviewmodel = false })
	elseif kind == "menu" then -- DrawOverlay runs after VGUI, so the frame is in the picture; it is closed again after
		local area, press = args[3], args[4]
		if area and not (area:find("^%l+$") and #area <= 16) then return end
		if press and not (press:find("^%l+$") and #press <= 16) then return end
		RunConsoleCommand("tw_menu", area)
		local function Press(panel) -- depth first, the first visible button with that label
			if not (IsValid(panel) and panel:IsVisible()) then return false end
			if panel.DoClick and panel.GetText and panel:GetText():lower() == press then panel:DoClick() return true end
			for _, child in ipairs(panel:GetChildren()) do if Press(child) then return true end end
			return false
		end
		if press then timer.Simple(0.6, function() Press(vgui.GetWorldPanel()) end) end
		timer.Simple(press and 1.4 or 1, function()
			hook.Add("DrawOverlay", "TW_Evidence_Menu", function()
				hook.Remove("DrawOverlay", "TW_Evidence_Menu")
				file.CreateDir("tw_evidence/out")
				file.Write(out .. "1.jpg", render.Capture({ format = "jpeg", x = 0, y = 0, w = ScrW(), h = ScrH(), quality = 90 }))
				timer.Simple(0, function() for _, p in ipairs(vgui.GetWorldPanel():GetChildren()) do if p.Info and p.Info.Chips and p.OnState then p:Close() end end end)
			end)
		end)
	elseif kind == "burst" then
		local n, seconds = math.floor(tonumber(args[3]) or 0), tonumber(args[4]) or 0
		if n < 1 or n > 20 or seconds < 0 or seconds > 30 then return end
		for k = 1, n do timer.Simple(n > 1 and seconds * (k - 1) / (n - 1) or 0, function() Capture(out .. k .. ".jpg") end) end
	end
end)

-- Films the world from x y z looking at pitch yaw, as a picture only: the player stays where he is.
concommand.Add("tw_live_cl_sees_from", function(_, _, args)
	local x, y, z, p, yaw = tonumber(args[1]), tonumber(args[2]), tonumber(args[3]), tonumber(args[4]), tonumber(args[5])
	local tag = tostring(args[6] or "from"):gsub("[^%w_]", "")
	if not (x and y and z and p and yaw) then return end
	hook.Add("PostRender", "TW_LiveSeesFrom", function()
		hook.Remove("PostRender", "TW_LiveSeesFrom")
		render.RenderView({ origin = Vector(x, y, z), angles = Angle(p, yaw, 0), x = 0, y = 0, w = ScrW(), h = ScrH(), fov = 80,
			drawhud = false, drawviewmodel = false })
		file.CreateDir("tw_shots")
		file.Write("tw_shots/sees_" .. tag .. ".jpg", render.Capture({ format = "jpeg", x = 0, y = 0, w = ScrW(), h = ScrH(), quality = 85 }))
	end)
end)

-- Scar probe (`cl tw_live_cl_scarprobe <mode> [lift] [t]`): for 20 s draws the kept scar nearest the eye in one way
-- (mat: its own scorch material and quad; red: the same quad, plain colour; box: a red box over it; aim: a red box where
-- the player aims), lifted `lift` units along its normal, in the opaque render step or with `t` the translucent one.
-- Writes what this machine holds for it and which hooks share the step to data/tw_live/scarprobe.json, and the frames
-- and hook calls in the window to scarprobe_calls.json. Separates "not drawn" from "drawn but hidden".
concommand.Add("tw_live_cl_scarprobe", function(_, _, args)
	local mode, mem, lift = tostring(args[1] or "red"), TW.Memory, tonumber(args[2]) or 0
	local eye, best, bestD = EyePos(), nil, math.huge
	for _, s in ipairs(mem and mem.ScarList or {}) do
		local d = s.Pos:DistToSqr(eye)
		if d < bestD then best, bestD = s, d end
	end
	local hooks = {}
	for name in pairs(hook.GetTable().PostDrawOpaqueRenderables or {}) do hooks[#hooks + 1] = tostring(name) end
	table.sort(hooks)
	file.Write("tw_live/scarprobe.json", util.TableToJSON({ Mode = mode, Eye = tostring(eye), Hooks = hooks,
		Pos = best and tostring(best.Pos), Normal = best and tostring(best.Normal), R = best and tostring(best.R),
		U = best and tostring(best.U), Light = best and best.Light, Dist = best and math.sqrt(bestD) }, true))
	if mode == "aim" then best = { Pos = LocalPlayer():GetEyeTrace().HitPos, R = vector_origin, U = vector_origin, Normal = vector_up } end
	if not best then return end
	local white, calls = Material("color"), { N = 0, Depth = 0, Sky = 0, Frames = 0, Drawn0 = mem.ScarsDrawn or 0 }
	hook.Add("Think", "TW_ScarProbe", function() calls.Frames = calls.Frames + 1 end)
	local step = args[3] == "t" and "PostDrawTranslucentRenderables" or "PostDrawOpaqueRenderables" -- the render step drawn in
	hook.Add(step, "TW_ScarProbe", function(depth, sky)
		calls.N, calls.Depth, calls.Sky = calls.N + 1, calls.Depth + (depth and 1 or 0), calls.Sky + (sky and 1 or 0)
		if depth or sky then return end
		local p, r, u = best.Pos + best.Normal * lift, best.R * 1.5, best.U * 1.5
		if mode == "box" or mode == "aim" then
			render.SetColorMaterial()
			render.DrawBox(p, angle_zero, Vector(-40, -40, 0), Vector(40, 40, 80), Color(255, 0, 0))
			return
		end
		render.SetMaterial(mode == "mat" and Material("tw_scar_" .. (best.Image or 1)) or white)
		local c = mode == "mat" and 255 or 0
		mesh.Begin(MATERIAL_QUADS, 1)
		mesh.Position(p - r + u) mesh.TexCoord(0, 0, 0) mesh.Color(255, c, c, 255) mesh.AdvanceVertex()
		mesh.Position(p + r + u) mesh.TexCoord(0, 1, 0) mesh.Color(255, c, c, 255) mesh.AdvanceVertex()
		mesh.Position(p + r - u) mesh.TexCoord(0, 1, 1) mesh.Color(255, c, c, 255) mesh.AdvanceVertex()
		mesh.Position(p - r - u) mesh.TexCoord(0, 0, 1) mesh.Color(255, c, c, 255) mesh.AdvanceVertex()
		mesh.End()
	end)
	timer.Create("TW_ScarProbe", 20, 1, function()
		hook.Remove(step, "TW_ScarProbe")
		hook.Remove("Think", "TW_ScarProbe")
		calls.Drawn = (mem.ScarsDrawn or 0) - calls.Drawn0
		file.Write("tw_live/scarprobe_calls.json", util.TableToJSON(calls))
	end)
end)

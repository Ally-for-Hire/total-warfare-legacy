-- Live testing, client side (dev only: lua/tw/dev is never shipped; loaded when the file is present).
-- Client lag profile (dev/tools/live.py, dev/docs/LIVE.md): in singleplayer the server ticks inside the client's frame, so slow
-- frames show up as server lag. `tw_live_cl_prof` times every client render/think hook by name for 5 s, plus real frame
-- times, and writes data/tw_live/cl_prof.json.
-- On a dedicated test server the release client reports no window focus (cl_hud.lua); the live reports still want it.
if game.IsDedicated() then
	local focusVar = CreateClientConVar("tw_live_focus", "1", false, true, "Internal: 1 while the game window has focus.")
	timer.Create("TW_LiveFocus", 1, 0, function()
		local focusFlag = system.HasFocus() and "1" or "0"
		if focusVar:GetString() ~= focusFlag then RunConsoleCommand("tw_live_focus", focusFlag) end
	end)
end
local CL_EVENTS = { "Think", "Tick", "HUDPaint", "HUDPaintBackground", "PostDrawHUD", "DrawOverlay", "PreRender", "PostRender",
	"RenderScene", "RenderScreenspaceEffects", "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
	"PostDrawTranslucentRenderables", "CalcView", "CreateMove", "PreDrawHalos", "PostDrawEffects", "NeedsDepthPass", "PreDrawViewModel" }
concommand.Add("tw_live_cl_prof", function()
	local saved, cost, seen = {}, {}, {}
	for _, ev in ipairs(CL_EVENTS) do
		if not seen[ev] then
			seen[ev] = true
			for name, fn in pairs(table.Copy(hook.GetTable()[ev] or {})) do
				if isfunction(fn) and isstring(name) then -- object-keyed hooks are left alone (sv_live.lua prof probe)
					local key = ev .. " / " .. tostring(name)
					saved[#saved + 1] = { ev, name, fn }
					hook.Add(ev, name, function(...) -- gmod-guard: ignore GMOD_HOOK_REWRAP_OBJECT_KEY (string names only)
						local callStart = SysTime()
						local r1, r2, r3, r4, r5, r6 = fn(...)
						cost[key] = (cost[key] or 0) + (SysTime() - callStart)
						return r1, r2, r3, r4, r5, r6
					end)
				end
			end
		end
	end
	local frames, worst, last, t0 = 0, 0, SysTime(), SysTime()
	hook.Add("Think", "TW_LiveClFrames", function()
		local now = SysTime()
		frames, worst, last = frames + 1, math.max(worst, now - last), now
	end)
	timer.Simple(5, function() xpcall(function()
		hook.Remove("Think", "TW_LiveClFrames")
		for _, entry in ipairs(saved) do local event = hook.GetTable()[entry[1]] if event and event[entry[2]] ~= nil then hook.Add(entry[1], entry[2], entry[3]) end end -- a hook removed meanwhile stays removed
		local wall = SysTime() - t0
		local hooks = {}
		for k, v in pairs(cost) do hooks[#hooks + 1] = { Hook = k, MsPerSec = v * 1000 / wall } end
		table.sort(hooks, function(a, b) return a.MsPerSec > b.MsPerSec end)
		while #hooks > 25 do table.remove(hooks) end
		local sum = 0
		for _, h in ipairs(hooks) do sum = sum + h.MsPerSec end
		local classes = {}
		for _, e in ipairs(ents.GetAll()) do local class = e:GetClass() classes[class] = (classes[class] or 0) + 1 end
		local top = {}
		for k, v in pairs(classes) do top[#top + 1] = { k, v } end
		table.sort(top, function(a, b) return a[2] > b[2] end)
		while #top > 15 do table.remove(top) end
		local models = {}
		for _, e in ipairs(ents.GetAll()) do
			local class = e:GetClass()
			if class == "class C_BaseFlex" or class == "prop_physics" or class:find("prop2mesh", 1, true) or class == "base_anim" then
				local k = class .. " " .. (e:GetModel() or "?") .. (e:GetNoDraw() and " (nodraw)" or "")
				models[k] = (models[k] or 0) + 1
			end
		end
		local topM = {}
		for k, v in pairs(models) do topM[#topM + 1] = { k, v } end
		table.sort(topM, function(a, b) return a[2] > b[2] end)
		while #topM > 15 do table.remove(topM) end
		file.CreateDir("tw_live")
		file.Write("tw_live/cl_prof.json", util.TableToJSON({ Models = topM, FPS = frames / wall, WorstFrameMs = worst * 1000, HooksMsPerSec = sum,
			Hooks = hooks, Entities = #ents.GetAll(), Classes = top, ClientRagdolls = #ents.FindByClass("class C_ClientRagdoll") }, true))
		MsgN("[TW-live] client profile written: data/tw_live/cl_prof.json")
	end, function(err)
		for _, entry in ipairs(saved) do local event = hook.GetTable()[entry[1]] if event and event[entry[2]] ~= nil then hook.Add(entry[1], entry[2], entry[3]) end end -- a hook removed meanwhile stays removed
		file.CreateDir("tw_live")
		file.Write("tw_live/cl_prof.json", util.TableToJSON({ Error = tostring(err) .. " | " .. debug.traceback() }))
	end) end)
end, nil, "Live testing: time every client render/think hook for 5 s (data/tw_live/cl_prof.json).")

-- Frame-time window for the render A/B (sv_live.lua `tw_live_report renderab`): 5 s of frames -> data/tw_live/fps_<tag>.json.
concommand.Add("tw_live_cl_fps", function(_, _, args)
	local tag = tostring(args[1] or "x")
	local times, last, t0, unfocused = {}, SysTime(), SysTime(), 0
	hook.Add("Think", "TW_LiveFps", function()
		local now = SysTime()
		if not system.HasFocus() then unfocused = unfocused + 1 end
		times[#times + 1] = now - last
		last = now
	end)
	timer.Simple(5, function()
		hook.Remove("Think", "TW_LiveFps")
		table.sort(times)
		local n, sum = #times, 0
		for _, frameTime in ipairs(times) do sum = sum + frameTime end
		local low = 0 -- 1 % low: mean of the slowest 1 % of frames, as FPS
		local k = math.max(1, math.floor(n * 0.01))
		for i = n - k + 1, n do low = low + (times[i] or 0) end
		file.CreateDir("tw_live")
		file.Write("tw_live/fps_" .. tag .. ".json", util.TableToJSON({ Tag = tag, Frames = n, FPS = n / (SysTime() - t0),
			AvgMs = n > 0 and sum / n * 1000 or 0, WorstMs = (times[n] or 0) * 1000, Low1FPS = low > 0 and k / low or 0,
			Focused = unfocused == 0, UnfocusedFrames = unfocused, Ents = #ents.GetAll(), P2M = GetConVar("prop2mesh_render_disable") and GetConVar("prop2mesh_render_disable"):GetInt() or -1 }, true))
	end)
end, nil, "Live testing: record client frame times for a few seconds under a tag (data/tw_live/fps_<tag>.json).")

-- Class A/B (dev/tools/live.py, dev/docs/LIVE.md): what costs this client's frames. 3 s windows: a baseline, then each of the
-- most common entity classes hidden in turn (client-side, restored after), then every addon's render hooks off.
-- -> data/tw_live/cl_classab.json. Nothing is changed on the server.
local RENDER_EVENTS = { "PreDrawOpaqueRenderables", "PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables",
	"PostDrawTranslucentRenderables", "RenderScreenspaceEffects", "PostDrawEffects", "PreDrawHalos", "PreRender", "PostRender",
	"RenderScene", "HUDPaint", "HUDPaintBackground", "PostDrawHUD", "DrawOverlay", "PreDrawSkyBox", "PostDrawSkyBox" }
concommand.Add("tw_live_cl_classab", function(_, _, args)
	local counts = {}
	for _, e in ipairs(ents.GetAll()) do
		if not e:IsPlayer() and not e:IsWeapon() and e ~= LocalPlayer():GetViewModel() then
			local class = e:GetClass()
			counts[class] = (counts[class] or 0) + 1
		end
	end
	local classes = {}
	for class, n in pairs(counts) do if n >= 3 then classes[#classes + 1] = { class, n } end end
	table.sort(classes, function(a, b) return a[2] > b[2] end)
	while #classes > 14 do table.remove(classes) end
	-- Arguments pick the classes and how often each is tested: `tw_live_cl_classab 3 acf_crew beam` (repeats first).
	local reps = 1
	if args and #args > 0 then
		reps = math.Clamp(tonumber(args[1]) or 1, 1, 10)
		classes = {}
		for k = tonumber(args[1]) and 2 or 1, #args do classes[#classes + 1] = { args[k], counts[args[k]] or 0 } end
	end
	-- A baseline window before every test: the scene changes during the run (fights start and end), so each test is
	-- compared with the frames just before it, not with one baseline at the start.
	local tests = {}
	for _ = 1, reps do
		for _, class in ipairs(classes) do
			tests[#tests + 1] = { Name = "baseline" }
			tests[#tests + 1] = { Name = "hide " .. class[1], Class = class[1], Count = class[2] }
		end
	end
	-- The hooks-off test removes every render hook and puts them back afterwards; only on the default run, not when
	-- classes are named (a run in someone's live game).
	if not (args and #args > 0) then
		tests[#tests + 1] = { Name = "baseline" }
		tests[#tests + 1] = { Name = "render hooks off", Hooks = true }
	end
	local results, hidden, savedHooks = {}, {}, {}
	local function Apply(test, on)
		if test.Class then
			if on then
				for _, e in ipairs(ents.FindByClass(test.Class)) do if not e:GetNoDraw() then e:SetNoDraw(true) hidden[#hidden + 1] = e end end
			else
				for _, e in ipairs(hidden) do if IsValid(e) then e:SetNoDraw(false) end end
				hidden = {}
			end
		elseif test.Hooks then
			if on then
				for _, ev in ipairs(RENDER_EVENTS) do
					for name, fn in pairs(table.Copy(hook.GetTable()[ev] or {})) do
						savedHooks[#savedHooks + 1] = { ev, name, fn }
						hook.Remove(ev, name)
					end
				end
			else
				for _, entry in ipairs(savedHooks) do hook.Add(entry[1], entry[2], entry[3]) end
				savedHooks = {}
			end
		end
	end
	local i = 0
	local function Next()
		i = i + 1
		local test = tests[i]
		if not test then
			file.CreateDir("tw_live")
			file.Write("tw_live/cl_classab.json", util.TableToJSON(results, true))
			MsgN("[TW-live] class A/B written")
			return
		end
		Apply(test, true)
		local frames, unfocused, t0 = 0, 0, nil
		timer.Simple(0.5, function() -- let the change settle for half a second before measuring
			t0 = SysTime()
			hook.Add("Think", "TW_LiveClassAB", function()
				frames = frames + 1
				if not system.HasFocus() then unfocused = unfocused + 1 end
			end)
			timer.Simple(2, function()
				hook.Remove("Think", "TW_LiveClassAB")
				local wall = SysTime() - t0
				Apply(test, false)
				results[#results + 1] = { Test = test.Name, Count = test.Count, FPS = frames / wall, AvgMs = frames > 0 and wall / frames * 1000 or 0, Focused = unfocused == 0 }
				Next()
			end)
		end)
	end
	Next()
end, nil, "Live testing: client frame-time A/B of entity classes hidden in turn (data/tw_live/cl_classab.json).")

-- Frame phases (dev/docs/LIVE.md): where the client's frame time goes, measured on the same frames, so a moving camera does
-- not skew it. SysTime marks at the render hook boundaries split each frame into logic (frame start to RenderScene),
-- sky (3D skybox), world (sky end, or RenderScene, to the opaque pass), opaque entities, the gap before the translucent
-- pass, translucent entities (beams, sprites, glass), and after (effects, HUD, present, GPU wait). The engine runs the
-- opaque pass once per scene view (main view, water reflection, RT cameras): Views counts them. Read-only: every hook
-- returns nothing, and the client settings that change render cost are only reported. 6 s ->
-- data/tw_live/cl_phases.json.
local PHASE_CVARS = { "gmod_mcore_test", "mat_queue_mode", "cl_threaded_bone_setup", "r_threaded_renderables",
	"r_threaded_particles", "fps_max", "r_shadows", "mat_specular", "r_waterforceexpensive", "r_3dsky", "mat_antialias",
	"prop2mesh_render_disable", "r_lod", "cl_ragdoll_physics_enable", "g_ragdoll_maxcount", "mat_picmip" }
concommand.Add("tw_live_cl_phases", function()
	local acc = { Logic = 0, Sky = 0, World = 0, Opaque = 0, Gap = 0, Translucent = 0, After = 0 }
	local frames, views, unfocused, worst = 0, 0, 0, 0
	local frameStart, mark, sky0, op0, tr0
	local t0 = SysTime()
	local function Phase(k, from, now) if from then acc[k] = acc[k] + (now - from) end end
	hook.Add("Think", "TW_LivePhases", function()
		local now = SysTime()
		if frameStart then
			local ft = now - frameStart
			if ft > worst then worst = ft end
			Phase("After", mark, now)
			frames = frames + 1
		end
		if not system.HasFocus() then unfocused = unfocused + 1 end
		frameStart, mark = now, nil
	end)
	hook.Add("RenderScene", "TW_LivePhases", function()
		local now = SysTime()
		Phase("Logic", frameStart, now)
		mark = now
	end)
	hook.Add("PreDrawSkyBox", "TW_LivePhases", function() sky0 = SysTime() end)
	hook.Add("PostDrawSkyBox", "TW_LivePhases", function()
		local now = SysTime()
		Phase("Sky", sky0, now)
		mark = now
	end)
	hook.Add("PreDrawOpaqueRenderables", "TW_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("World", mark, now)
		op0 = now
		views = views + 1
	end)
	hook.Add("PostDrawOpaqueRenderables", "TW_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("Opaque", op0, now)
		mark = now
	end)
	hook.Add("PreDrawTranslucentRenderables", "TW_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("Gap", mark, now)
		tr0 = now
	end)
	hook.Add("PostDrawTranslucentRenderables", "TW_LivePhases", function(depth, skybox)
		if depth or skybox then return end
		local now = SysTime()
		Phase("Translucent", tr0, now)
		mark = now
	end)
	timer.Simple(6, function()
		for _, ev in ipairs({ "Think", "RenderScene", "PreDrawSkyBox", "PostDrawSkyBox", "PreDrawOpaqueRenderables",
			"PostDrawOpaqueRenderables", "PreDrawTranslucentRenderables", "PostDrawTranslucentRenderables" }) do
			hook.Remove(ev, "TW_LivePhases")
		end
		local wall = SysTime() - t0
		local out = { Frames = frames, FPS = frames / wall, AvgMs = frames > 0 and wall / frames * 1000 or 0, WorstMs = worst * 1000,
			ViewsPerFrame = frames > 0 and views / frames or 0, Focused = unfocused == 0, PhaseMs = {}, Cvars = {},
			FOV = LocalPlayer():GetFOV(), Ents = #ents.GetAll() }
		for k, v in pairs(acc) do out.PhaseMs[k] = frames > 0 and v / frames * 1000 or 0 end
		for _, n in ipairs(PHASE_CVARS) do
			local cv = GetConVar(n)
			out.Cvars[n] = cv and cv:GetString() or "n/a"
		end
		file.CreateDir("tw_live")
		file.Write("tw_live/cl_phases.json", util.TableToJSON(out, true))
		MsgN("[TW-live] frame phases written")
	end)
end, nil, "Live testing: split client frame time into logic, sky, world, opaque, translucent and after (data/tw_live/cl_phases.json).")
-- Colony probe, client half (sv_live_colony.lua): does the client's own collision see each tw_structure? A trace from
-- 600 u above each one straight down past its origin must hit it once its foundation stands (and miss a plan).
concommand.Add("tw_live_cl_colony", function()
	local rows = {}
	for _, ent in ipairs(ents.FindByClass("tw_structure")) do
		local pos = ent:GetPos()
		local tr = util.TraceLine({ start = pos + Vector(0, 0, 600), endpos = pos - Vector(0, 0, 16), filter = LocalPlayer(), mask = MASK_PLAYERSOLID })
		rows[#rows + 1] = { Ent = ent:EntIndex(), Kind = ent:GetKind(), Stage = ent:GetStage(), Phys = IsValid(ent:GetPhysicsObject()),
			Hit = tr.Entity == ent, HitClass = IsValid(tr.Entity) and tr.Entity:GetClass() or (tr.HitWorld and "world" or "none"),
			Drawn = ent.TW_Solid ~= nil, Ghost = ent.TW_Ghost ~= nil, Dormant = ent:IsDormant(), Pos = { math.floor(pos.x), math.floor(pos.y), math.floor(pos.z) },
			Light = (function() local l = render.GetLightColor(pos + Vector(0, 0, 40)) + render.GetAmbientLightColor() return { math.Round(l.x, 3), math.Round(l.y, 3), math.Round(l.z, 3) } end)() }
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/colony_cl.json", util.TableToJSON(rows, true))
	MsgN("[TW-live] colony client check: " .. #rows .. " structures")
end, nil, "Live testing: trace each tw_structure with the client's own collisions (data/tw_live/colony_cl.json).")

-- Soldiers' guns as this client draws them (reported symptoms: "guns flying away from units", "cannot see their guns").
-- For the 40 nearest soldiers: the weapon model the server names, whether the client gun exists and is parented, and how
-- far its grip bone is from the soldier's right hand once both have drawn. -> data/tw_live/clguns.json
local HAND = "ValveBiped.Bip01_R_Hand"
concommand.Add("tw_live_cl_guns", function()
	local lp = LocalPlayer()
	if not IsValid(lp) then return end
	local here, list = lp:GetPos(), ents.FindByClass("tw_soldier")
	table.sort(list, function(a, b) return a:GetPos():DistToSqr(here) < b:GetPos():DistToSqr(here) end)
	local rows = {}
	for i = 1, math.min(#list, 40) do
		local s, wep = list[i], list[i].TW_Wep
		local hand = s:LookupBone(HAND)
		local handPos = hand and s:GetBonePosition(hand)
		local grip = IsValid(wep) and wep:LookupBone(HAND)
		local gripPos = grip and wep:GetBonePosition(grip)
		rows[i] = { Ent = s:EntIndex(), Dist = math.floor(here:Distance(s:GetPos())), Dormant = s:IsDormant(), Model = s:GetModel(),
			Named = s:GetNW2String("TWWep", ""), Gun = IsValid(wep), GunModel = IsValid(wep) and wep:GetModel() or nil,
			Parented = IsValid(wep) and wep:GetParent() == s or nil, Merged = IsValid(wep) and wep:IsEffectActive(EF_BONEMERGE) or nil,
			HasHand = hand ~= nil, GunHasGrip = grip ~= nil,
			GripToHand = (handPos and gripPos) and math.floor(handPos:Distance(gripPos)) or nil,
			GunToBody = IsValid(wep) and math.floor(wep:GetPos():Distance(s:GetPos())) or nil }
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/clguns.json", util.TableToJSON(rows, true))
	MsgN("[TW-live] guns client check: " .. #rows .. " soldiers")
end, nil, "Live testing: how this client draws the 40 nearest soldiers' guns (data/tw_live/clguns.json).")

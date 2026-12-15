-- Why a fort stands where it does (sv_fort_why.lua): over a fort the player looks at, within SHOW_R, a small projected
-- plate in the world (cl_holo.lua's look, hidden by walls, never flat on the screen) with two lines: the side that dug
-- it and the reason (NW2 TW_FortWhy on each piece; the pieces of one fort share NW2 TW_FortSite). The
-- list of forts near the player is refreshed every SCAN_S; nothing is drawn for a fort out of view or out of reach.

local SHOW_R, SCAN_S, AIM_DOT, LIFT = 1800, 2, 0.94, 90
local Forts, NextScan = {}, 0

local function Scan(eye)
	local sites, out = {}, {}
	for _, ent in ipairs(ents.FindInSphere(eye, SHOW_R + 400)) do -- only what is near: a map can hold thousands of props
		local why = IsValid(ent) and ent:GetClass() == "prop_physics" and ent:GetNW2String("TW_FortWhy", "")
		if why and why ~= "" then
			local id = ent:GetNW2Int("TW_FortSite", 0)
			local site = sites[id]
			if not site then
				site = { Id = "fort" .. id, Why = why, Sum = Vector(0, 0, 0), N = 0, Top = -math.huge, Owner = ent:GetNW2Entity("TW_FortBy") }
				sites[id] = site
				out[#out + 1] = site
			end
			local pos = ent:GetPos()
			site.Sum, site.N, site.Top = site.Sum + pos, site.N + 1, math.max(site.Top, pos.z)
		end
	end
	for _, site in ipairs(out) do
		site.Pos = site.Sum / site.N
		site.Pos.z = site.Top + LIFT
	end
	Forts = out
end

local Centre = Vector()
local function Tag(holo, site, dist, alpha, t)
	local owner = site.Owner
	local name = string.upper(IsValid(owner) and owner.GetFactionName and owner:GetFactionName() or "Fort") .. " FORT"
	local light = holo.LIGHT
	local r, g, b = light[1], light[2], light[3]
	local scale = holo.PanelScale(dist, 0.12, 600)
	surface.SetFont("TW_HoloSmall")
	local w = math.max(surface.GetTextSize(name), surface.GetTextSize(site.Why)) + 48
	local h = 92
	Centre:SetUnpacked(site.Pos.x, site.Pos.y, site.Pos.z + h / 2 * scale)
	local a = alpha * holo.Flicker(#site.Why * 1.7, t, holo.Calm()) * holo.Seen(site.Id, nil, Centre)
	if a < 1 then return end
	holo.Begin3D(Centre, scale, true)
		holo.Plate(w, h, r, g, b, a * 0.8, t)
		holo.Text(name, "TW_HoloSmall", 0, -h / 2 + 12, r, g, b, a, 1)
		holo.Text(site.Why, "TW_HoloSmall", 0, -h / 2 + 48, 225, 240, 250, a * 0.9, 1)
	holo.End3D()
end

hook.Remove("HUDPaint", "TW_FortWhy")
hook.Add("PostDrawTranslucentRenderables", "TW_FortWhy", function(_, skybox, skybox3D)
	local holo = TW.Holo
	local ply = LocalPlayer()
	if skybox or skybox3D or not (holo and holo.Begin3D and IsValid(ply)) then return end
	local eye, aim = EyePos(), ply:GetAimVector()
	local now = CurTime()
	if now >= NextScan then NextScan = now + SCAN_S Scan(eye) end
	if #Forts == 0 then return end
	local fog = render.GetFogMode()
	render.FogMode(MATERIAL_FOG_NONE)
	for _, site in ipairs(Forts) do
		local to = site.Pos - eye
		local dist = to:Length()
		if dist < SHOW_R and dist > 1 and aim:Dot(to / dist) > AIM_DOT then
			Tag(holo, site, dist, math.Clamp((SHOW_R - dist) / (SHOW_R * 0.3), 0, 1) * 255, now)
		end
	end
	render.FogMode(fog)
end)

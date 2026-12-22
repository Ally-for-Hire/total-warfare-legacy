-- What the battle cam (cl_battlecam.lua) puts on the screen and holds back: your HUD, weapon and hands hide, your body
-- stands still, and the picture reads as a drone's feed: faded colour, scan lines, a sight, its height and range, and
-- each story's caption in the projected style (cl_holo.lua). Everything that hides or holds asks Cam.Live(), which is
-- true only just after a good camera frame, so nothing stays hidden or held if the camera stops.
local Cam = TW.Cam

hook.Add("HUDShouldDraw", "TW_BattleCam", function(name) if Cam.Live() and name ~= "CHudChat" then return false end end)
hook.Add("PreDrawViewModel", "TW_BattleCam", function() if Cam.Live() then return true end end)
hook.Add("PreDrawPlayerHands", "TW_BattleCam", function() if Cam.Live() then return true end end)

-- Tabbing away asks for the pause menu too: the show holds it back and keeps running. Only Escape leaves.
hook.Add("OnPauseMenuShow", "TW_BattleCam", function()
	if not Cam.Watching() then return end
	if system.HasFocus() and input.IsButtonDown(KEY_ESCAPE) then Cam.Leave() end
	return false
end)
-- A movement key leaves and does nothing else (dead: the same press may respawn); other binds are left alone.
local MOVE = { ["+forward"] = true, ["+back"] = true, ["+moveleft"] = true, ["+moveright"] = true, ["+jump"] = true }
hook.Remove("PlayerBindPress", "TW_BattleCamLeave")
hook.Add("PlayerBindPress", "TW_BattleCam", function(ply, bind, pressed)
	if not (Cam.Watching() and pressed) then return end
	if bind == "invprev" or bind == "invnext" then -- the wheel zooms
		Cam.Wheel(bind == "invprev" and 1 or -1)
		return true
	end
	if not MOVE[bind] then return end
	Cam.Leave()
	if ply:Alive() then return true end
end)
hook.Remove("CreateMove", "TW_BattleCamHold")
hook.Add("CreateMove", "TW_BattleCam", function(cmd)
	if Cam.Live() and LocalPlayer():Alive() then cmd:ClearMovement() cmd:ClearButtons() end
end)
hook.Add("InputMouseApply", "TW_BattleCam", function(cmd, dx, dy)
	if Cam.Live() then -- the mouse turns the drone's camera, not the body's head
		Cam.Mouse(dx or 0, dy or 0)
		cmd:SetMouseX(0)
		cmd:SetMouseY(0)
		return true
	end
end)

local GRADE = {
	["$pp_colour_addr"] = 0, ["$pp_colour_addg"] = 0.004, ["$pp_colour_addb"] = 0.012, ["$pp_colour_brightness"] = -0.01,
	["$pp_colour_contrast"] = 1.08, ["$pp_colour_colour"] = 0.68, ["$pp_colour_mulr"] = 0, ["$pp_colour_mulg"] = 0, ["$pp_colour_mulb"] = 0,
}
-- The feed opens up in the dark, slowly, so a night war can be seen. The meter reads the picture itself (shrunk to a few
-- pixels, every METER_S), not the map's light: a weather addon or a fog can darken it where no light value shows.
local METER_S, CELLS = 2, 16
local CONTRAST, Gain, Want, MeterAt, Small = GRADE["$pp_colour_contrast"], 1, 1, 0, nil
local function Bright()
	Small = Small or GetRenderTarget("tw_cam_meter", CELLS, CELLS)
	render.UpdateScreenEffectTexture()
	render.PushRenderTarget(Small, 0, 0, CELLS, CELLS)
	render.DrawTextureToScreenRect(render.GetScreenEffectTexture(), 0, 0, CELLS, CELLS)
	render.CapturePixels()
	local sum, cells = 0, {}
	for x = 0, CELLS - 1 do
		for y = 0, CELLS - 1 do
			local r, g, b = render.ReadPixel(x, y)
			local light = r * 0.3 + g * 0.59 + b * 0.11
			sum, cells[#cells + 1] = sum + light, light
		end
	end
	render.PopRenderTarget()
	table.sort(cells)
	return sum / (#cells * 255), cells[math.ceil(#cells * 0.9)] / 255
end
local function Meter(now)
	if now >= MeterAt then
		MeterAt = now + METER_S
		Want = Cam.Exposure(Bright())
	end
	Gain = Gain + (Want - Gain) * math.min(RealFrameTime() * 0.8, 1)
	return Gain
end
hook.Add("RenderScreenspaceEffects", "TW_BattleCam", function()
	if not Cam.Live() then return end
	GRADE["$pp_colour_contrast"] = CONTRAST * Meter(RealTime())
	DrawColorModify(GRADE)
end)

local Edges
local function Vignette(w, top, h)
	Edges = Edges or { surface.GetTextureID("vgui/gradient-u"), surface.GetTextureID("vgui/gradient-d"),
		surface.GetTextureID("vgui/gradient-l"), surface.GetTextureID("vgui/gradient-r") }
	local deep, side = h * 0.22, w * 0.14
	surface.SetDrawColor(0, 0, 0, 150)
	surface.SetTexture(Edges[1]) surface.DrawTexturedRect(0, top, w, deep)
	surface.SetTexture(Edges[2]) surface.DrawTexturedRect(0, top + h - deep, w, deep)
	surface.SetTexture(Edges[3]) surface.DrawTexturedRect(0, top, side, h)
	surface.SetTexture(Edges[4]) surface.DrawTexturedRect(w - side, top, side, h)
end

local function Corner(x, y, dx, dy, arm)
	surface.DrawRect(math.min(x, x + dx * arm), y, arm, 1)
	surface.DrawRect(x, math.min(y, y + dy * arm), 1, arm)
end

-- The sensor: scan lines, the frame's corners and a small sight in the middle.
local function Sensor(w, top, h, calm)
	Vignette(w, top, h)
	if not calm then
		surface.SetDrawColor(0, 0, 0, 22)
		for y = top + math.floor(RealTime() * 18) % 4, top + h - 1, 4 do surface.DrawRect(0, y, w, 1) end
	end
	surface.SetDrawColor(210, 235, 255, 90)
	local inset, arm = math.floor(h * 0.05), math.floor(h * 0.05)
	Corner(inset, top + inset, 1, 1, arm)
	Corner(w - inset, top + inset, -1, 1, arm)
	Corner(inset, top + h - inset, 1, -1, arm)
	Corner(w - inset, top + h - inset, -1, -1, arm)
	local cx, cy, gap, tick = math.floor(w / 2), math.floor(top + h / 2), math.floor(h * 0.018), math.floor(h * 0.014)
	surface.DrawRect(cx - gap - tick, cy, tick, 1) surface.DrawRect(cx + gap, cy, tick, 1)
	surface.DrawRect(cx, cy - gap - tick, 1, tick) surface.DrawRect(cx, cy + gap, 1, tick)
end

local Since
hook.Remove("DrawOverlay", "TW_BattleCamLabel")
hook.Add("DrawOverlay", "TW_BattleCam", function()
	if not Cam.Watching() then Since = nil return end
	if gui.IsGameUIVisible() then return end
	local words = TW.ClientCV and TW.ClientCV.HudScreen
	if not (Cam.Asked() or words and words:GetBool()) then return end -- nothing flat is forced on anyone
	local hValue, w, h, now = TW.Holo, ScrW(), ScrH(), RealTime()
	local light, calm = hValue.LIGHT, hValue.Calm()
	local shot = Cam.Current()
	if not (Cam.Live() and shot) then
		hValue.Text2D(TW.L("hud.battlecam_idle", "The show starts when the fighting does. W A S D, Space or Esc to leave."),
			"TW_SleekBig", w / 2, h * 0.88, light[1], light[2], light[3], 255, 1)
		return
	end
	Since = Since or now
	local age, story = now - shot.At, shot.Story
	local bar = math.floor(h * 0.06)
	local tall, edge = h - bar * 2, math.floor(w * 0.025)
	Sensor(w, bar, tall, calm)
	surface.SetDrawColor(0, 0, 0, 255)
	surface.DrawRect(0, 0, w, bar)
	surface.DrawRect(0, h - bar, w, bar)

	local row = math.floor(bar * 0.35)
	if calm or now % 1.6 < 1.1 then
		surface.SetDrawColor(214, 66, 54, 255)
		surface.DrawRect(edge, math.floor(bar / 2) - 4, 8, 8)
	end
	local seconds = math.floor(now - Since)
	hValue.Text2D(TW.L("hud.battlecam_live", "TOTAL WARFARE LIVE") .. string.format("   %02d:%02d", math.floor(seconds / 60), seconds % 60),
		"TW_SleekCaps", edge + 18, row, light[1], light[2], light[3], 230)
	hValue.Text2D(TW.L("hud.battlecam_controls", "Mouse looks, wheel zooms. W A S D, Space or Esc leaves."), "TW_SleekSmall", w - edge, row, light[1], light[2], light[3], 140, 2)
	local chatty = TW.CV and TW.CV.DebugPrint
	if chatty and chatty:GetBool() then -- the news desk's scan timer is for whoever has debug on, never forced on anyone
		hValue.Text2D(TW.L("hud.battlecam_scan", "SCAN %.2f MS   %d LIVE", GetGlobalFloat("TW_CamScan", 0), GetGlobalInt("TW_CamFights", 0)),
			"TW_SleekSmall", edge + 18, h - bar - math.floor(tall * 0.1), light[1], light[2], light[3], 150)
	end
	local eye = EyePos()
	local dx, dy, dz = shot.Aim.x - eye.x, shot.Aim.y - eye.y, eye.z - shot.Aim.z
	hValue.Text2D(TW.L("hud.battlecam_readout", "ALT %d M   RNG %d M   %.1fx", math.floor(math.max(dz, 0) * 0.0254),
		math.floor(math.sqrt(dx * dx + dy * dy + dz * dz) * 0.0254), 75 / (shot.Lens or 75)),
		"TW_SleekCaps", w - edge * 2, h - bar - math.floor(tall * 0.1), light[1], light[2], light[3], 190, 2)

	local flash, broke = Cam.Flash()
	if flash and now - broke < 7 then hValue.Text2D(flash, "TW_SleekBig", w / 2, bar + math.floor(tall * 0.07), 238, 246, 255, 255, 1) end

	-- The caption slides in with each story and clears the picture after a while.
	local show = math.Clamp((age - 0.5) / 0.5, 0, 1) * math.Clamp((9 - age) / 0.8, 0, 1)
	if show <= 0 or story.Title == "" then return end
	local x, y = edge * 2 - (1 - show) * 30, h - bar - math.floor(tall * 0.15)
	local arc = shot.Arc
	if arc and arc.Name and arc.Name ~= story.Title then -- the storyline this shot belongs to
		local seconds = math.floor(now - arc.Since)
		local line = arc.Name .. string.format("   %d:%02d", math.floor(seconds / 60), seconds % 60)
		if arc.Losses > 0 then line = line .. "   " .. TW.L("hud.battlecam_lost", "%d lost", arc.Losses) end
		hValue.Text2D(line, "TW_SleekCaps", x + 14, y - math.floor(tall * 0.028), light[1], light[2], light[3], 200 * show)
	end
	local _, titleH = hValue.Text2D(story.Title, "TW_SleekBig", x + 14, y, 238, 246, 255, 255 * show)
	local deep = titleH
	if story.Sub ~= "" then
		local _, subH = hValue.Text2D(story.Sub, "TW_SleekSmall", x + 14, y + titleH, light[1], light[2], light[3], 220 * show)
		deep = deep + subH
	end
	-- who the drone is following and why they are there, from the tag their side's leader carries (sv_reason.lua)
	local ent = shot.Ent
	local tag = ent and IsValid(ent) and ent.GetNW2String and ent:GetNW2String("TW_Tag", "") or ""
	local name, doing, why = tag:match("^([^\n]*)\n[^\n]*\n([^\n]*)\n?(.*)$")
	if name then
		local _, nameH = hValue.Text2D(name .. ",  " .. doing, "TW_SleekCaps", x + 14, y + deep + 4, 238, 246, 255, 255 * show)
		deep = deep + 4 + nameH
		if why ~= "" then
			local _, whyH = hValue.Text2D(why, "TW_SleekSmall", x + 14, y + deep, light[1], light[2], light[3], 190 * show)
			deep = deep + whyH
		end
	end
	surface.SetDrawColor(story.Color.r, story.Color.g, story.Color.b, 255 * show)
	surface.DrawRect(x, y + 3, 3, deep - 6)
end)

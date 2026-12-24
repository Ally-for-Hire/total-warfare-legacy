-- What the battle cam (cl_battlecam.lua) holds back and how its picture looks: your HUD, weapon and hands hide, your body
-- stands still, the colour fades a little and opens up in the dark. Nothing is drawn over the picture. Everything that
-- hides or holds asks Cam.Live(), which is true only just after a good camera frame, so nothing stays hidden or held if
-- the camera stops.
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

hook.Remove("DrawOverlay", "TW_BattleCam") -- a reload drops the overlay an earlier copy of this file drew

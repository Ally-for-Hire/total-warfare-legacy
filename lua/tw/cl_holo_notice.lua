-- Notices on the projected HUD, one per thing happening, with a line of text that says what (always written out:
-- nothing is told by colour or sound alone). In the world the newest one shows on the nearest base's plate
-- (cl_holo_hud.lua); only with tw_hud_screen_text 1 does a slim card also slide in from the screen edge. The first is the war's
-- preparation (sv_tick.lua: TW_PreloadStep, TW_PreloadDone, TW_PreloadTotal). The player sets where they show
-- (tw_hud_notice_pos), how long they stay after their thing ends (tw_hud_notice_time), and tw_hud_calm stops the slide.
local H = TW.Holo
local CCV = TW.ClientCV
local floor, min, max = math.floor, math.min, math.max
local LIGHT = H.LIGHT

local SLIDE, MAX_SHOWN = 0.25, 4
H.NoticeList = H.NoticeList or {}
local List = H.NoticeList

--- Show or update notice Id: Title over Text, Share (0..1, or nil) as a bar. Live: it stays until Done(Id).
function H.Notify(id, title, text, share, now)
	for _, notice in ipairs(List) do
		if notice.Id == id then
			notice.Title, notice.Text, notice.Share, notice.Ends = title, text, share, nil
			return notice
		end
	end
	local notice = { Id = id, Title = title, Text = text, Share = share, Born = now }
	List[#List + 1] = notice
	while #List > MAX_SHOWN do table.remove(List, 1) end
	return notice
end
--- Notice Id's thing has ended: it stays Hold seconds more, then fades.
function H.Done(id, now, hold)
	for _, notice in ipairs(List) do if notice.Id == id and not notice.Ends then notice.Ends = now + hold end end
end
--- Drop the notices whose time is over; how visible (0..1) each is now, by fade-in and fade-out.
function H.NoticeAlpha(notice, now)
	local fadeIn = min(1, (now - notice.Born) / SLIDE)
	local fadeOut = notice.Ends and math.Clamp((notice.Ends + 0.6 - now) / 0.6, 0, 1) or 1
	return min(fadeIn, fadeOut)
end
function H.NoticePrune(now)
	for i = #List, 1, -1 do if List[i].Ends and now > List[i].Ends + 0.6 then table.remove(List, i) end end
end

local function Popups() local cv = GetConVar and GetConVar("tw_task_popups") return cv ~= nil and cv:GetBool() end

-- Preparation: the server names the step it is on; an empty step means it is done.
local Preparing = false
local function Preload(now)
	local step = GetGlobalString("TW_PreloadStep", "")
	local enabled = TW.CV and TW.CV.Enabled
	if enabled and not enabled:GetBool() then -- TW is off: its jobs are paused, so nothing is being prepared (sv_tick.lua)
		if Preparing then Preparing = false H.Done("preload", now, 0) end
		return
	end
	if step ~= "" then
		local done, total = GetGlobalInt("TW_PreloadDone", 0), GetGlobalInt("TW_PreloadTotal", 0)
		local share = total > 0 and done / total or nil
		local text = total > 0 and TW.L("hud.preload_step", "%s  (%d of %d)", step, done, total) or step
		H.Notify("preload", TW.L("hud.preload", "Preparing the war"), text, share, now).Task = Popups()
		Preparing = true
	elseif Preparing then
		Preparing = false
		H.Notify("preload", TW.L("hud.preload", "Preparing the war"), TW.L("hud.preload_done", "Ready"), 1, now)
		H.Done("preload", now, math.Clamp(CCV.HudNoticeTime and CCV.HudNoticeTime:GetFloat() or 6, 2, 20))
	end
end

-- Where the stack sits: 0 bottom right, 1 top right, 2 bottom left, 3 top centre.
local function Anchor(pos, w, h)
	local sw, sh = ScrW(), ScrH()
	if pos == 1 then return sw - w - 24, floor(sh * 0.16), 1, 1 end
	if pos == 2 then return 24, floor(sh * 0.72) - h, -1, -1 end
	if pos == 3 then return floor((sw - w) / 2), floor(sh * 0.12), 0, 1 end
	return sw - w - 24, floor(sh * 0.72) - h, 1, -1
end

--- Every frame, drawn or not: the preparation's notice follows the server, and ended notices leave.
function H.NoticeTick(now)
	Preload(now)
	local task = TW.Task
	for _, notice in ipairs(List) do -- a background job's time and bar move every frame (sh_task.lua)
		if type(notice.Task) == "table" and notice.Task.State == 0 and not notice.Ends then notice.Text, notice.Share = task.Text(notice.Task, now) end
	end
	H.NoticePrune(now)
end
--- The newest notice still showing, and how visible it is (0..1).
function H.NoticeLatest(now)
	local notice = List[#List]
	if notice then return notice, H.NoticeAlpha(notice, now) end
end

--- Draws the notices; with TasksOnly, just the background jobs' (shown even without screen text: tw_task_popups).
local Drawn = {}
function H.Notices(now, tasksOnly)
	local count = 0
	for i = 1, #List do
		if not tasksOnly or List[i].Task then
			count = count + 1
			Drawn[count] = List[i]
		end
	end
	for i = #Drawn, count + 1, -1 do Drawn[i] = nil end
	if count == 0 then return end
	local calm = H.Calm()
	local w = floor(max(280, ScrW() * 0.2))
	surface.SetFont("TW_SleekCaps")
	local _, capsH = surface.GetTextSize("A")
	surface.SetFont("TW_SleekSmall")
	local _, textH = surface.GetTextSize("A")
	local h = capsH + textH + 26
	local pos = math.Clamp(floor(CCV.HudNoticePos and CCV.HudNoticePos:GetFloat() or 0), 0, 3)
	local x0, y0, side, stack = Anchor(pos, w, h)
	for k = count, 1, -1 do
		local notice = Drawn[k]
		local seen = H.NoticeAlpha(notice, now)
		local a = 255 * seen * H.Flicker(k * 5.7 + 200, now, calm)
		local slide = calm and 0 or (1 - seen) * 40 * side
		local x, y = x0 + slide, y0 + (count - k) * (h + 8) * stack
		if H.Contrast() then surface.SetDrawColor(0, 0, 0, 230 * seen) else surface.SetDrawColor(8, 14, 18, 170 * seen) end
		surface.DrawRect(x, y, w, h)
		surface.SetDrawColor(LIGHT[1], LIGHT[2], LIGHT[3], a)
		surface.DrawRect(x, y, 2, h)
		surface.SetDrawColor(LIGHT[1], LIGHT[2], LIGHT[3], a * 0.35)
		surface.DrawRect(x, y, w, 1)
		H.Text2D(string.upper(notice.Title), "TW_SleekCaps", x + 14, y + 8, LIGHT[1], LIGHT[2], LIGHT[3], a * 0.8)
		H.Text2D(notice.Text, "TW_SleekSmall", x + 14, y + 10 + capsH, 235, 242, 248, a)
		if notice.Share then H.Bar(x + 14, y + h - 7, w - 28, notice.Share, LIGHT[1], LIGHT[2], LIGHT[3], a) end
	end
end

-- The reason over a leader's head (sv_reason.lua writes it on the man): who he is, what he is doing, why, and what he
-- says to you. In the world's own holographic light, only where you could see him, the nearest few at a time.
-- tw_reason_tags 0: none.
local CV = CreateClientConVar("tw_reason_tags", "1", true, false, "1 = squad leaders show who they are and why they are there.", 0, 1)

local FAR, TRUE_SIZE, MAX_TAGS = 2600, 450, 5
local SCAN, SAID_FOR, FADE = 0.25, 9, 3
local NAMEPLATE = 1100 -- inside this an officer already wears his name (cl_nemesis.lua)
local WRAP = 46

local Shown = {} -- { Npc, Name, R, G, B, Doing, Why = { lines } }, nearest first
local Said = setmetatable({}, { __mode = "k" }) -- [soldier] = { Raw, Lines, Until }
local Alpha = setmetatable({}, { __mode = "k" })

local function Wrap(text)
	local lines, line = {}, ""
	for word in text:gmatch("%S+") do
		if line ~= "" and #line + #word + 1 > WRAP then lines[#lines + 1], line = line, word
		else line = line == "" and word or line .. " " .. word end
	end
	if line ~= "" then lines[#lines + 1] = line end
	return lines
end

local function Read(npc, tag)
	local name, color, doing, why = tag:match("^([^\n]*)\n([^\n]*)\n([^\n]*)\n([^\n]*)$")
	if not name then return nil end
	local r, g, b = color:match("^(%d+) (%d+) (%d+)$")
	return { Npc = npc, Name = string.upper(name), R = tonumber(r) or 255, G = tonumber(g) or 255, B = tonumber(b) or 255,
		Doing = doing, Why = Wrap(why) }
end

local function Head(npc) return npc:GetPos() + Vector(0, 0, npc:OBBMaxs().z + 30) end

local function Scan()
	table.Empty(Shown)
	if not CV:GetBool() then return end
	local eye, look, now = EyePos(), EyeVector(), CurTime()
	local found = {}
	for _, npc in ipairs(ents.FindByClass("tw_soldier")) do
		if not npc:IsDormant() and not npc:GetNoDraw() and npc:Health() > 0 then
			local raw = npc:GetNW2String("TW_Said", "")
			if raw ~= "" and (not Said[npc] or Said[npc].Raw ~= raw) then
				Said[npc] = { Raw = raw, Lines = Wrap(raw:match("\n(.*)$") or ""), Until = now + SAID_FOR }
			end
			local tag = npc:GetNW2String("TW_Tag", "")
			if tag ~= "" then
				local to = npc:GetPos() - eye
				local dist = to:Length()
				if dist < FAR and to:Dot(look) > 0 then found[#found + 1] = { Npc = npc, Tag = tag, Dist = dist } end
			end
		end
	end
	table.sort(found, function(a, b) return a.Dist < b.Dist end)
	local ply = LocalPlayer()
	for _, f in ipairs(found) do
		if #Shown >= MAX_TAGS then break end
		if not util.TraceLine({ start = eye, endpos = Head(f.Npc), mask = MASK_VISIBLE, filter = { f.Npc, ply } }).Hit then
			local row = Read(f.Npc, f.Tag)
			if row then Shown[#Shown + 1] = row end
		end
	end
end

timer.Create("TW_ReasonScan", SCAN, 0, Scan)

local function Draw(row, eye, t)
	local npc, h = row.Npc, TW.Holo
	local head = Head(npc)
	local dist = eye:Distance(head)
	local alpha = math.Approach(Alpha[npc] or 0, h.Handover(dist, FAR), FrameTime() * 4)
	Alpha[npc] = alpha
	local a = 255 * alpha * h.Flicker(npc:EntIndex(), t, h.Calm())
	if a < 2 then return end
	local bright, dim = TW.UI.C.Bright, h.LIGHT
	local plated = npc:GetNW2String("TW_Nem", "") ~= "" and dist < NAMEPLATE
	cam.Start3D2D(head, Angle(0, EyeAngles().y - 90, 90), h.PanelScale(dist, 0.09, TRUE_SIZE))
		local said = Said[npc]
		local left = said and said.Until - t or 0
		-- what he says to you takes the place of his reason while he says it
		local y = 40
		if not plated then
			y = -66 - 34 * (left > 0 and #said.Lines or #row.Why)
			h.Text(row.Name, "TW_HoloBig", 0, y, bright.r, bright.g, bright.b, a, 1)
			y = y + 62
		end
		h.Text(row.Doing, "TW_HoloMid", 0, y, row.R, row.G, row.B, a, 1)
		if left > 0 then
			local sa = a * math.min(1, left / FADE)
			for i, line in ipairs(said.Lines) do h.Text(line, "TW_HoloMid", 0, y + 34 * i, bright.r, bright.g, bright.b, sa, 1) end
		else
			for i, line in ipairs(row.Why) do h.Text(line, "TW_HoloMid", 0, y + 34 * i, dim[1], dim[2], dim[3], a * 0.85, 1) end
		end
	cam.End3D2D()
end

hook.Add("PostDrawTranslucentRenderables", "TW_Reason", function(depth, sky, sky3d)
	if depth or sky or sky3d or #Shown == 0 or not TW.Holo or not TW.UI then return end
	if TW.Cam and TW.Cam.Live and TW.Cam.Live() then return end -- the battle cam captions its own
	local eye, t = EyePos(), CurTime()
	for i = #Shown, 1, -1 do -- far first, so the nearest is drawn over them
		if IsValid(Shown[i].Npc) then Draw(Shown[i], eye, t) end
	end
end)

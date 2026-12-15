-- TW Command area, Commanders: who leads each side, their faces, tempers, scars, grudges and the side's own story.
-- Reads the snapshot cl_nemesis.lua keeps; rebuilt when a new one arrives.
local N = TW.Nemesis
local K = TW.MenuKit
local LT, ButtonRow, Card, Note, C, Px = K.LT, K.ButtonRow, K.Card, K.Note, K.C, K.Px

local MODEL = {
	resistance = { "models/humans/group03/male_07.mdl", "models/humans/group03/female_02.mdl", "models/humans/group03/male_02.mdl", "models/humans/group03/male_04.mdl" },
	combine = { "models/combine_super_soldier.mdl", "models/combine_soldier.mdl" },
	army = { "models/combine_soldier_prisonguard.mdl" },
	brood = { "models/zombie/classic.mdl", "models/zombie/poison.mdl" },
}

local function Portrait(parent, side, o, size)
	local holder = parent:Add("DPanel")
	holder:SetSize(size, math.floor(size * 1.25))
	holder.Paint = function(_, w, h)
		surface.SetDrawColor(C.Ink)
		surface.DrawRect(0, 0, w, h)
		surface.SetDrawColor(side.R * 0.35, side.G * 0.35, side.B * 0.35, 255)
		surface.DrawRect(0, h - Px(4), w, Px(4))
	end
	local face = holder:Add("DModelPanel")
	face:Dock(FILL)
	local list = MODEL[o.School] or MODEL.army
	local npc = o.Ent > 0 and Entity(o.Ent)
	local model = IsValid(npc) and npc:GetNW2String("TW_Nem") == o.Id and npc:GetModel() or list[tonumber(util.CRC(o.Id)) % #list + 1]
	face:SetModel(model)
	local ent = face:GetEntity()
	if IsValid(ent) then
		local head = ent:LookupBone("ValveBiped.Bip01_Head1")
		local eyes = head and ent:GetBonePosition(head) or Vector(0, 0, 60)
		face:SetLookAt(eyes - Vector(0, 0, 3))
		face:SetCamPos(eyes + Vector(34, 12, 0))
		face:SetFOV(32)
	end
	face:SetAmbientLight(Color(28, 26, 24))
	face:SetDirectionalLight(BOX_FRONT, Color(90, 80, 64))
	face:SetDirectionalLight(BOX_RIGHT, Color(side.R * 0.8, side.G * 0.8, side.B * 0.8))
	face:SetDirectionalLight(BOX_TOP, Color(150, 135, 105))
	face.LayoutEntity = function() end
	return holder
end

local function Line(parent, text, color, font)
	local label = parent:Add("DLabel")
	label:Dock(TOP)
	label:SetFont(font or "TWUI.Body")
	label:SetTextColor(color or C.Dim)
	label:SetWrap(true)
	label:SetAutoStretchVertical(true)
	label:SetText(text)
	label:DockMargin(0, 0, 0, Px(3))
	return label
end

local function Person(card, side, o)
	local big = o.Chief
	local size = Px(big and 128 or 80)
	local row = card:Add("DPanel")
	row:Dock(TOP)
	row:DockMargin(0, Px(6), 0, Px(6))
	row:SetPaintBackground(false)
	local face = Portrait(row, side, o, size)
	face:Dock(LEFT)
	face:DockMargin(0, 0, Px(12), 0)
	local text = row:Add("DPanel")
	text:Dock(FILL)
	text:SetPaintBackground(false)
	local state = o.Away and LT("recovering from wounds") or o.Ent > 0 and LT("in the field") or LT("at headquarters")
	Line(text, o.Title, C.Bright, "TWUI.Caps")
	local temper = N.Temper[o.Nature]
	Line(text, (temper and temper.Label .. ". " .. temper.Tell or "") .. "  (" .. state .. ")", Color(side.R, side.G, side.B))
	Line(text, "\"" .. o.Origin .. "\"", C.Dim)
	local record = LT("%d kills, %d vehicles", o.Kills, o.Wrecks)
	if #o.Trophies > 0 then record = record .. LT(". Took down: ") .. table.concat(o.Trophies, ", ") end
	Line(text, record)
	for _, scar in ipairs(o.Scars) do Line(text, "- " .. scar, C.Bad) end
	local grudges = {}
	for i = 1, math.min(3, #o.Grudges) do grudges[i] = o.Grudges[i][1] end
	if #grudges > 0 then Line(text, LT("Holds a grudge against ") .. table.concat(grudges, ", ") .. ".", C.Warn) end
	if o.Rival then Line(text, LT("Rival: ") .. o.Rival, C.Warn) end
	local least = math.floor(size * 1.25)
	text.PerformLayout = function(self) -- the row is as tall as its words, never shorter than the face
		local tall = 0
		for _, child in ipairs(self:GetChildren()) do tall = tall + child:GetTall() + Px(3) end
		tall = math.max(least, tall)
		if math.abs(row:GetTall() - tall) > 1 then row:SetTall(tall) end
	end
	face.PerformLayout = function(self) self:SetTall(least) end
	row:SetTall(least)
end

local function Fill(scroll)
	scroll:Clear()
	if #N.Client.Sides == 0 then
		Note(Card(scroll, "No war yet"), LT("Place bases of two factions and their commanders take the field."), C.Dim)
		return
	end
	for _, side in ipairs(N.Client.Sides) do
		local card = Card(scroll, side.Name, side.Headless and "leaderless" or side.Motto, Color(side.R, side.G, side.B))
		table.sort(side.Officers, function(a, b)
			if a.Chief ~= b.Chief then return a.Chief == true end
			return a.Rank > b.Rank
		end)
		for _, o in ipairs(side.Officers) do Person(card, side, o) end
		if #side.Story > 0 then
			Line(card, LT("WHAT IS REMEMBERED"), C.Faint, "TWUI.Caps")
			for i = #side.Story, 1, -1 do Line(card, side.Story[i]) end
		end
		if #side.Fallen > 0 then
			Line(card, LT("THE FALLEN"), C.Faint, "TWUI.Caps")
			for i = #side.Fallen, 1, -1 do Line(card, side.Fallen[i], C.Dim) end
		end
	end
	local admin = Card(scroll, "Commanders", "admins")
	ButtonRow(admin, { { "Commanders on", function() RunConsoleCommand("tw_nemesis", "1") end }, { "Commanders off", function() RunConsoleCommand("tw_nemesis", "0") end },
		{ "Forget everyone", function() RunConsoleCommand("tw_nemesis_forget") end, "danger" } })
end

-- What changes the page: people, their state and the story. A rising kill count alone does not rebuild it.
local function Shape()
	local out = {}
	for _, side in ipairs(N.Client.Sides) do
		out[#out + 1] = side.Name .. tostring(side.Headless) .. (side.Story[#side.Story] or "")
		for _, o in ipairs(side.Officers) do out[#out + 1] = o.Title .. tostring(o.Away) .. tostring(o.Ent > 0) .. tostring(o.Chief) end
	end
	return table.concat(out, "|")
end

local function Build(page)
	page:Add("TWUI_Head"):Set(LT("Commanders"), LT("The people who lead this war"),
		LT("They are remembered from map to map. They rise, take wounds, hold grudges, and their temper decides how their side fights."))
	local scroll = K.UI.Scroll(page)
	local shown = Shape()
	N.Refill = function()
		if not IsValid(scroll) or Shape() == shown then return end
		shown = Shape()
		local bar = scroll:GetVBar()
		local at = bar and bar:GetScroll() or 0
		Fill(scroll)
		timer.Simple(0, function() if IsValid(bar) then bar:SetScroll(at) end end)
	end
	Fill(scroll)
	net.Start(N.ASK)
	net.SendToServer()
end

K.Area(5, "commanders", "Commanders", Build, "Play")

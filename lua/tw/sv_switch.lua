-- tw_enabled 0 takes everything TW put in the world out of it and keeps it out: the bases and their units, the covers and
-- mines, remembered wrecks, marks and ruins. Nothing is saved, loaded or laid again until it is 1. The saves on disk are
-- never touched meanwhile, so turning it back on lays the bases and the battlefield again from them.
local Sw = TW.Switch or {}
TW.Switch = Sw

local CLASSES = { "tw_base", "tw_soldier", "tw_structure", "tw_missile" }

local function Quiet(ent)
	ent.TW_HulkQuiet, ent.TW_MarkQuiet, ent.TW_RuinQuiet = true, true, true -- taken away by the switch: not damage, not lost
	ent:Remove()
end

-- A remembered list ({ Ent, Rec }): the entities go; a record stays for the day they are back, a wreck without one is gone.
local function Drop(list)
	for i = #list, 1, -1 do
		local item = list[i]
		if IsValid(item.Ent) then Quiet(item.Ent) end
		if item.Rec then item.Ent = nil else table.remove(list, i) end
	end
end

function Sw.Off()
	local m = TW.Memory
	if m then
		m.Suspended = true
		Drop(m.Hulks) Drop(m.Marks) Drop(m.Ruins or {})
	end
	for _, base in ipairs(TW.ActiveBases()) do if IsValid(base) then base:Remove() end end -- its units go with it
	if TW.Fort and TW.Fort.Clear then TW.Fort.Clear() end
	TW.Drop.Clear()
	for i, hole in ipairs(TW.Arrive.Holes) do SafeRemoveEntity(hole) TW.Arrive.Holes[i] = nil end
	for _, class in ipairs(CLASSES) do
		for _, ent in ipairs(ents.FindByClass(class)) do Quiet(ent) end
	end
	for _, ent in ipairs(ents.GetAll()) do
		if ent.TW_Hulk or ent.TW_Ruin or ent.TW_Mark then Quiet(ent) end
	end
	if m and m.Send then m.Send() end
end

function Sw.Resume()
	if TW.Persist and TW.Persist.Load then TW.Persist.Load() end
	if #TW.ActiveBases() > 0 then TW.Wake() end -- one placed while TW was off
	local m = TW.Memory
	if m then
		m.Suspended = false
		if m.Relay then m.Relay() end
	end
end

cvars.AddChangeCallback("tw_enabled", function()
	timer.Simple(0, function()
		if TW.CV.Enabled:GetBool() then Sw.Resume() else Sw.Off() end
	end)
end, "TW_Switch")

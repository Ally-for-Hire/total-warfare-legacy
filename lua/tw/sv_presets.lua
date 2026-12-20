-- Starting a war preset (sh_presets.lua): its settings are turned on, a running war is ended, and TW.War.Start places
-- one base per side. The sides are applied to the bases War.Start made (P.ApplySides), so a start that waits for
-- navigation keeps its preset in the args it waits with.
local P = TW.Presets
local NC = TW.NetCheck

local function Num(value, lo, hi, default)
	value = tonumber(value)
	if not value or value ~= value then return default end
	return math.Clamp(value, lo, hi)
end

--- Gives each base War.Place made, in order, its preset side: faction, name, colour, alliance, income and purse.
--- Bases past the preset's sides keep what they have.
function P.ApplySides(made, preset)
	if not (istable(made) and istable(preset) and istable(preset.Sides)) then return end
	for i, base in ipairs(made) do
		local side = preset.Sides[i]
		if side and IsValid(base) then
			base:TakeFaction(true, side.Faction)
			local config = { Income = Num(side.Income, 0, P.INCOME_MAX, 1) }
			if isstring(side.Name) then config.Name = side.Name end
			if istable(side.Color) then config.Color = { Num(side.Color[1], 0, 255, 255) / 255, Num(side.Color[2], 0, 255, 255) / 255, Num(side.Color[3], 0, 255, 255) / 255 } end
			if isnumber(side.Alliance) then config.Alliance = side.Alliance end
			base:ApplyConfig(config)
			base:SetPoints(Num(side.Points, 0, P.POINTS_MAX, 100))
		end
	end
end

--- Turns the preset's settings on through the same bounds the menu's settings use.
local function ApplySettings(preset)
	for name, value in pairs(preset.Settings or {}) do
		local convar = TW.Convars[name]
		local checked = convar and NC.CvarValue(name, convar, value)
		if checked ~= nil then RunConsoleCommand("tw_" .. name, checked) end
	end
end

--- Starts preset Id for Ply. The caller has checked permission and rate.
function P.Start(ply, id)
	local preset = P.Find(id)
	if not preset then return TW.War.Say(ply, "There is no such war preset.", true) end
	ApplySettings(preset)
	if #TW.ActiveBases() > 0 then TW.War.End(ply) end
	TW.War.Start(ply, { sides = math.min(#preset.Sides, P.SIDES_MAX), battle = preset.Battle == true, preset = preset.Id })
end

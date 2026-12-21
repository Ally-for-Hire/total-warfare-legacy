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

--- Gives each base War.Place made, in order, its preset side: faction, name, colour, alliance, income and purse, and
--- the side's index and story flags (base.TW_Preset = { Id, Side, Hidden, Thieves, Escalate }: sv_siege.lua,
--- sv_camp.lua, sv_steal.lua read them). Bases past the preset's sides keep what they have.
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
			base.TW_Preset = { Id = preset.Id, Side = i, Hidden = side.Hidden == true, Thieves = side.Thieves == true, Escalate = side.Escalate == true }
			if base.SetNW2Bool then base:SetNW2Bool("TW_Hidden", side.Hidden == true) end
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

--- Starts preset Id for Ply. The caller has checked permission and rate. A war already running is ended first (its
--- bases leave TW.ActiveBases at once, War.End).
function P.Start(ply, id)
	local preset = P.Find(id)
	if not preset then return TW.War.Say(ply, "There is no such war preset.", true) end
	ApplySettings(preset)
	local edge
	for i, side in ipairs(preset.Sides) do if side.Edge then edge = i break end end
	local args = { sides = math.min(#preset.Sides, P.SIDES_MAX), battle = preset.Battle == true, preset = preset.Id, edge = edge }
	if #TW.ActiveBases() > 0 then TW.War.End(ply) end
	TW.War.Start(ply, args)
end

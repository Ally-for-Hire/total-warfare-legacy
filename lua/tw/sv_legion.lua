-- The legion: units a base fields from any provider that is neither our soldiers nor the vehicle mod (a spawn-menu NPC
-- pack, later dupes and vehicle mods). A faction's roster rows name them (sh_factions.lua); a base buys one at a time from
-- its points, up to tw_legion_cap, at its spawn ring. They are sent toward the general's objective by the best means the
-- unit offers (sv_caps.lua) and stand where they are when it offers none: a unit that only spawns still holds ground. They
-- are made hostile to the other sides' legion units; everything else the unit does is its own mod's business.
TW = TW or {}
TW.Legion = TW.Legion or { Units = {} }
local L = TW.Legion
L.PRICE, L.ORDER_EVERY, L.SPAWN_EVERY, L.RING = 20, 6, 8, 170
local OWN = { soldier = true, acf = true } -- fielded by their own engines

local function Faction(base) return TW.FactionData and TW.FactionData.ByName(base:GetFactionName()) end

--- The roster rows of a base's faction that the legion fields (installed provider, not one of the own engines).
function L.Rows(base)
	local faction, out = Faction(base), {}
	if not faction then return out end
	for _, row in ipairs(TW.FactionData.Available(faction)) do
		local provider = TW.Providers.Get(row.Provider)
		if not OWN[row.Provider] and provider and provider.Spawn then out[#out + 1] = row end
	end
	return out
end

--- A base's live legion units (dead ones are dropped).
function L.Of(base)
	local list = L.Units[base]
	if not list then list = {} L.Units[base] = list end
	for i = #list, 1, -1 do if not IsValid(list[i]) then table.remove(list, i) end end
	return list
end

local function SpawnPoint(base)
	local a = math.random() * math.pi * 2
	return base:GetPos() + Vector(math.cos(a) * L.RING, math.sin(a) * L.RING, 24)
end

--- Puts a unit on its base's side through its provider's Side operation when it has one, then makes it hostile to every
--- other side's legion unit (both ways, where the unit allows it).
function L.Provoke(unit, base)
	local provider = unit.TW_Provider and TW.Providers.Get(unit.TW_Provider)
	if provider and provider.Side then provider.Side(unit, base) end -- the mod's own idea of a side (a team number, a relationship class)
	for other, list in pairs(L.Units) do
		if other ~= base and IsValid(other) and TW.BasesHostile(base, other) then
			for _, enemy in ipairs(list) do TW.Caps.SetHostile(unit, enemy) end
		end
	end
end

--- Called by the commander each plan: buys a unit when there is room and points, and orders the base's legion.
function L.Plan(base, focus, huntAt)
	local rows = L.Rows(base)
	if #rows == 0 then return end
	local now, list = CurTime(), L.Of(base)
	local state = base.TWState
	local row = rows[math.random(#rows)]
	local key = row.Provider .. ":" .. row.Entry
	local price = TW.Ledger and TW.Ledger.Price(key, L.PRICE) or L.PRICE -- results move the price (sv_ledger.lua)
	local carrier = TW.Carrier
	local waiting = carrier and #(state.CarrierLoad or {}) or 0
	if #list + waiting + (TW.FarFight and TW.FarFight.Count(base) or 0) < TW.CV.LegionCap:GetInt() and (TW.Quota and TW.Quota.Free and TW.Quota.Free(base) or base:GetPoints()) >= price * 2 and now >= (state.NextLegion or 0) then
		state.NextLegion = now + L.SPAWN_EVERY
		if carrier and carrier.Immobile(key) then
			-- known not to move: it waits for a carrier instead of standing at the base (sv_carrier.lua)
			base:SetPoints(base:GetPoints() - price)
			carrier.Load(base, row.Provider, row.Entry)
		else
			local unit = TW.Providers.Get(row.Provider).Spawn(row.Entry, SpawnPoint(base))
			if IsValid(unit) then
				local moves = TW.Caps.Of(unit).Moves
				if carrier then carrier.Learn(key, moves) end
				base:SetPoints(base:GetPoints() - price)
				if carrier and not moves then
					unit:Remove() -- the first of its kind proved it cannot travel: it goes by carrier like the rest
					carrier.Load(base, row.Provider, row.Entry)
				else
					unit.TW_Base, unit.TW_Legion, unit.TW_Provider, unit.TW_Entry = base, true, row.Provider, row.Entry
					list[#list + 1] = unit
					L.Provoke(unit, base)
					hook.Run("TW_LegionFielded", unit)
				end
				if not state.LegionLogged then state.LegionLogged = true TW.Print(string.format("[TW] legion: %s fields %s (%s), cap %d", base:GetFactionName(), row.Entry, row.Provider, TW.CV.LegionCap:GetInt())) end
			end
		end
	end
	local target = focus and focus.GetPos and focus:GetPos() or huntAt
	state.LegionTarget = target -- markers (sv_farfight.lua) march to it
	if carrier and target and carrier.Ready(base, now) then carrier.Launch(base, target, now) end
	if now < (state.LegionOrderAt or 0) then return end
	state.LegionOrderAt = now + L.ORDER_EVERY
	if not target then return end
	for _, unit in ipairs(list) do TW.Caps.MoveTo(unit, target) end
end

--- Removes a base's legion (the base went away).
function L.Clear(base)
	for _, unit in ipairs(L.Units[base] or {}) do if IsValid(unit) then unit:Remove() end end
	L.Units[base] = nil
end

hook.Add("TW_BaseRemoved", "TW_Legion", L.Clear)

-- Which round is in the breech: HE for men, solid shot for armour, through ACF's own wire inputs (the crate's "Round
-- Select" and the gun's "Reload"). Guns whose crates carry no HE are left alone. Loaded after sv_unit_sense.lua.
local IsValid, type, ipairs = IsValid, type, ipairs
local Units = TW.Units
local Unit = Units.Meta

local SWAP_EVERY = 6 -- s before going to HE again after a swap; solid shot comes back at once
local LOOK_EVERY = 5

local function IsBlast(name) return type(name) == "string" and name:sub(-2) == "HE" end

-- The place of HE with rounds left in a crate's list, or nil.
local function BlastKind(crate)
	local kinds = crate.RoundKinds
	if type(kinds) ~= "table" then return nil end
	for i, kind in ipairs(kinds) do
		local data = type(kind) == "table" and kind.BulletData
		if data and IsBlast(data.AmmoType) and (tonumber(kind.Count) or 0) > 0 then return i end
	end
end

--- Whether the main gun has HE to load, looked up every LOOK_EVERY s.
function Unit:HasBlast(now)
	if now < (self.BlastLookAt or 0) then return self.BlastHeld end
	self.BlastLookAt = now + LOOK_EVERY
	local held = false
	if IsValid(self.Gun1) then TW.ACFEach(self.Gun1, "Crates", function(crate) if BlastKind(crate) then held = true end end) end
	self.BlastHeld = held
	return held
end

--- Loads for what is being shot at.
function Unit:ChooseRound(tgt, now)
	local gun = self.Gun1
	if not (IsValid(gun) and gun.TriggerInput) then return end
	local blast = tgt.Npc ~= nil or tgt.Mission == true
	if blast == self.Blasting then return end -- the first target settles it too: a belt otherwise alternates the two
	if blast and (now < (self.SwapAt or 0) or not self:HasBlast(now)) then return end
	self.Blasting, self.SwapAt = blast, now + SWAP_EVERY
	TW.ACFEach(gun, "Crates", function(crate)
		if crate.TriggerInput then crate:TriggerInput("Round Select", blast and BlastKind(crate) or 1) end
	end)
	local data = gun.BulletData
	if gun.State == "Loaded" and IsBlast(data and data.AmmoType) ~= blast then gun:TriggerInput("Reload", 1) end
end

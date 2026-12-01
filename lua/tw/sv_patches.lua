-- One registry for every function TW replaces that it does not own: other addons' functions, engine metatables and
-- globals. Invariants: TW's replacement is never wrapped twice; an original comes back only while TW's replacement is
-- still the one in the slot; a TW Lua refresh wraps the addon's original again, never the old TW wrapper. Watched
-- entries are re-verified every WATCH_S seconds (an addon's Lua refresh puts its own function back). Every original is
-- restored on ShutDown. tw_compat_patches 0 takes every one off (the watch restores the originals) and refuses new ones.
TW = TW or {}
TW.Patches = TW.Patches or { ByName = {}, Order = {} }
local Patch = TW.Patches
local WATCH_S, MAX_REWRAPS = 15, 20

--- Registers entry Spec, or replaces the entry of that name (Lua refresh):
---   Name; Get() -> the function in the slot (nil when absent); Set(fn); Make(original) -> replacement;
---   Check(original) -> true, or false and why (optional); Watch (re-verified on the timer); OnInstall(entry) (optional);
---   Stale(fn) -> the original when fn is an older TW replacement this registry never installed (optional).
function Patch.Register(spec)
	local old = Patch.ByName[spec.Name]
	if old then
		spec.PrevInstalled, spec.PrevOriginal = old.Installed or old.PrevInstalled, old.Original or old.PrevOriginal
	else
		Patch.Order[#Patch.Order + 1] = spec.Name
	end
	spec.Rewraps = 0
	Patch.ByName[spec.Name] = spec
	return spec
end

local function Refuse(entry, why) entry.Why = why return false, why end

--- False while the server owner switched TW's outside patches off (tw_compat_patches 0).
function Patch.Allowed()
	local cv = TW.CV and TW.CV.CompatPatches
	return not cv or cv:GetBool()
end

--- Installs entry Name. Returns true (installed, or already ours), or false and why (kept in entry.Why).
function Patch.Install(name)
	local entry = Patch.ByName[name]
	if not entry then return false, "no patch " .. tostring(name) end
	entry.Why = nil
	if not Patch.Allowed() then return Refuse(entry, "switched off (tw_compat_patches 0)") end
	local current = entry.Get()
	if type(current) ~= "function" then return Refuse(entry, "not loaded") end
	if current == entry.Installed then return true end
	local original = current == entry.PrevInstalled and entry.PrevOriginal or (entry.Stale and entry.Stale(current)) or current
	if entry.Check then
		local ok, why = entry.Check(original)
		if not ok then return Refuse(entry, why) end
	end
	if entry.Installed then
		entry.Rewraps = entry.Rewraps + 1
		if entry.Rewraps > MAX_REWRAPS then return Refuse(entry, "replaced again " .. MAX_REWRAPS .. " times; left alone") end
	end
	entry.Original, entry.Installed = original, entry.Make(original)
	entry.Set(entry.Installed)
	if entry.OnInstall then entry.OnInstall(entry) end
	return true
end

--- True while entry Name's replacement is the function in its slot.
function Patch.Installed(name)
	local entry = Patch.ByName[name]
	return entry ~= nil and entry.Installed ~= nil and entry.Get() == entry.Installed
end

--- Takes entry Name off. Puts the original back only while our replacement is in the slot; returns whether it did.
function Patch.Restore(name)
	local entry = Patch.ByName[name]
	if not (entry and entry.Installed) then return false end
	local mine = entry.Get() == entry.Installed
	if mine then entry.Set(entry.Original) end
	entry.Installed, entry.Original, entry.PrevInstalled, entry.PrevOriginal = nil, nil, nil, nil
	return mine
end

function Patch.RestoreAll()
	for i = #Patch.Order, 1, -1 do Patch.Restore(Patch.Order[i]) end
end

--- Installs every watched entry that is not in its slot (first load of the addon, or its own Lua refresh).
function Patch.Verify()
	if not Patch.Allowed() then return Patch.RestoreAll() end
	for _, name in ipairs(Patch.Order) do
		if Patch.ByName[name].Watch then Patch.Install(name) end
	end
end

local function Finish(tbl, key, prev, ok, ...)
	tbl[key] = prev
	if not ok then error((...), 0) end
	return ...
end

--- Sets Tbl[Key] = Value for the length of Fn(...) and puts the previous value back, also when Fn throws (the error is
--- raised again). Each call keeps its own previous value, so nested swaps restore in order. Allocates nothing.
function Patch.With(tbl, key, value, fn, ...)
	local prev = tbl[key]
	tbl[key] = value
	return Finish(tbl, key, prev, pcall(fn, ...))
end

if hook and hook.Add then hook.Add("ShutDown", "TW_Patches", Patch.RestoreAll) end
if timer and timer.Create then timer.Create("TW_PatchWatch", WATCH_S, 0, Patch.Verify) end

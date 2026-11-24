-- One registry for every function PB replaces that it does not own: other addons' functions, engine metatables and
-- globals. Invariants: PB's replacement is never wrapped twice; an original comes back only while PB's replacement is
-- still the one in the slot; a PB Lua refresh wraps the addon's original again, never the old PB wrapper. Watched
-- entries are re-verified every WATCH_S seconds (an addon's Lua refresh puts its own function back). Every original is
-- restored on ShutDown. pb_compat_patches 0 takes every one off (the watch restores the originals) and refuses new ones.
PB = PB or {}
PB.Patches = PB.Patches or { ByName = {}, Order = {} }
local Patch = PB.Patches
local WATCH_S, MAX_REWRAPS = 15, 20

--- Registers entry Spec, or replaces the entry of that name (Lua refresh):
---   Name; Get() -> the function in the slot (nil when absent); Set(fn); Make(original) -> replacement;
---   Check(original) -> true, or false and why (optional); Watch (re-verified on the timer); OnInstall(entry) (optional);
---   Stale(fn) -> the original when fn is an older PB replacement this registry never installed (optional).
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

local function Refuse(e, why) e.Why = why return false, why end

--- False while the server owner switched PB's outside patches off (pb_compat_patches 0).
function Patch.Allowed()
	local cv = PB.CV and PB.CV.CompatPatches
	return not cv or cv:GetBool()
end

--- Installs entry Name. Returns true (installed, or already ours), or false and why (kept in entry.Why).
function Patch.Install(name)
	local e = Patch.ByName[name]
	if not e then return false, "no patch " .. tostring(name) end
	e.Why = nil
	if not Patch.Allowed() then return Refuse(e, "switched off (pb_compat_patches 0)") end
	local cur = e.Get()
	if type(cur) ~= "function" then return Refuse(e, "not loaded") end
	if cur == e.Installed then return true end
	local orig = cur == e.PrevInstalled and e.PrevOriginal or (e.Stale and e.Stale(cur)) or cur
	if e.Check then
		local ok, why = e.Check(orig)
		if not ok then return Refuse(e, why) end
	end
	if e.Installed then
		e.Rewraps = e.Rewraps + 1
		if e.Rewraps > MAX_REWRAPS then return Refuse(e, "replaced again " .. MAX_REWRAPS .. " times; left alone") end
	end
	e.Original, e.Installed = orig, e.Make(orig)
	e.Set(e.Installed)
	if e.OnInstall then e.OnInstall(e) end
	return true
end

--- True while entry Name's replacement is the function in its slot.
function Patch.Installed(name)
	local e = Patch.ByName[name]
	return e ~= nil and e.Installed ~= nil and e.Get() == e.Installed
end

--- Takes entry Name off. Puts the original back only while our replacement is in the slot; returns whether it did.
function Patch.Restore(name)
	local e = Patch.ByName[name]
	if not (e and e.Installed) then return false end
	local mine = e.Get() == e.Installed
	if mine then e.Set(e.Original) end
	e.Installed, e.Original, e.PrevInstalled, e.PrevOriginal = nil, nil, nil, nil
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

if hook and hook.Add then hook.Add("ShutDown", "PB_Patches", Patch.RestoreAll) end
if timer and timer.Create then timer.Create("PB_PatchWatch", WATCH_S, 0, Patch.Verify) end

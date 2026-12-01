-- AdvDupe2 paste harness (dev only; lua/tw/dev is never shipped): AdvDupe2's player-less Paste, used by tests and the
-- selftest as the "before" comparison (dev/docs/PASTE.md 4.1), and an opt-in fallback (V.AllowAD2Fallback). Primitive and
-- prop2mesh factories (ply:CheckLimit on nil, task 1.4) get the paster's stand-in owner for one paste; the registry is
-- restored afterwards, even on error.
local V = TW.Vehicles

local function WithOwnerStub(entList)
	local reg, saved = duplicator.EntityClasses, {}
	if type(reg) ~= "table" then return saved end
	for _, data in pairs(entList) do
		local class = type(data) == "table" and data.Class
		if TW.Paste.IsStubClass(class) and not saved[class] then
			local entry = reg[class]
			local origFunc = type(entry) == "table" and entry.Func
			if isfunction(origFunc) then
				saved[class] = origFunc
				entry.Func = function(ply, ...)
					if ply == nil then ply = TW.Paste.OwnerStub end
					return origFunc(ply, ...)
				end
			end
		end
	end
	return saved
end

local function RestoreOwnerStub(saved)
	for class, origFunc in pairs(saved) do
		local entry = duplicator.EntityClasses[class]
		if type(entry) == "table" then entry.Func = origFunc end
	end
end

function V.PasteAD2(candidate, pos, ang)
	if not (AdvDupe2 and AdvDupe2.duplicator and AdvDupe2.duplicator.Paste) then return nil, "Advanced Duplicator 2 is not installed" end
	local entList, constraints = table.Copy(candidate.Dupe.Entities), table.Copy(candidate.Dupe.Constraints or {})
	local saved = WithOwnerStub(entList)
	local ok, created = pcall(AdvDupe2.duplicator.Paste, nil, entList, constraints, pos, ang, nil, true)
	RestoreOwnerStub(saved)
	if not ok then return nil, tostring(created) end
	local items = {}
	for _, ent in pairs(created) do if IsValid(ent) then items[#items + 1] = ent end end
	return items
end

V.AllowAD2Fallback = V.AllowAD2Fallback or false -- opt-in (dev/tools/tests); never on by default

function V.AD2Fallback(req, spot, yaw, why)
	print("[TW] paste: falling back to AdvDupe2 (" .. tostring(why) .. ")")
	local startTime = SysTime()
	local items, controllers, err = V.Spawn(req.Entry, spot, yaw, "ad2")
	V.RecordPaste((SysTime() - startTime) * 1000, nil, "ad2")
	V.PasteStats.Fallbacks = V.PasteStats.Fallbacks + 1
	if not items then
		if req.OnFail then req.OnFail(err) end
		return
	end
	req.OnSpawned(items, controllers, spot)
end

-- Dev probe (G8 step 3b; pb_live_report chassis): build a generated tank, paste it, report what ACF and physics make of it.
local function Say(...) print("[PBCH] " .. string.format(...)) end
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sv_chassis" }) do include("pb/" .. name .. ".lua") end
if not PB.Paste.OwnerFor then include("pb/sv_paste.lua") include("pb/sv_paste_constraints.lua") end -- a server older than the paster
local Style, Layout, Plates, Slabs, Chassis = PB.Style, PB.Layout, PB.Plates, PB.Slabs, PB.Chassis

-- pb_live_report chassis [clean]: the last probe vehicle is removed first; clean stops there.
PB.ChassisProbe = PB.ChassisProbe or {}
local probe = PB.ChassisProbe
for _, e in ipairs(probe.Ents or {}) do SafeRemoveEntity(e) end
probe.Ents = nil
if probe.Clean then Say("removed the probe vehicle") return end

local design = Layout.Fit(Style.Vehicle(5, { class = "tank" }), 2)
local shape = Style.Shape(design, 2)
local spec = Chassis.Spec(shape, design.wheels)
local plates = Plates.Mesh(shape)
PB.Look.PaintPlates(plates, shape, 2, 5)
local armour = Slabs.PropSpecs(Slabs.Pack(Slabs.Build(plates)))
local dupe = Chassis.Dupe(spec, armour, PB.Look.Parts(plates, (PB.Kit.Bodies(design, shape, 2, plates))), PB.Look.Paints("woodland", 2))
Say("dupe: %d entities, %d constraints, %d armour props", table.Count(dupe.Entities), #dupe.Constraints, #armour)

local spawn = ents.FindByClass("info_player_start")[1]
local from = (IsValid(spawn) and spawn:GetPos() or Vector(0, 0, 0)) + Vector(0, 0, 60)
local hit = util.TraceLine({ start = from, endpos = from - Vector(0, 0, 4000), mask = MASK_SOLID_BRUSHONLY })
if not hit.Hit or hit.StartSolid then Say("no ground under the spawn point") return end
local ground = hit.HitPos
local pos = ground + Vector(0, 0, -Chassis.GROUND + 2)
Say("OwnerFor %s, gives Superuser %s", tostring(PB.Paste.OwnerFor), tostring(PB.Paste.OwnerFor and PB.Paste.OwnerFor("starfall_prop") == SF.Superuser))
Say("paste at %s (ground %s)", tostring(pos), tostring(ground))

local made, err = PB.Paste.Run(dupe, pos, Angle(0, 0, 0))
if not made then Say("paste failed: %s", tostring(err)) return end
probe.Ents = made
local byClass, plate = {}, nil
for _, e in ipairs(made) do
	local c = e:GetClass()
	byClass[c] = (byClass[c] or 0) + 1
	if c == "acf_baseplate" then plate = e end
end
for c, n in pairs(byClass) do Say("made %s x%d", c, n) end
if not IsValid(plate) then Say("no baseplate") return end
Say("baseplate size %s forward %s", tostring(plate.BaseplateSize), tostring(plate:GetForward()))

timer.Simple(1, function()
	if not IsValid(plate) then return end
	for _, e in ipairs(made) do
		if e:GetClass() == "starfall_prop" then
			local mesh = e.ACF_Volumetric_Mesh
			local mats = e.ACF_Volumetric_Materials or {}
			local list = {}
			for i = 1, mesh and #mesh.Convexes or 0 do list[#list + 1] = tostring(mats[i] or (mesh.Convexes[i].Material)) end
			Say("armour prop %d: convexes %s, physobj %s, mass %.0f, parent %s, alpha %d, materials %s", e:EntIndex(),
				mesh and #mesh.Convexes or "none", tostring(IsValid(e:GetPhysicsObject())),
				IsValid(e:GetPhysicsObject()) and e:GetPhysicsObject():GetMass() or -1, tostring(e:GetParent() == plate), e:GetColor().a,
				table.concat(list, ","))
		end
	end
	local ok, results, faults = pcall(ACF.RunAllBaseplateAutotests, plate)
	if not ok then Say("autotest error %s", tostring(results)) return end
	Say("autotest faults: %s", tostring(faults))
	for _, r in ipairs(results or {}) do
		if not r.OK then
			local first = istable(r.Results) and r.Results[1]
			Say("  FAIL %s: %s", r.Test.ID, first and tostring(first.Msg) or tostring(r.Results))
		end
	end
	local start = plate:GetPos()
	for _, e in ipairs(made) do
		if IsValid(e) and not IsValid(e:GetParent()) then
			local phys = e:GetPhysicsObject()
			if IsValid(phys) then phys:EnableMotion(true) phys:Wake() end
		end
	end
	local function Clearance(e) -- height over the ground straight under the entity
		local p = e:GetPos()
		local tr = util.TraceLine({ start = p, endpos = p - Vector(0, 0, 2000), mask = MASK_SOLID_BRUSHONLY })
		return tr.Hit and (p.z - tr.HitPos.z) or -1
	end
	local function Report(t)
		if not IsValid(plate) then Say("plate gone at %d s", t) return end
		local wheels = {}
		for _, e in ipairs(made) do
			if IsValid(e) and e:GetClass() == "prop_physics" then
				local local_ = plate:WorldToLocal(e:GetPos())
				wheels[#wheels + 1] = string.format("[clear %.1f, from plate %.0f %.0f %.0f, spherical %s]", Clearance(e), local_.x, local_.y, local_.z,
					tostring(e._IsSpherical))
			end
		end
		Say("t=%ds plate moved %s, angles %s, clearance %.1f; wheels %s", t, tostring(plate:GetPos() - start), tostring(plate:GetAngles()),
			Clearance(plate), table.concat(wheels, " "))
	end
	Report(0)
	for _, t in ipairs({ 2, 5, 10 }) do timer.Simple(t, function() Report(t) end) end
end)

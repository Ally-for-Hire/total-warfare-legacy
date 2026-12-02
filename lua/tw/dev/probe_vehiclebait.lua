-- Dev probe (H24 / H21; tw_live_report vehiclebait): is a player in an ACF vehicle killable by the war? One generated
-- tank (not a TW unit: a player's own build) is pasted on open ground ~2500 u in front of a live TW vehicle, the first
-- human is seated in it and has provoked that vehicle's side (TW.Provoke, as killing three of its units would); for 55 s
-- every 11 s: the tank's ACF health left (sum over its parts), parts destroyed, the player's health, and whether the
-- enemy vehicle has him as its target. Run `gunnery live` with it for the shots and hits.
local function Say(...) print("[TW-vbait] " .. string.format(...)) end
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sh_marks", "sv_chassis" }) do include("tw/" .. name .. ".lua") end
local Style, Layout, Plates, Slabs, Chassis = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Chassis

local ply = player.GetHumans()[1]
if not IsValid(ply) then Say("needs a human") return end
local unit
for _, u in ipairs(TW.Units.List) do if u.Alive and u.Activated and IsValid(u.Baseplate) and IsValid(u.Base) then unit = u break end end
if not unit then Say("no live vehicle") return end

local at
for _, turn in ipairs({ 0, 30, -30, 60, -60, 90, -90 }) do
	local dir = unit.Baseplate:GetForward()
	dir:Rotate(Angle(0, turn, 0))
	local x, y = unit.Pos.x + dir.x * 2500, unit.Pos.y + dir.y * 2500
	local z = TW.Units.GroundAt(x, y, unit.Pos.z)
	if z and util.IsInWorld(Vector(x, y, z + 120)) then
		local sight = util.TraceLine({ start = unit.Pos + Vector(0, 0, 80), endpos = Vector(x, y, z + 60), mask = MASK_SOLID_BRUSHONLY })
		if not sight.Hit then at = Vector(x, y, z) break end
	end
end
if not at then Say("no open ground in sight of the vehicle") return end

local design = Layout.Fit(Style.Vehicle(1, { class = "tank" }), 2)
local shape = Style.Shape(design, 3)
local bodies = Plates.Mesh(shape)
TW.Look.PaintPlates(bodies, shape, 3, 1)
local dupe = Chassis.Dupe(Chassis.Spec(shape, design.wheels, 3, Layout.Parts(design, shape), design.class, bodies), Slabs.PropSpecs(Slabs.Pack(Slabs.Build(bodies))),
	TW.Look.Parts(bodies, (TW.Kit.Bodies(design, shape, 3, bodies))), TW.Look.Paints("woodland", 3), TW.Marks.Find(shape, 3, bodies, "woodland", 1))
local facing = (unit.Pos - at):Angle()
local made = TW.Paste.Run(dupe, at + Vector(0, 0, -Chassis.GROUND), Angle(0, facing.y, 0))
if not made then Say("paste failed") return end
local parts, seat = {}, nil
for _, e in ipairs(made) do
	if IsValid(e) then
		parts[#parts + 1] = e
		if e:IsVehicle() then seat = e end
		if e.CPPISetOwner then e:CPPISetOwner(ply) end
	end
end
if not seat then -- the All-In-One controller makes its seat after the paste
	for _, e in ipairs(ents.FindInSphere(at, 300)) do if e:IsVehicle() then seat = e break end end
end
if not IsValid(seat) then -- no seat yet: one parented to the hull's root on top of it, as a player's build has
	local root = parts[1]
	while IsValid(root:GetParent()) do root = root:GetParent() end
	seat = ents.Create("prop_vehicle_prisoner_pod")
	seat:SetModel("models/nova/airboat_seat.mdl")
	seat:SetKeyValue("vehiclescript", "scripts/vehicles/prisoner_pod.txt")
	seat:SetPos(root:LocalToWorld(Vector(0, 0, root:OBBMaxs().z + 2)))
	seat:SetAngles(root:GetAngles())
	seat:Spawn()
	seat:SetParent(root)
	parts[#parts + 1] = seat
end

if not ply:Alive() then ply:Spawn() end
ply:GodDisable()
ply:SetHealth(100)
ply:SetMoveType(MOVETYPE_WALK)
ply:EnterVehicle(seat)
for _ = 1, 3 do TW.Provoke(ply, unit.Base, true) end

local function Health()
	local sum, dead = 0, 0
	for _, e in ipairs(parts) do
		if not IsValid(e) then dead = dead + 1
		elseif e.ACF and e.ACF.Health then sum = sum + e.ACF.Health end
	end
	return math.floor(sum), dead
end
local startHealth = Health()
Say("seated in a pasted tank (%d parts, ACF health %d) %d u from %s (%s), in seat: %s", #parts, startHealth, math.floor(at:Distance(unit.Pos)),
	tostring(unit.Entry and unit.Entry.Name), unit.Base:GetFactionName(), tostring(ply:InVehicle()))
for i = 1, 5 do
	timer.Simple(i * 11, function()
		local left, dead = Health()
		Say("t%d tank health %d of %d, parts gone %d, player hp %d alive %s in seat %s, target of %s", i * 11, left, startHealth, dead,
			IsValid(ply) and ply:Health() or -1, tostring(IsValid(ply) and ply:Alive()), tostring(IsValid(ply) and ply:InVehicle()),
			tostring(unit.Alive and unit.Target and unit.Target.Ply == ply))
		if i == 5 then
			if IsValid(ply) and ply:InVehicle() then ply:ExitVehicle() end
			if IsValid(ply) then ply:GodEnable() end
			for _, e in ipairs(parts) do SafeRemoveEntity(e) end
		end
	end)
end

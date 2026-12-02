-- Dev probe (H24 / H21; tw_live_report vehiclebait): is a player in an ACF vehicle killable by the war? One generated
-- tank (not a TW unit: a player's own build) is pasted on open ground ~2500 u in front of a live TW vehicle, the first
-- human is seated in it and has provoked that vehicle's side (TW.Provoke, as killing three of its units would); for 55 s
-- every 11 s: the tank's crew alive (ACF knocks a vehicle out when its crew are dead; the player himself is immortal),
-- its ACF health left (sum over its parts), parts destroyed, and how many live TW vehicles have him as their target.
-- Run `gunnery live` with it for the shots and hits.
local function Say(...) print("[TW-vbait] " .. string.format(...)) end
for _, name in ipairs({ "sv_style", "sv_mount", "sv_layout", "sv_plates", "sv_slabs", "sv_look", "sv_kit", "sh_marks", "sv_chassis" }) do include("tw/" .. name .. ".lua") end
local Style, Layout, Plates, Slabs, Chassis = TW.Style, TW.Layout, TW.Plates, TW.Slabs, TW.Chassis

local ply = player.GetHumans()[1]
if not IsValid(ply) then Say("needs a human") return end
-- open ground in sight of any live vehicle, ahead of it or turned up to 90 degrees, 2500 u off or nearer
local unit, at
for _, u in ipairs(TW.Units.List) do
	if u.Alive and u.Activated and IsValid(u.Baseplate) and IsValid(u.Base) then
		for _, range in ipairs({ 2500, 1500 }) do
			for _, turn in ipairs({ 0, 30, -30, 60, -60, 90, -90 }) do
				local dir = u.Baseplate:GetForward()
				dir:Rotate(Angle(0, turn, 0))
				local x, y = u.Pos.x + dir.x * range, u.Pos.y + dir.y * range
				local z = TW.Units.GroundAt(x, y, u.Pos.z)
				if z and util.IsInWorld(Vector(x, y, z + 120)) then
					local sight = util.TraceLine({ start = u.Pos + Vector(0, 0, 80), endpos = Vector(x, y, z + 60), mask = MASK_SOLID_BRUSHONLY })
					if not sight.Hit then unit, at = u, Vector(x, y, z) break end
				end
			end
			if at then break end
		end
		if at then break end
	end
end
if not at then Say("no open ground in sight of a live vehicle") return end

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
ply:SetMoveType(MOVETYPE_WALK)
ply:EnterVehicle(seat)
for _ = 1, 3 do TW.Provoke(ply, unit.Base, true) end

local function Health()
	local sum, dead, crew = 0, 0, 0
	for _, e in ipairs(parts) do
		if not IsValid(e) then dead = dead + 1
		else
			if e.ACF and e.ACF.Health then sum = sum + e.ACF.Health end
			if e:GetClass() == "acf_crew" and not (ACF.IsDestroyed and ACF.IsDestroyed(e)) and (not e.ACF or e.ACF.Health > 0) then crew = crew + 1 end
		end
	end
	return math.floor(sum), dead, crew
end
local function Aimers()
	local n = 0
	for _, u in ipairs(TW.Units.List) do
		local t = u.Alive and u.Target
		if t and (t.Ply == ply or (t.Ent and table.HasValue(parts, t.Ent))) then n = n + 1 end
	end
	return n
end
local startHealth, _, startCrew = Health()
Say("seated in a pasted tank (%d parts, ACF health %d) %d u from %s (%s), in seat: %s", #parts, startHealth, math.floor(at:Distance(unit.Pos)),
	tostring(unit.Entry and unit.Entry.Name), unit.Base:GetFactionName(), tostring(ply:InVehicle()))
for i = 1, 5 do
	timer.Simple(i * 11, function()
		local left, dead, crew = Health()
		Say("t%d crew alive %d of %d, tank health %d of %d, parts gone %d, in seat %s, targeted by %d vehicles (nearest: %s)", i * 11, crew, startCrew,
			left, startHealth, dead, tostring(IsValid(ply) and ply:InVehicle()), Aimers(), tostring(unit.Alive and unit.Target and unit.Target.Ply == ply))
		if i == 5 then
			if IsValid(ply) and ply:InVehicle() then ply:ExitVehicle() end
			for _, e in ipairs(parts) do SafeRemoveEntity(e) end
		end
	end)
end

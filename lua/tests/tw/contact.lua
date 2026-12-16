-- Two version 2 tanks in the real game: one drives into the other. Run once with the hull contact hook removed (what
-- the engine alone does: only the thin floor plates meet) and once with it, and print how close their middles came against the hulls' length.
local function Ready() return ACF ~= nil and TW and TW.Contact and TW.Foundry and TW.Foundry.DupeV2 and TW.Paste and TW.Paste.Run end

local function RunToEnd(fn, ...) -- DupeV2 yields; nothing else would resume it here
	local co = coroutine.create(fn)
	local ok, first = coroutine.resume(co, ...)
	while ok and coroutine.status(co) ~= "dead" do ok, first = coroutine.resume(co) end
	return ok and first or nil
end

local function Paste(state, dupe, pos)
	local _, _, job = TW.Paste.Run(dupe, pos, Angle(0, 0, 0))
	local bodies = {}
	for _, ent in pairs(job and job.Created or {}) do
		if IsValid(ent) then
			TWTest.Track(state, ent)
			if not IsValid(ent:GetParent()) then bodies[#bodies + 1] = ent end
		end
	end
	return job and job.Created[1], bodies
end

local function Loose(bodies)
	for _, ent in ipairs(bodies) do
		local phys = ent:GetPhysicsObject()
		if IsValid(phys) then phys:EnableMotion(true) phys:Wake() end
	end
end

-- Flat open ground for a run of 1000 u along +y (the paste's heading): away from the spawn building (a hull fell through its floor).
local function FlatRun(spot)
	for ring = 6, 20 do
		for _, way in ipairs({ Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0) }) do
			local start = spot + way * (ring * 400) + Vector(0, 0, 200)
			local first, flat
			for along = -200, 800, 100 do
				local from = start + Vector(0, along, 0)
				local hit = util.TraceLine({ start = from, endpos = from - Vector(0, 0, 2000), mask = MASK_SOLID_BRUSHONLY })
				first = first or hit.HitPos.z
				flat = hit.Hit and not hit.StartSolid and math.abs(hit.HitPos.z - first) < 4
				if not flat then break end
			end
			if flat then return Vector(start.x, start.y, first) end
		end
	end
end

-- A drives at B for six seconds. Returns the closest their middles came along A's first heading, and B's hull length.
local function Ram(state, dupe, spot)
	local origin = spot + Vector(0, 0, (tonumber(dupe.HeadEnt and dupe.HeadEnt.Z) or 0) + 6)
	local a, bodiesA = Paste(state, dupe, origin)
	local forward = a:GetForward()
	forward.z = 0
	forward:Normalize()
	local b, bodiesB = Paste(state, dupe, origin + forward * 450)
	a.TW_Unit, b.TW_Unit = {}, {}
	TWTest.WaitUntil(function() return false end, 3) -- ACF links and masses the parts
	Loose(bodiesA)
	Loose(bodiesB)
	TWTest.WaitUntil(function() return false end, 2) -- settle on the wheels
	local closest = math.huge
	hook.Add("Tick", "TWTest_Ram", function()
		if not (IsValid(a) and IsValid(b)) then return end
		local push = forward * (200 - a:GetPhysicsObject():GetVelocity():Dot(forward)) * 0.08
		for _, ent in ipairs(bodiesA) do if IsValid(ent) then ent:GetPhysicsObject():AddVelocity(push) end end
		closest = math.min(closest, (b:GetPos() - a:GetPos()):Dot(forward))
	end)
	TWTest.WaitUntil(function() return false end, 6)
	hook.Remove("Tick", "TWTest_Ram")
	local lo, hi = b:OBBMins(), b:OBBMaxs()
	for _, child in pairs(b:GetChildren()) do
		if child:GetClass() == "starfall_prop" then
			local mn, mx = child:OBBMins(), child:OBBMaxs()
			local p, q = b:WorldToLocal(child:LocalToWorld(mn)), b:WorldToLocal(child:LocalToWorld(mx))
			lo.x, hi.x = math.min(lo.x, p.x, q.x), math.max(hi.x, p.x, q.x)
		end
	end
	return closest, hi.x - lo.x
end

return {
	groupName = "TW: vehicle hulls collide",
	afterEach = TWTest.Cleanup,
	cases = {
		{
			name = "A tank driven into another is stopped by its hull, not driven through",
			async = true,
			coroutine = true,
			timeout = 60,
			func = function(state)
				TWTest.WaitForReady()
				TWTest.WaitUntil(Ready, 20)
				TWTest.WaitUntil(function() return ACF.ActiveBaseplatesArray ~= nil end, 5)
				TWTest.WaitUntil(function() return false end, 2)
				local dupe = RunToEnd(TW.Foundry.DupeV2, { Class = "tank", Seed = 4201, Tier = 2, Schools = { "slab" }, Livery = "woodland" })
				expect(dupe ~= nil).to.beTrue()
				local on = hook.GetTable().Tick.TW_HullContact
				local spot = FlatRun(TWTest.Spot())
				expect(spot ~= nil).to.beTrue()
				hook.Remove("Tick", "TW_HullContact")
				local bare, length = Ram(state, dupe, spot)
				hook.Add("Tick", "TW_HullContact", on)
				TWTest.Cleanup(state)
				TWTest.WaitUntil(function() return false end, 1)
				local held = Ram(state, dupe, spot)
				print(string.format("[TW-CONTACT] hull length %.0f; closest middles without contact %.0f, with it %.0f", length, bare, held))
				expect(held > length - 30).to.beTrue()
				done()
			end,
		},
	},
}

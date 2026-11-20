-- Fair share of the global unit cap (sv_commander.lua): a base at its share takes no slot while a rival is starved, and an
-- over-share base hands back one dormant, unwatched vehicle when the cap is full.
return function(Check, Root)
	local Saved = { AB = PB.ActiveBases, Cmd = PB.Commander, V = PB.Vehicles, Gov = PB.Gov, All = PB.Units.All, NH = PB.Units.NearestHuman2,
		Every = PB.Sched.Every }
	local function MkBase(Name, Count, Max)
		return { N = Count, PBState = {}, GetBaseActive = function() return true end, GetUnitCount = function(B) return B.N end,
			GetMaxUnits = function() return Max or 8 end, GetFactionName = function() return Name end }
	end
	local A, B = MkBase("Crimson", 4), MkBase("Azure", 0)
	local Bases = { A, B }
	PB.ActiveBases = function() return Bases end
	PB.Vehicles = PB.Vehicles or { Queue = {} }
	PB.Vehicles.Queue = PB.Vehicles.Queue or {}
	local Cap = 4
	PB.Gov = { MaxUnits = function() return Cap end }
	PB.Commander = nil
	PB.Sched.Every = function() end
	dofile(Root .. "lua/pb/sv_commander.lua")
	local Cmd = PB.Commander
	Check("share: ceil(cap / bases)", Cmd.Share(4, 2) == 2 and Cmd.Share(5, 2) == 3 and Cmd.Share(1, 3) == 1)
	Check("share: a starved rival is found", Cmd.Starved(A, 2) == B)
	Check("share: the starved base is not held back", Cmd.OverShare(B, 0) == false)
	Check("share: the full base is held back", Cmd.OverShare(A, 4) == true)
	B.N = 2
	Check("share: no rival starved, no hold", Cmd.OverShare(A, 4) == false)
	B.GetMaxUnits = function() return 0 end
	B.N = 0
	Check("share: a rival with no cap of its own is not starved", Cmd.OverShare(A, 4) == false)
	Bases = { A }
	Check("share: one base keeps the whole cap", Cmd.OverShare(A, 4) == false)

	-- Yield: Crimson holds the whole cap of 4, Azure is on 0.
	B.GetMaxUnits, B.N, Bases = function() return 8 end, 0, { A, B }
	local Recycled, Mine = 0, {}
	for I = 1, 4 do Mine[I] = { Alive = true, Dormant = I > 1, Pos = Vector(I, 0, 0), Recycle = function() Recycled = Recycled + 1 end } end
	PB.Units.All = function() return Mine end
	local Near = math.huge
	PB.Units.NearestHuman2 = function() return Near end
	local S = { Stats = {} }
	Cmd.Yield(A, S, Mine, 100)
	Check("yield: an over-share base hands back one dormant unit", Recycled == 1 and S.Stats.Yielded == 1)
	Cmd.Yield(A, S, Mine, 110)
	Check("yield: at most one per 30 s", Recycled == 1)
	Near = 100 * 100
	Cmd.Yield(A, S, Mine, 200)
	Check("yield: never a unit a player is near", Recycled == 1)
	Near = math.huge
	B.N = 2
	Cmd.Yield(A, S, Mine, 300)
	Check("yield: none once the rival has its share", Recycled == 1)
	B.N = 0
	Cap = 8
	Cmd.Yield(A, S, Mine, 400)
	Check("yield: none while the cap has room", Recycled == 1)
	-- What the HUD shows as "Vehicles n/cap": the cap a base may field now, not its paper cap.
	Cap, Bases = 4, { A, B }
	A.GetMaxUnits, B.GetMaxUnits = function() return 8 end, function() return 8 end
	A.N, B.N = 4, 0
	PB.Units.All = function() return { 1, 2, 3, 4 } end
	Check("cap now: a starved base shows its share, though the cap is full", Cmd.CapNow(B, 0) == 2)
	Check("cap now: a base over its share shows what it holds (it hands slots back)", Cmd.CapNow(A, 4) == 4)
	A.N, B.N = 2, 2
	Check("cap now: both at their share show it", Cmd.CapNow(A, 2) == 2 and Cmd.CapNow(B, 2) == 2)
	Bases = { A }
	PB.Units.All = function() return { 1 } end
	Check("cap now: one base may use the whole cap", Cmd.CapNow(A, 1) == 4)
	A.GetMaxUnits = function() return 3 end
	Check("cap now: never above the base's own cap", Cmd.CapNow(A, 1) == 3)

	-- A removed base takes its base-keyed state with it (weak keys alone kept dead bases' tables alive).
	local SZ, SForBase, SInf, SIntel = PB.Zones, PB.Units.ForBase, PB.Infantry, PB.Intel
	PB.Zones = { All = function() return {} end }
	PB.Units.ForBase = function() return {} end
	PB.Infantry, PB.Intel = { Pinners = { [A] = { x = 1 }, [B] = { y = 1 } } }, { ByBase = { [A] = {}, [B] = {} } }
	PB.Vehicles.LastByBase = { [A] = 1, [B] = 2 }
	PB.Units.LastRelease[A] = 5
	Cmd.OnBaseRemoved(A)
	Check("base removed: its pinners, intel, spawn time and release time are dropped", PB.Infantry.Pinners[A] == nil
		and PB.Intel.ByBase[A] == nil and PB.Vehicles.LastByBase[A] == nil and PB.Units.LastRelease[A] == nil)
	Check("base removed: other bases keep theirs", PB.Infantry.Pinners[B] ~= nil and PB.Intel.ByBase[B] ~= nil and PB.Vehicles.LastByBase[B] == 2)
	PB.Zones, PB.Units.ForBase, PB.Infantry, PB.Intel = SZ, SForBase, SInf, SIntel
	PB.ActiveBases, PB.Commander, PB.Vehicles, PB.Gov, PB.Sched.Every = Saved.AB, Saved.Cmd, Saved.V, Saved.Gov, Saved.Every
	PB.Units.All, PB.Units.NearestHuman2 = Saved.All, Saved.NH
end

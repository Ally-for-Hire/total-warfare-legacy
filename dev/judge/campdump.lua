-- Read-only camp recorder for before/after pictures without a game client. Copy into a test clone's
-- garrysmod/lua/autorun/server/ before it boots. Every 60 s (15 times) writes data/tw_judge/camps_<second>.txt:
-- each structure with its standing pieces as 8 world corners. dev/judge/campdraw.py draws it.
local function Corners(ent, p)
	local out = {}
	for _, z in ipairs({ -1, 1 }) do
		for _, c in ipairs({ { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }) do
			local w = ent:LocalToWorld(Vector(p.X + c[1] * p.HX, p.Y + c[2] * p.HY, p.Z + z * p.HZ))
			out[#out + 1] = { math.floor(w.x), math.floor(w.y), math.floor(w.z) }
		end
	end
	return out
end

local function Side(pos)
	local best, name = math.huge, "?"
	for _, base in ipairs(TW and TW.ActiveBases and TW.ActiveBases() or {}) do
		local d = IsValid(base) and base:GetPos():DistToSqr(pos)
		if d and d < best then best, name = d, base.GetFactionName and base:GetFactionName() or "?" end
	end
	return name
end

local function Dump()
	local rows = {}
	for _, ent in ipairs(ents.FindByClass("tw_structure")) do
		local st = ent.GetStructure and ent:GetStructure()
		if st and st.Pieces then
			local pieces = {}
			for _, p in ipairs(st.Pieces) do
				if p.Stage <= st.Stage and p.HP > 0 and not p.Ghost then pieces[#pieces + 1] = Corners(ent, p) end
			end
			rows[#rows + 1] = { id = ent:EntIndex(), kind = st.Kind, side = Side(ent:GetPos()), pieces = pieces }
		end
	end
	if #rows == 0 then return end
	file.CreateDir("tw_judge")
	file.Write("tw_judge/camps_" .. math.floor(CurTime()) .. ".txt", util.TableToJSON({ map = game.GetMap(), rows = rows }))
end

timer.Create("TW_CampDump", 60, 15, Dump)

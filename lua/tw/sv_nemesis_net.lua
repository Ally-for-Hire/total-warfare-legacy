-- Commanders, the part that is told: the snapshot clients draw (cl_nemesis.lua, cl_nemesis_menu.lua), and the two
-- console commands (forget everyone; dump the roster for live checks). After sv_nemesis.lua.
local N = TW.Nemesis

if util.AddNetworkString then util.AddNetworkString(N.NET) util.AddNetworkString(N.ASK) end

--- Everything a client shows: each active side, its people and its story.
function N.Snapshot()
	local out = { Sides = {} }
	for _, base in ipairs(TW.ActiveBases()) do
		local name = base:GetFactionName()
		local side = N.Enabled:GetBool() and N.State.Sides[name]
		if side then
			local officers = {}
			for _, o in ipairs(side.Officers) do
				local grudges = {}
				for key, heat in pairs(o.Grudges) do grudges[#grudges + 1] = { (key:gsub("^player:", "")), heat } end
				table.sort(grudges, function(a, b) return a[2] > b[2] end)
				local rival = o.Rival and N.Find(o.Rival)
				local npc = N.Field[o.Id]
				officers[#officers + 1] = { Id = o.Id, Name = o.Name, School = o.School, Rank = N.Rank(o), RankName = N.RankName(o), Title = N.Title(o),
					Epithet = o.Epithet, Nature = o.Nature, Origin = o.Origin, Kills = o.Kills, Wrecks = o.Wrecks, Scars = o.Scars, Grudges = grudges,
					Trophies = o.Trophies, Rival = rival and rival.Name or nil, Ent = IsValid(npc) and npc:EntIndex() or 0,
					Away = (N.Away[o.Id] or 0) > CurTime(), Chief = o.Id == side.Chief }
			end
			local color = base:GetColorObj()
			local mottoes = N.Mottoes[officers[1] and officers[1].School or "army"] or N.Mottoes.army
			local story = {}
			for i = math.max(1, #side.Story - 9), #side.Story do story[#story + 1] = side.Story[i] end
			out.Sides[#out.Sides + 1] = { Base = base:EntIndex(), Name = name, R = color.r, G = color.g, B = color.b,
				Motto = mottoes[tonumber(util.CRC(name)) % #mottoes + 1], Headless = (N.Headless[name] or 0) > CurTime(),
				Officers = officers, Fallen = side.Fallen, Story = story }
		end
	end
	return out
end

function N.Send(ply)
	local data = util.Compress(util.TableToJSON(N.Snapshot()))
	if not data or #data > 60000 then return end
	net.Start(N.NET)
	net.WriteUInt(#data, 16)
	net.WriteData(data, #data)
	if ply then net.Send(ply) else net.Broadcast() end
end

net.Receive(N.ASK, function(_, ply)
	if not IsValid(ply) or (ply.TW_NemAsked or 0) > CurTime() then return end
	ply.TW_NemAsked = CurTime() + 2
	N.Send(ply)
end)

concommand.Add("tw_nemesis_forget", function(ply)
	if IsValid(ply) and not ply:IsSuperAdmin() then return end
	for _, npc in pairs(N.Field) do if IsValid(npc) then npc.TW_Nem = nil npc:SetNW2String("TW_Nem", "") end end
	for _, squad in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do squad.NemId = nil end
	N.State, N.Field, N.Away, N.Headless = N.Clean(nil), {}, {}, {}
	N.Dirty, N.Unsaved = true, true
	N.Save()
	N.Think()
end)

-- Read only: the roster and who is on the field, for the live checks.
concommand.Add("tw_nemesis_dump", function(ply)
	if IsValid(ply) and not ply:IsSuperAdmin() then return end
	local out = N.Snapshot()
	out.Field = {}
	for id, npc in pairs(N.Field) do
		if IsValid(npc) then local p = npc:GetPos() out.Field[id] = { math.floor(p.x), math.floor(p.y), math.floor(p.z), math.floor(npc:GetAngles().y) } end
	end
	out.Bases = {}
	for _, base in ipairs(TW.ActiveBases()) do
		local p = base:GetPos()
		local g = base.TWState and base.TWState.General
		out.Bases[base:GetFactionName()] = { Yaw = math.floor(base:GetAngles().y), Pos = { math.floor(p.x), math.floor(p.y), math.floor(p.z) }, Orders = g and g.NemKeys, Forts = TW.Doctrine.Of(base).FortCells, Main = TW.Doctrine.Of(base).MainEvery }
	end
	file.CreateDir("tw_live")
	file.Write("tw_live/nemesis.json", util.TableToJSON(out, true))
end, nil, "Dev: write the commanders' roster and who is on the field to data/tw_live/nemesis.json.")

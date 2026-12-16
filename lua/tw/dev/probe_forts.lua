-- `tw_live_report forts`: why each side does or does not fortify, to data/tw_live/forts.json. Per side: its doctrine's
-- fort budget, its supply, and each cell Sectors.FortCells picks with the reasons (sv_fort_why.lua), whether it is hot,
-- whether a crew stands near, and the pieces standing; plus every walled site's hold record. Reads only.
local F, W, S = TW.Fort, TW.FortWhy, TW.Sectors
local out = { Sides = {}, Holds = {}, Cells = S and S.N or 0 }
local function Dug(i) local list = F.CellSites[i] and F.Pieces[F.CellSites[i]] return list ~= nil and #list > 0 end
for _, base in ipairs(TW.ActiveBases()) do
	local profile = TW.Doctrine and TW.Doctrine.Of(base)
	local row = { Name = base:GetFactionName(), Points = base:GetPoints(), FortCells = profile and profile.FortCells, Picked = {} }
	if S and S.N > 0 and W and (row.FortCells or 0) > 0 then
		local ctx = W.Context(base, CurTime(), Dug)
		local picked, why = S.FortCells(base, row.FortCells, function(i, score) return W.Judge((W.Facts(S, i, score, ctx))) end)
		for _, i in ipairs(picked) do
			local spot, first = S.Spot[i], why[i] and why[i][1]
			local crew = TW.Infantry and F.Crew(TW.Infantry.Squads or {}, base, spot, F.CELL_R + 300, TW.BasesHostile)
			local list = F.CellSites[i] and F.Pieces[F.CellSites[i]]
			row.Picked[#row.Picked + 1] = { Cell = i, At = { math.floor(spot.x), math.floor(spot.y), math.floor(spot.z) },
				Why = why[i] and W.Line(why[i]), Hot = first ~= nil and (first.Key == "seen" or first.Key == "loss"),
				Crew = crew ~= nil, Pieces = list and #list or 0 }
		end
	end
	out.Sides[#out.Sides + 1] = row
end
for _, rec in ipairs(F.Holds()) do
	out.Holds[#out.Holds + 1] = { Side = rec.Owner:GetFactionName(), At = { math.floor(rec.Pos.x), math.floor(rec.Pos.y) }, Done = rec.Done, Hot = rec.Hot }
end
out.Digs, out.Squads = {}, {}
for _, job in ipairs(F.DigList(CurTime())) do out.Digs[#out.Digs + 1] = { Side = job.Owner:GetFactionName(), At = { math.floor(job.Pos.x), math.floor(job.Pos.y) } } end
local now = CurTime()
for _, s in ipairs(TW.Infantry and TW.Infantry.Squads or {}) do
	if IsValid(s.Base) and s.Pos then
		out.Squads[#out.Squads + 1] = { Side = s.Base:GetFactionName(), Kind = s.Kind, Role = s.Role, Guerrilla = s.Guerrilla,
			Order = s.Order and s.Order.Type, At = { math.floor(s.Pos.x), math.floor(s.Pos.y) }, Escort = s.Escort ~= nil,
			Ply = s.EscortPly ~= nil, Bailed = s.Bailed and true or false, Errand = s.Errand and s.Errand > now or false }
	end
end
out.Clips, out.PieceCount = {}, 0
for site, list in pairs(F.Pieces) do -- each standing piece whose box overlaps a solid thing that is not a fort piece
	for _, ent in ipairs(list) do
		if IsValid(ent) then
			out.PieceCount = out.PieceCount + 1
			local lo, hi = ent:WorldSpaceAABB()
			for _, other in ipairs(ents.FindInBox(lo, hi)) do
				if other ~= ent and IsValid(other) and not other.TW_Fort and not other:IsWorld() and IsValid(other:GetPhysicsObject()) and other:GetClass() ~= "tw_soldier" then
					local p = ent:GetPos()
					out.Clips[#out.Clips + 1] = { At = { math.floor(p.x), math.floor(p.y), math.floor(p.z) }, Piece = ent:GetModel(), Other = other:GetClass(), Model = other:GetModel(),
						Gap = math.floor(p:Distance(other:GetPos())), Base = IsValid(site) and site.TW_IsBase or false,
						Age = math.floor(CurTime() - ent:GetCreationTime()), OtherAge = math.floor(CurTime() - other:GetCreationTime()) }
				end
			end
		end
	end
end
out.Emplacements = {} -- each emplacement (sv_emplace.lua): its stage and the parts standing
for _, rec in ipairs(TW.Emplace and TW.Emplace.List or {}) do
	local models = {}
	for _, part in ipairs(rec.Parts or {}) do if IsValid(part) then models[#models + 1] = part:GetModel() end end
	out.Emplacements[#out.Emplacements + 1] = { Kind = rec.Kind, Stage = rec.Stage, Weapon = IsValid(rec.Ent) and rec.Ent:GetModel() or false,
		Side = rec.Post and IsValid(rec.Post.Owner) and rec.Post.Owner:GetFactionName() or "", Parts = models,
		At = { math.floor(rec.X or 0), math.floor(rec.Y or 0) } }
end
file.CreateDir("tw_live")
file.Write("tw_live/forts.json", util.TableToJSON(out, true))
MsgN("[TW-live] forts: " .. #out.Sides .. " sides, " .. #out.Holds .. " walled sites")

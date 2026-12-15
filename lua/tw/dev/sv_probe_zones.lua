-- Zone probe (sv_extract.lua): every resource site with its kind, holder, post, rig stage, pieces standing and reason.
-- Read-only. Run with `tw_live_reload tw/dev/sv_probe_zones.lua`; writes data/tw_live/zones.json.
local X, E, S = TW.Extract, TW.Expand, TW.Sectors
local out = { T = math.floor(CurTime()), Zones = {} }
if not (X and E and S and S.N and S.N > 0) then out.Error = "no war" end
local byCell = {}
for _, post in ipairs(E and E.Posts or {}) do byCell[post.Cell] = post end
for _, i in ipairs(out.Error and {} or E.Sites) do
	local post, owner = byCell[i], S.Owner[i]
	local zone = post and X.Zones[post]
	local pos = post and post.Pos or S.Spot[i]
	local pieces = {}
	for s, list in pairs(zone and zone.Pieces or {}) do
		for k, ent in pairs(list) do
			if IsValid(ent) then local p = ent:GetPos() pieces[#pieces + 1] = { S = s, K = k, Model = ent:GetModel(), X = math.floor(p.x), Y = math.floor(p.y), Z = math.floor(p.z), Wrecked = ent.TW_Wrecked or nil } end
		end
	end
	out.Zones[#out.Zones + 1] = { Cell = i, Kind = zone and zone.Kind or X.SiteKind[i] or X.KindOf(S.Parts and S.Parts[i], i, X.WetCell(i)), Owner = IsValid(owner) and owner:GetFactionName() or nil,
		Post = post ~= nil, Stage = zone and zone.Stage, Why = zone and zone.Why or X.SiteWhy[i], Rate = post and X.Rate(post) or 0,
		X = pos and math.floor(pos.x), Y = pos and math.floor(pos.y), Z = pos and math.floor(pos.z), Pieces = pieces }
end
out.Sides = {}
for _, side in ipairs(out.Error and {} or TW.ActiveBases()) do
	local posts = 0
	for _, post in ipairs(E.Posts) do if post.Owner == side then posts = posts + 1 end end
	local d = TW.Doctrine and TW.Doctrine.Of(side) or {}
	out.Sides[#out.Sides + 1] = { Name = side:GetFactionName(), Points = math.floor(side:GetPoints()), Posts = posts, PostsMax = d.Posts, Reserve = d.PostReserve, Income = TW.BaseIncome and TW.BaseIncome(side), Upkeep = TW.BaseUpkeep and TW.BaseUpkeep(side) }
end
file.Write("tw_live/zones.json", util.TableToJSON(out, true))
-- For 40 s each player's client also receives what stands at the posts (outside his own PVS), so the evidence camera
-- can film a rig far from him. The hook removes itself.
local spots, untilT = {}, CurTime() + 40
for _, post in ipairs(E and E.Posts or {}) do if post.Pos then spots[#spots + 1] = post.Pos end end
hook.Add("SetupPlayerVisibility", "TW_ProbeZones", function()
	if CurTime() > untilT then hook.Remove("SetupPlayerVisibility", "TW_ProbeZones") return end
	for _, pos in ipairs(spots) do AddOriginToPVS(pos) end
end)

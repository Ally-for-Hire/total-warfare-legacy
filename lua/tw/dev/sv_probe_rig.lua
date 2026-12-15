-- Rig spot probe (sv_extract.lua Place): for every held post's unbuilt pieces, each tried spot's ground trace, height
-- off the post, slope, water depth and solid things within 40 units. Read-only. Run with
-- `tw_live_reload tw/dev/sv_probe_rig.lua`; writes data/tw_live/rig.json.
local X, E = TW.Extract, TW.Expand
local out = { T = math.floor(CurTime()), Posts = {} }
local function Depth(x, y, z)
	local top = Vector(x, y, z + 200)
	local ground = util.TraceLine({ start = top, endpos = Vector(x, y, z - 400), mask = MASK_SOLID_BRUSHONLY })
	local water = util.TraceLine({ start = top, endpos = ground.HitPos, mask = MASK_WATER })
	if not (water.Hit and ground.Hit) or water.StartSolid then return 0 end
	return math.floor(water.HitPos.z - ground.HitPos.z)
end
for _, post in ipairs(X and E and E.Posts or {}) do
	local zone = X.Zones[post]
	if zone and IsValid(post.Owner) and post.Pos then
		local row = { Cell = post.Cell, Kind = zone.Kind, Owner = post.Owner:GetFactionName(), Why = zone.Why, Spots = {} }
		local base = (post.Cell or 0) * 47 % 360
		for s, stage in ipairs(X.KINDS[zone.Kind].Stages) do
			for k, def in ipairs(stage) do
				if not IsValid(zone.Pieces[s][k]) and #row.Spots < 12 then
					local a = math.rad(base + def.A)
					local at = post.Pos + Vector(math.cos(a) * def.R, math.sin(a) * def.R, 0)
					local tr = util.TraceLine({ start = at + Vector(0, 0, 150), endpos = at - Vector(0, 0, 450), mask = MASK_SOLID_BRUSHONLY })
					local solid = 0
					for _, e in ipairs(ents.FindInSphere(tr.HitPos, 40)) do
						if e:GetSolid() ~= SOLID_NONE and not e:IsNPC() and not e:IsPlayer() and not e:IsNextBot() and e:GetClass() ~= "tw_soldier" then solid = solid + 1 end
					end
					row.Spots[#row.Spots + 1] = { S = s, K = k, Room = zone.Room[s][k], Hit = tr.Hit, StartSolid = tr.StartSolid,
						Dz = math.floor(tr.HitPos.z - post.Pos.z), Nz = math.floor(tr.HitNormal.z * 100) / 100, Wet = Depth(at.x, at.y, tr.HitPos.z), Solid = solid }
				end
			end
		end
		out.Posts[#out.Posts + 1] = row
	end
end
file.Write("tw_live/rig.json", util.TableToJSON(out, true))

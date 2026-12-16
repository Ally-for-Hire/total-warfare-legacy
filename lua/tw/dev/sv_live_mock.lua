-- Dev experiment (lua/tw/dev is never shipped): stands a mock-up of stock HL2 props on the ground so
-- a building's look can be judged on screen before it is written into the kits. `tw_live_mock <set> <x> <y> <z>` (host or
-- console; z is the ground), `tw_live_mock_clear`. A set is at most a few dozen non-solid prop_dynamic; nothing is saved.
-- Piece: { model under models/, x, y, yaw, lift }. Each piece is stood on the ground by its own model bounds.
TW.LiveMock = TW.LiveMock or { Ents = {} }
local Mock = TW.LiveMock
local C, W, D, T, J, K = "props_combine/", "props_wasteland/", "props_debris/", "props_trainstation/", "props_junk/", "props_c17/"

Mock.Sets = {
	combine = {
		{ C .. "combineinnerwall001c", 0, 420, 90 }, { C .. "combinetower001", 0, 200, 0 }, { C .. "combine_bunker01", 0, -140, 0 },
		{ C .. "combinebuttress", -250, 180, 90 }, { C .. "combinebuttress", 250, 180, 90 },
		{ C .. "pipes01_cluster02a", -110, 400, 0 }, { C .. "pipes01_cluster02a", 110, 400, 180 },
		{ C .. "combine_barricade_tall03b", -300, -420, 90 }, { C .. "combine_barricade_tall04b", 300, -420, 90 },
		{ C .. "combine_fence01a", -110, -420, 90 }, { C .. "combine_fence01b", 110, -420, 90 },
		{ C .. "combine_barricade_tall04b", -420, -220, 0 }, { C .. "combine_barricade_tall03b", 420, -220, 0 },
		{ C .. "combine_barricade_med02a", -420, 0, 0 }, { C .. "combine_barricade_med02a", 420, 0, 0 },
		{ C .. "combinethumper002", 330, -130, 0 }, { C .. "combine_generator01", -230, -200, 0 },
		{ C .. "combine_monitorbay", 190, -300, 90 }, { C .. "masterinterface", -200, -40, 0 },
		{ C .. "combine_mortar01a", 260, 40, 0 }, { C .. "combine_booth_short01a", -330, 330, 0 },
	},
	rebel = {
		{ T .. "train_boxcar", -150, 0, 0 }, { W .. "cargo_container01", 130, -80, 90 }, { W .. "cargo_container01b", 120, -70, 100, 129 },
		{ W .. "coolingtank01", 280, 220, 0 }, { K .. "truss03a", -150, 360, 0 }, { K .. "truss03a", -30, 360, 0 },
		{ J .. "wood_pallet001a", -90, 360, 0, 258 }, { W .. "chimneypipe02a", -150, 120, 0, 200 },
		{ W .. "exterior_fence002d", -380, 0, 0 }, { W .. "exterior_fence002d", -380, 260, 0 }, { W .. "exterior_fence002d", 400, 60, 0 },
		{ W .. "interior_fence001d", 250, -360, 90 }, { D .. "barricade_tall01a", -20, -350, 90 }, { D .. "barricade_tall04a", -230, -350, 80 },
		{ W .. "barricade001a", 80, -360, 0 }, { D .. "metal_panel01a", -70, -200, 10 }, { D .. "metal_panel01a", -70, -150, -6 },
		{ D .. "metal_panel01a", -72, -100, 4 }, { K .. "oildrum001", 30, 120, 0 }, { K .. "oildrum001", 62, 132, 40 },
		{ K .. "oildrum001_explosive", 40, 160, 0 }, { J .. "wood_crate001a", 20, -220, 15 }, { J .. "wood_crate002a", 70, 250, 60 },
		{ J .. "wood_pallet001a", 150, 200, 30 }, { K .. "furnituremattress001a", -20, 240, 70 }, { "props_lab/citizenradio", 20, -220, 0, 41 },
		{ "props_canal/generator01", -300, -200, 90 }, { K .. "light_floodlight02_off", 200, -250, 200 },
		{ "props_citizen_tech/windmill_blade004a", 130, -80, 0, 258 },
	},
}

function Mock.Clear()
	for _, ent in ipairs(Mock.Ents) do if IsValid(ent) then ent:Remove() end end
	Mock.Ents = {}
end

local function Host(ply) return not IsValid(ply) or ply:IsListenServerHost() end

concommand.Add("tw_live_mock", function(ply, _, args)
	if not Host(ply) then return end
	local set, x, y, z = Mock.Sets[args[1] or ""], tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
	if not (set and x and y and z) then MsgN("[TW-live] tw_live_mock <combine|rebel> <x> <y> <z>") return end
	for _, piece in ipairs(set) do
		local ent = ents.Create("prop_dynamic")
		if IsValid(ent) then
			ent:SetModel("models/" .. piece[1] .. ".mdl")
			local mins = ent:GetModelBounds()
			ent:SetPos(Vector(x + piece[2], y + piece[3], z - mins.z + (piece[5] or 0)))
			ent:SetAngles(Angle(0, piece[4] or 0, 0))
			ent:SetKeyValue("solid", "0")
			ent:Spawn()
			Mock.Ents[#Mock.Ents + 1] = ent
		end
	end
	MsgN("[TW-live] mock " .. args[1] .. ": " .. #set .. " pieces")
end)

concommand.Add("tw_live_mock_clear", function(ply) if Host(ply) then Mock.Clear() end end)

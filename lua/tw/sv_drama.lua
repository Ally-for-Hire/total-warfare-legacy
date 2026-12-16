-- Drama (choreographed chaos and horror, never irritating): what the dying (sv_wounded.lua), nerve
-- (sv_morale.lua) and stage (sv_stage.lua, sv_stage_pieces.lua) files share: the switch, who can see a place, and the
-- one message to clients (cl_drama.lua). Nothing here runs by itself. tw_drama 0 turns all of it off.

TW = TW or {}
TW.Drama = TW.Drama or {}
local D = TW.Drama

D.NET = "tw_drama"
D.KIND = { Omen = 4, Pop = 5 }
D.CV = TW.CV.Drama -- sh_config.lua: tw_drama, in the menu under Records, World rules
util.AddNetworkString(D.NET)

function D.On() return D.CV:GetBool() and TW.CV.Enabled:GetBool() end

--- Distance squared from Pos to the nearest living human (their own eye), math.huge with none.
function D.HumanDist2(pos)
	local best = math.huge
	for _, ply in ipairs(player.GetHumans()) do
		local d = ply:EyePos():DistToSqr(pos)
		if d < best then best = d end
	end
	return best
end

local NEAR2, FAR2, CONE = 700 * 700, 9000 * 9000, 0.45
local Tr = { mask = MASK_SOLID_BRUSHONLY, output = {} }
local UP = Vector(0, 0, 40)
--- True when a human could see Pos now: close by, or in front of them with no wall between, or on a battle-cam screen.
--- Moving men only ever happens where this is false (a shortcut must never be visible).
function D.Seen(pos)
	if TW.CamSees and TW.CamSees(pos.x, pos.y, pos.z) then return true end
	for _, ply in ipairs(player.GetHumans()) do
		local eye = ply:EyePos()
		local d2 = eye:DistToSqr(pos)
		if d2 < NEAR2 then return true end
		if d2 < FAR2 then
			local to = pos + UP - eye
			if ply:InVehicle() or ply:GetAimVector():Dot(to:GetNormalized()) > CONE then
				Tr.start, Tr.endpos = eye, pos + UP
				util.TraceLine(Tr)
				if not Tr.output.Hit then return true end
			end
		end
	end
	return false
end

--- Sends one event of Kind at Pos to every human within Reach; Write (optional) adds the kind's own fields.
function D.Send(kind, pos, reach, write)
	local r2 = reach * reach
	for _, ply in ipairs(player.GetHumans()) do
		if ply:EyePos():DistToSqr(pos) < r2 then
			net.Start(D.NET)
			net.WriteUInt(kind, 3)
			net.WriteVector(pos)
			if write then write() end
			net.Send(ply)
		end
	end
end

local CITIZEN = { "vo/npc/male01/pain07.wav", "vo/npc/male01/pain08.wav", "vo/npc/male01/pain09.wav", "vo/npc/male01/help01.wav",
	"vo/npc/male01/moan01.wav", "vo/npc/male01/moan03.wav", "vo/npc/male01/moan04.wav", "vo/npc/male01/moan05.wav", "vo/npc/male01/no02.wav" }
local COMBINE = { "npc/combine_soldier/pain1.wav", "npc/combine_soldier/pain2.wav", "npc/combine_soldier/pain3.wav", "npc/combine_soldier/vo/requestmedical.wav" }
local PANIC = { "vo/npc/male01/runforyourlife01.wav", "vo/npc/male01/runforyourlife02.wav", "vo/npc/male01/runforyourlife03.wav",
	"vo/npc/male01/ohno.wav", "vo/npc/male01/uhoh.wav", "vo/npc/male01/no01.wav" }

--- A man's voice from Npc: a cry of pain, or with Panic a shout to run. At most one voice a quarter second anywhere.
function D.Cry(npc, panic)
	local now = CurTime()
	if now < (D.NextCry or 0) then return end
	D.NextCry = now + 0.25
	local combine = npc:GetModel():find("combine", 1, true)
	local list = combine and COMBINE or panic and PANIC or CITIZEN
	npc:EmitSound(list[math.random(#list)], 78, math.random(92, 106), 0.9, CHAN_VOICE)
end

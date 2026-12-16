-- The stage's ground checks, and the one set piece that needs no stage: a dying vehicle burns, its ammunition pops, and
-- sometimes it goes up. The fire is the engine's own on the wreck itself, so it ends with the wreck.

TW = TW or {}
TW.Stage = TW.Stage or {}
local S = TW.Stage
local D = TW.Drama
local IsValid, Vector, math = IsValid, Vector, math

-- Levels (live gm_genesis: the war is underground, the player on the surface, no walking route between).
local SNAP2 = 600 * 600
local function Comp(nav, pos)
	local node, d2 = nav.Nearest(pos)
	if node and (not d2 or d2 <= SNAP2) then return nav.Comp[node] end
end
--- Whether a man can walk from A to B (true when the navigation graph cannot say).
function S.Level(a, b)
	local nav = TW.Nav
	if not (nav and nav.Ready and nav.Nearest and nav.Comp) then return true end
	local there = Comp(nav, b)
	return there == nil or Comp(nav, a) == there
end
function S.Walks(pos, base) return S.Level(pos, base:GetPos()) end

local Down = { mask = MASK_SOLID_BRUSHONLY, output = {} }
--- The ground under Pos (looking from 600 u above it), or nil.
function S.Ground(pos, above, below)
	Down.start, Down.endpos = pos + Vector(0, 0, above or 600), pos - Vector(0, 0, below or 1200)
	util.TraceLine(Down)
	local o = Down.output
	if o.Hit and not o.StartSolid and not o.HitSky then return o.HitPos end
end

local function Burst(pos, effect)
	local fx = EffectData()
	fx:SetOrigin(pos)
	fx:SetNormal(vector_up)
	util.Effect(effect, fx, true, true)
end

local Cooking = 0
local function Pop(pos)
	local at = pos + Vector(math.Rand(-60, 60), math.Rand(-60, 60), math.Rand(30, 80))
	Burst(at, math.random() < 0.5 and "cball_explode" or "ManhackSparks")
	sound.Play("ambient/explosions/explode_" .. math.random(1, 6) .. ".wav", at, 82, math.random(160, 220), 0.45)
end

hook.Add("TW_UnitDied", "TW_CookOff", function(unit)
	if Cooking >= 3 or not D.On() then return end
	local plate = unit.Baseplate
	local pos = IsValid(plate) and plate:GetPos() or unit.Pos
	if not pos or D.HumanDist2(pos) > 10000 * 10000 then return end
	pos = Vector(pos.x, pos.y, pos.z)
	Cooking = Cooking + 1
	timer.Simple(25, function() Cooking = math.max(0, Cooking - 1) end)
	if IsValid(plate) then plate:Ignite(90, 0) end
	for _ = 1, math.random(6, 12) do timer.Simple(math.Rand(1, 16), function() Pop(pos) end) end
	if math.random() < 0.6 then
		timer.Simple(math.Rand(5, 14), function()
			Burst(pos + Vector(0, 0, 50), "HelicopterMegaBomb")
			Burst(pos + Vector(0, 0, 70), "Explosion")
			sound.Play("ambient/explosions/explode_4.wav", pos, 120, 85, 1)
			util.ScreenShake(pos, 6, 30, 1.2, 2600)
			D.Send(D.KIND.Pop, pos, 8000)
		end)
	end
end)

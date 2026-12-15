-- TW's bullet tracer, effect "tw_tracer" (the TracerName of tw_soldier's bullets): the same warm spark streak the distant
-- war draws (cl_ambience.lua), here at true size. A bolt LEN units long races from the muzzle to the hit at SPEED with a
-- glowing head, then the effect ends.
local SPARK, GLOW = Material("effects/spark"), Material("sprites/light_glow02_add")
local COL, HEAD = Color(255, 196, 120, 255), Color(255, 170, 90, 200)
local SPEED, LEN, WIDTH, HEAD_SIZE, MAX_LIFE = 9000, 200, 5, 16, 0.6
local EYE_CLEAR2 = 48 * 48 -- a bolt this close to the eye would fill the screen: it is not drawn that frame

local EFFECT = {}

--- Whether the bolt from A to B passes within EYE_CLEAR of Eye.
function EFFECT.NearEye(eye, a, b)
	local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
	local len2 = abx * abx + aby * aby + abz * abz
	local t = len2 > 0 and math.max(0, math.min(1, ((eye.x - a.x) * abx + (eye.y - a.y) * aby + (eye.z - a.z) * abz) / len2)) or 0
	local dx, dy, dz = a.x + abx * t - eye.x, a.y + aby * t - eye.y, a.z + abz * t - eye.z
	return dx * dx + dy * dy + dz * dz < EYE_CLEAR2
end
local NearEye = EFFECT.NearEye

function EFFECT:Init(data)
	local from, to = data:GetStart(), data:GetOrigin()
	local dir = to - from
	local len = dir:Length()
	if len < 1 then self.Life = 0 return end
	dir:Div(len)
	self.From, self.Dir, self.Len = from, dir, len
	self.T0, self.Life = CurTime(), math.min(len / SPEED + 0.03, MAX_LIFE)
	self.A, self.B = Vector(), Vector()
	self:SetRenderBoundsWS(from, to)
end

function EFFECT:Think() return self.T0 ~= nil and CurTime() - self.T0 < self.Life end -- a zero-length shot ends at once

function EFFECT:Render()
	if not self.From then return end
	local head = math.min((CurTime() - self.T0) * SPEED, self.Len)
	local tail = math.max(head - LEN, 0)
	if head <= tail then return end
	local from, dir = self.From, self.Dir
	self.A:SetUnpacked(from.x + dir.x * tail, from.y + dir.y * tail, from.z + dir.z * tail)
	self.B:SetUnpacked(from.x + dir.x * head, from.y + dir.y * head, from.z + dir.z * head)
	if NearEye(EyePos(), self.A, self.B) then return end
	render.SetMaterial(SPARK)
	render.DrawBeam(self.A, self.B, WIDTH, 0, 1, COL)
	render.SetMaterial(GLOW)
	render.DrawSprite(self.B, HEAD_SIZE, HEAD_SIZE, HEAD)
end

effects.Register(EFFECT, "tw_tracer")

-- Brace: a vehicle under the eye of an enemy vehicle it cannot ignore turns its front (the thickest face, TW.Matchup)
-- to it instead of driving on with a flank or the rear showing. It only knows what Unit.Target says (what its side has
-- seen), so it never faces a vehicle it has not made out. The drive (sv_unit_drive.lua) stops and turns while
-- Unit:BraceError returns a bearing error; the brace lasts BRACE_FOR s, then the route goes on for BRACE_AGAIN s.
if not SERVER then return end

local Units = TW.Units
local Unit = Units.Meta
local math_abs, math_deg, math_NormalizeAngle = math.abs, math.deg, math.NormalizeAngle

local BRACE_RANGE_SQR = 3500 * 3500 -- u: nearer than this an exposed side is a real risk
local BRACE_MIN_SQR = 150 * 150 -- u: in contact, turning gains nothing
local BRACE_FOR = 3 -- s one brace may last
local BRACE_AGAIN = 8 -- s of driving on before the next
local DONE_DEG = 12 -- degrees off the bearing that count as facing it
Units.Braces = Units.Braces or 0

--- The yaw error (degrees, to steer by) to present the front to the enemy vehicle this one is aiming at, or nil when no
--- brace is called for. Fwd is the hull's forward; Yaw its heading in degrees.
function Unit:BraceError(now, fwd, yaw)
	local target = self.Target
	local foe = target and target.Visible and target.Unit
	if not (foe and foe ~= self and foe.Alive and foe.Pos and self.Pos) or (self.Order and self.Order.Type == "retreat")
		or self.InSafe then
		self.BraceUntil = nil
		return nil
	end
	local dx, dy = foe.Pos.x - self.Pos.x, foe.Pos.y - self.Pos.y
	local distSq = dx * dx + dy * dy
	if distSq > BRACE_RANGE_SQR or distSq < BRACE_MIN_SQR then self.BraceUntil = nil return nil end
	local matchup = TW.Matchup
	local toYaw = math_deg(math.atan2(dy, dx))
	local offset = self.Diff and self.Diff.Angling and self.Traits and self.Traits.Angle or 0
	local errPlus, errMinus = math_NormalizeAngle(toYaw + offset - yaw), math_NormalizeAngle(toYaw - offset - yaw)
	local err = math_abs(errPlus) < math_abs(errMinus) and errPlus or errMinus
	if self.BraceUntil then
		if now >= self.BraceUntil or math_abs(err) < DONE_DEG then
			self.BraceUntil, self.BraceNext = nil, now + BRACE_AGAIN
			return nil
		end
		self.BraceErr = err
		return err
	end
	if now < (self.BraceNext or 0) then return nil end
	-- Nothing to fear from a vehicle that cannot hurt this one, or that this one cannot hurt either way round.
	local verdict = matchup and matchup.Verdict(self, foe, now) or "fight"
	if verdict == "press" or verdict == "shrug" then return nil end
	if matchup.Face(self.Pos, fwd, foe.Pos) == "front" or math_abs(err) < DONE_DEG then return nil end
	self.BraceUntil = now + BRACE_FOR
	Units.Braces = Units.Braces + 1
	self.BraceErr = err
	return err
end

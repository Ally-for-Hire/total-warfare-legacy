-- Dev probe: tw_live_aim [seconds] samples every war vehicle every 2 s and counts why it is not firing, split by whether
-- it is standing still -> data/tw_live/aim.json. Load with: tw_live_reload tw/dev/sv_probe_aim.lua
if not SERVER then return end

local function Round(v) return v and { math.Round(v.x), math.Round(v.y), math.Round(v.z) } end

-- Why this vehicle's main gun is silent right now, and a note (degrees off, what blocks).
local function Reason(unit, now)
	local tgt = unit.Target
	local gun = unit.Gun1
	if not IsValid(gun) then return "no_gun" end
	if not tgt then
		local near, nearD
		for _, other in ipairs(TW.Units.All()) do
			if other ~= unit and other.Alive and other.Pos and TW.BasesHostile(other.Base, unit.Base) then
				local d = other.Pos:Distance(unit.Pos)
				if not nearD or d < nearD then near, nearD = other, d end
			end
		end
		if near and nearD < unit:EngageRange() then
			return "no_target_enemy_near", { D = math.Round(nearD), Safe = near.InSafe or nil, Home = near.AtHome or nil, Sees = unit:CanSee(near.Pos + Vector(0, 0, 50), function(hit) return hit.TW_Unit == near end) }
		end
		return "no_enemy_in_range"
	end
	local kind = tgt.Unit and "unit" or tgt.Npc and "soldier" or tgt.Ply and "player" or tgt.Con and "contraption" or "mission"
	if not tgt.Visible then return "unseen", { Kind = kind, D = math.Round(unit.Pos:Distance(tgt.Point or unit.Pos)), For = math.Round(now - (tgt.LastSeen or 0)) } end
	if not unit.AimValid or not unit.AimPoint then return "no_aim", { Kind = kind } end
	if unit.InSafe and TW.CV.SafeZone:GetBool() then return "in_safe" end
	local muzzle, aim = unit:Muzzle(), unit.AimPoint
	local tr = util.TraceLine({ start = muzzle, endpos = aim, filter = unit.T.Filter })
	local dist = muzzle:Distance(aim)
	if (tr.HitWorld or TW.Units.MapSolid(tr.Entity)) and TW.Units.Wasted(tr.Fraction, dist) then return "muzzle_blocked", { Kind = kind, Short = math.Round((1 - tr.Fraction) * dist) } end
	if IsValid(tr.Entity) and tr.Entity.TW_Unit ~= tgt.Unit and TW.Friendly(tr.Entity, unit.Base) then return "friend_in_line", { Kind = kind } end
	if tgt.Npc and not tgt.Npc.TW_AT and (gun.Caliber or 100) > 20 then return "main_gun_not_for_soldiers", { Kind = kind, Cal = gun.Caliber } end
	local laid = unit:LaidPoint(aim)
	local want = (laid - muzzle):Angle()
	local have = gun:GetForward():Angle()
	local yaw, pitch = math.NormalizeAngle(want.y - have.y), math.NormalizeAngle(want.p - have.p)
	local note = { Kind = kind, Yaw = math.Round(yaw, 1), Pitch = math.Round(pitch, 1), D = math.Round(dist), State = gun.State, Barrel = math.Round(math.NormalizeAngle(have.p), 1), Turret = IsValid(unit.Gun1:GetParent()) and unit.Gun1:GetParent():GetClass() or nil }
	if math.abs(yaw) > 3 then return "off_bearing", note end
	if math.abs(pitch) > 2 then return pitch > 0 and "off_elevation_low" or "off_elevation_high", note end
	if gun.State ~= "Loaded" then return "not_loaded", note end
	if math.abs(yaw) > 0.3 or math.abs(pitch) > 0.3 then return "nearly_laid", note end
	return "firing", note
end

concommand.Add("tw_live_aim", function(ply, _, args)
	if IsValid(ply) and not ply:IsListenServerHost() then return end
	local out = { Counts = {}, Still = {}, Samples = {}, Units = {} }
	local last, deadline = {}, CurTime() + math.Clamp(tonumber(args[1]) or 120, 10, 900)
	timer.Create("TW_Aim", 2, 0, function()
		local now = CurTime()
		for _, unit in ipairs(TW.Units.All()) do
			if unit.Alive and unit.Activated and unit.Pos and unit.T then
				local why, note = Reason(unit, now)
				local still = last[unit.Id] and last[unit.Id]:DistToSqr(unit.Pos) < 40 * 40 or false
				last[unit.Id] = Vector(unit.Pos.x, unit.Pos.y, unit.Pos.z)
				out.Counts[why] = (out.Counts[why] or 0) + 1
				if still then out.Still[why] = (out.Still[why] or 0) + 1 end
				local rec = out.Units[tostring(unit.Id)] or { Name = unit.Entry.Name, Why = {} }
				out.Units[tostring(unit.Id)] = rec
				rec.Why[why] = (rec.Why[why] or 0) + 1
				if still and why ~= "firing" and why ~= "no_enemy_in_range" and #out.Samples < 300 then
					out.Samples[#out.Samples + 1] = { Id = unit.Id, Why = why, Note = note, P = Round(unit.Pos), State = unit.Why, Order = unit.Order and unit.Order.Type, Hold = unit.InHold or nil }
				end
			end
		end
		out.Engaged = TW.Units.Engaged
		if TW.Matchup then
			out.Matchups = {}
			for _, unit in ipairs(TW.Units.All()) do
				if unit.Alive and unit.Activated and unit.Pos then
					local foe = unit.Target and unit.Target.Unit
					out.Matchups[#out.Matchups + 1] = { Id = unit.Id, Name = unit.Entry.Name, Pen = TW.Matchup.Pen(unit, now),
						Front = TW.Matchup.Armour(unit, "front"), Side = TW.Matchup.Armour(unit, "side"), Rear = TW.Matchup.Armour(unit, "rear"),
						Vs = foe and foe.Alive and foe.Id or nil, Verdict = foe and foe.Alive and TW.Matchup.Verdict(unit, foe, now) or nil,
						Move = unit.Order and unit.Order.Engage }
				end
			end
		end
		file.CreateDir("tw_live")
		file.Write("tw_live/aim.json", util.TableToJSON(out, true))
		if now > deadline then timer.Remove("TW_Aim") end
	end)
end, nil, "Dev: count why war vehicles are not firing.")

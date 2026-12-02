-- The infantry anti-tank warhead (Inf.ATWarheadOf) is chosen by Inf.PenScore: tw_at_pen is the least penetration
-- wanted (owner: "400mm chem"), so any round reaching it beats any short of it, then the nearest. Picking the nearest
-- alone took a 382 mm SPG-9 round for a 400 mm target (live, twacf).
return function(check)
	local score = TW.Infantry and TW.Infantry.PenScore
	check(score ~= nil, "pen score: the warhead picker's score is loaded")
	if not score then return end
	local best, bestScore
	for _, pen in ipairs({ 382, 455, 610, 300 }) do
		if not bestScore or score(pen, 400) < bestScore then best, bestScore = pen, score(pen, 400) end
	end
	check(best == 455, "pen score: of 382, 455, 610 and 300 mm the 455 mm round serves a 400 mm target (picked " .. tostring(best) .. ")")
	check(score(400, 400) == 0 and score(390, 400) > score(900, 400), "pen score: exactly on target is best, and any short round is worse than any long one")
	check(score(350, 400) > score(380, 400), "pen score: with none reaching the target, the nearest short round wins")
end

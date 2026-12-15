-- no rubber-banding. A side well behind earns what any side earns, and no timer moves anyone's skill.
return function(check)
	check(TW.NetCheck.Comeback == nil and TW.NetCheck.AdaptDifficulty == nil, "comeback: the comeback and automatic difficulty are gone")
	local behind = { TWState = { Comeback = 1.75 }, GetIncomeMult = function() return 1 end, GetDifficulty = function() return 1 end }
	local plain = { TWState = {}, GetIncomeMult = function() return 1 end, GetDifficulty = function() return 4 end }
	check(TW.BaseIncome(behind) == TW.BaseIncome(plain), "comeback: income is the same for the side behind and the side ahead")
end

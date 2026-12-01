-- Infection (sv_infection.lua): what a death leads to. Men a zombie kills rise (Combine as zombines); zombies may let a headcrab go.
return function(check, root)
	local saved = { hook = hook, Ifx = TW.Infection }
	hook = { Add = function() end }
	TW.Infection = nil
	dofile(root .. "lua/tw/sv_infection.lua")
	local outcome = TW.Infection.Outcome
	local what, arch = outcome(nil, "rebels", "zombie", 0.9)
	check(what == "rise" and arch == "zombie", "infection: a rebel a zombie kills rises as a zombie")
	what, arch = outcome(nil, "combine", "fastzombie", 0.9)
	check(what == "rise" and arch == "zombine", "infection: a Combine soldier rises as a zombine")
	check(outcome(nil, "rebels", "antlion", 0.0) == nil and outcome(nil, "rebels", nil, 0.0) == nil, "infection: antlions and gunmen do not turn their victims")
	what, arch = outcome("zombie", "zombies", nil, 0.1)
	check(what == "crab" and arch == "headcrab", "infection: a dead zombie can let its headcrab go")
	check(outcome("zombie", "zombies", nil, 0.9) == nil and outcome("headcrab", "zombies", nil, 0.0) == nil and outcome("antlion", "antlions", nil, 0.0) == nil,
		"infection: no headcrab past the chance, from a headcrab or from an antlion")
	hook, TW.Infection = saved.hook, saved.Ifx
end

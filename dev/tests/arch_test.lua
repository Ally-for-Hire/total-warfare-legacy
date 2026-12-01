-- Creature archetypes (sh_arch.lua): data is complete, and every creature kind names archetypes that exist.
return function(check, root)
	local saved = { Arch = TW.Arch, Vector = Vector }
	Vector = Vector or function(x, y, z) return { x = x, y = y, z = z } end
	TW.Arch = nil
	dofile(root .. "lua/tw/sh_arch.lua")
	local arch = TW.Arch
	local names = arch.Names()
	check(#names >= 6, "arch: the zombie and antlion families are defined (" .. #names .. ")")
	local allOk, why = true, ""
	for _, name in ipairs(names) do
		local ok, reason = arch.Check(arch.Get(name))
		if not ok then allOk, why = false, name .. ": " .. tostring(reason) end
	end
	check(allOk, "arch: every archetype is complete (" .. why .. ")")
	check(arch.Check({ Models = { "m" }, Health = 10 }) == false and arch.Get("nope") == nil and arch.Get(nil) == nil, "arch: an incomplete or unknown archetype is refused")
	check(arch.Get("antlion").Burrow and arch.Get("antlion").Burrow.Min > arch.Get("antlion").Range and arch.Get("antlionguard").Burrow == nil, "arch: antlions burrow to far enemies (beyond their reach); guards do not")
	check(arch.Get("fastzombie").Run > arch.Get("zombie").Run * 2 and arch.Get("antlionguard").Health > arch.Get("antlion").Health * 5, "arch: a fast zombie outruns a zombie and a guard outlasts an antlion")

	local inf = TW.Infantry
	if inf then
		local allKnown = true
		for _, kind in pairs({ "zombies", "antlions" }) do
			local def = inf.Kinds[kind]
			if not (def and def.Swarm) then allKnown = false else
				for _, variant in ipairs(def.Weapons) do if not arch.Get(variant) then allKnown = false end end
			end
		end
		check(allKnown, "arch: the zombie and antlion kinds are swarm kinds made only of defined archetypes")
	end
	TW.Arch, Vector = saved.Arch, saved.Vector
end

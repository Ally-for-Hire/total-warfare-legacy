-- One list of infantry kinds (review P2-2, owner STATE 156): PB.InfantryKinds in sh_config.lua names each kind and its
-- menu label; the server's spawn data (Inf.Kinds) and order follow it, and the menu builds its choices from it (it kept
-- its own copy, with a hand-numbered index, that a new kind would silently miss).
return function(check, root)
	local list, inf = PB.InfantryKinds, PB.Infantry
	check(type(list) == "table" and #list >= 3, "kinds: PB.InfantryKinds lists the infantry kinds")
	if type(list) ~= "table" then return end
	local ok, order = true, {}
	for i, k in ipairs(list) do
		if not (k.Id and k.Label and inf.Kinds[k.Id]) then ok = false end
		order[i] = k.Id
	end
	check(ok, "kinds: every listed kind has a label and spawn data (Inf.Kinds)")
	check(table.concat(inf.KindOrder, " ") == table.concat(order, " "), "kinds: the server's kind order is the list's")
	local menu = io.open(root .. "lua/pb/cl_menu.lua"):read("*a")
	check(not menu:find('"combine"', 1, true) and menu:find("PB.InfantryKinds", 1, true), "kinds: the menu builds its infantry choices from the list")
end

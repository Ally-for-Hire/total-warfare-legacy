-- The menu's whole source: every cl_menu*.lua file the loader (lua/autorun/tw_total_warfare.lua) sends to clients, in
-- its order, joined. Tests that look for a control or a label read this, so moving code between menu areas does not
-- break them.
return function(root)
	local loader = io.open(root .. "lua/autorun/tw_total_warfare.lua", "rb")
	local list = loader:read("*a")
	loader:close()
	local parts = {}
	for name in list:gmatch('Client%("(cl_menu[%w_]*%.lua)"%)') do
		local fh = io.open(root .. "lua/tw/" .. name, "rb")
		parts[#parts + 1] = fh:read("*a")
		fh:close()
	end
	return table.concat(parts, "\n")
end

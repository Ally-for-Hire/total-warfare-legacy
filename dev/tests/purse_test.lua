-- The purse book (BUILD_PLAN "Count the pieces"): every point a base gains or loses is booked to the file that moved it.
return function(check, root)
	local q = TW.Quota
	local notify
	local base = { P = 0, NetworkVarNotify = function(_, _, f) notify = f end }
	function base:SetPoints(v) local old = self.P self.P = v if notify then notify(self, "Points", old, v) end end
	if q.Watch then q.Watch(base) end
	local function from(name, v)
		load("local base, v = ... base:SetPoints(v)", "@addons/total_warfare/lua/tw/" .. name .. ".lua")(base, v)
	end
	from("sv_intel", 100)
	from("sv_commander", 30)
	from("sv_intel", 45)
	local book = base.TWPurse or {}
	check(book.sv_intel == 115 and book.sv_commander == -70, "purse: each gain and spend is booked to the file that made it")
	local sum = 0
	for _, n in pairs(book) do sum = sum + n end
	check(sum == base.P, "purse: the book adds up to what is in the bank")
	local function read(path) local f = io.open(root .. path, "r") local s = f:read("*a") f:close() return s end
	local init = read("lua/entities/tw_base/init.lua")
	local watch, first = init:find("TW.Quota.Watch(self)", 1, true), init:find("self:SetPoints(", 1, true)
	check(watch ~= nil and watch < first, "purse: a base is booked from its first point")
	check(read("lua/tw/sv_debug_cmd.lua"):find("TWPurse", 1, true) ~= nil, "purse: tw_debug_base shows the book")
end

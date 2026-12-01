-- One way to ask for a vehicle route. The "lane" tool routes on TW's vehicle lanes (sv_vnav.lua) once they are built,
-- every other tool on the nav graph (sv_nav.lua); the lanes fall back to the graph on their own. Each planner only
-- dedupes its own queue and cannot recall a search already running, so a requester's older answer from either planner
-- could land after a newer one: only the latest request's answer is delivered.

TW.Route = TW.Route or {}
local Route = TW.Route

--- Asynchronously finds a path for Requester (any table) with tool Key ("lane", "std", "wide", "alt"); same Callback(path,
--- why) and Opts as TW.Nav.Request. A newer request from the same requester replaces this one.
function Route.Request(requester, key, from, to, avoid, callback, opts)
	local token = (requester.TW_RouteTok or 0) + 1
	requester.TW_RouteTok = token
	local vnav = TW.VNav
	local planner = key == "lane" and vnav and vnav.Ready and TW.CV.VNav:GetBool() and vnav.Request or TW.Nav.Request -- tw_vnav 0: at once
	planner(requester, from, to, avoid, function(path, why)
		if requester.TW_RouteTok == token then callback(path, why) end
	end, opts)
end

--- Drops whatever Requester last asked for (its answer is no longer delivered).
function Route.Cancel(requester) requester.TW_RouteTok = (requester.TW_RouteTok or 0) + 1 end

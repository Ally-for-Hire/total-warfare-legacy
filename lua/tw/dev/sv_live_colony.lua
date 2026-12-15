-- Live probe "colony" (dev/docs/LIVE.md): films the colony's buildings on the first human's client, so the client
-- layer (lua/entities/tw_structure.lua, dev/docs/CLIENT.md) is judged from screenshots, and lists what the server holds.
local Live = TW.Live
if not (Live and Live.Probes and Live.Film) then return end

local STEP = 2 -- seconds between shots: the view settles and the capture is written
local CLOSE, OVER = Vector(-420, -420, 260), Vector(-900, -900, 900) -- eye offsets: one building, a whole settlement

--- tw_live_report colony [over|all|<n>]: "over" (default) films each settlement from above, "all" every building in
--- turn, a number that building. Shots: data/tw_shots/colony_*.jpg; the list: data/tw_live/colony.json.
Live.Probes.colony = function(_, args)
	if args[2] == "reset" then -- every settlement and its buildings gone, as when its base goes: the next tick founds again
		local colony = TW.Colony
		for i = #colony.All, 1, -1 do
			local s = colony.All[i]
			for _, st in ipairs(s.Works) do if IsValid(colony.Ents[st]) then colony.Ents[st]:Remove() end end
			if s.Build and IsValid(colony.Ents[s.Build]) then colony.Ents[s.Build]:Remove() end
			colony.Remove(s)
		end
		MsgN("[TW-live] colony reset: every settlement will be founded again")
		return
	end
	local list = ents.FindByClass("tw_structure")
	table.sort(list, function(a, b) return a:EntIndex() < b:EntIndex() end)
	local rows, shots = {}, {}
	for i, ent in ipairs(list) do
		local st, pos = ent:GetStructure(), ent:GetPos()
		rows[i] = { Index = i, Ent = ent:EntIndex(), Kind = st and st.Kind, Stage = st and TW.Structure.StageName(st),
			Pos = { math.floor(pos.x), math.floor(pos.y), math.floor(pos.z) }, Solid = ent:GetSolid() ~= SOLID_NONE,
			Seed = st and st.Seed, Tier = st and TW.Kits.TierOf and TW.Kits.TierOf(st.Seed), Style = st and st.Style,
			Pieces = st and #st.Pieces, Gen = st and TW.Kits.Generate and (TW.Kits.Generate(st.Style, st.Kind, st.Seed) or {Parts = {}}).Parts and #(TW.Kits.Generate(st.Style, st.Kind, st.Seed) or {Parts = {}}).Parts }
	end
	local what = args[2] or "over"
	-- The close eye: CLOSE turned round the building in 8 steps, the first with open air for most of the way (city
	-- streets put the fixed offset inside a block); else CLOSE, which Live.Film pulls in out of the solid.
	local function Close(i)
		local at = list[i]:GetPos() + Vector(0, 0, 80)
		local eye = at + CLOSE
		for k = 0, 7 do
			local off = Vector(CLOSE.x, CLOSE.y, CLOSE.z)
			off:Rotate(Angle(0, k * 45, 0))
			local tr = util.TraceHull({ start = at, endpos = at + off, mins = Vector(-16, -16, -64), maxs = Vector(16, 16, 8), mask = MASK_PLAYERSOLID_BRUSHONLY })
			if not tr.StartSolid and tr.Fraction > 0.8 then eye = at + off break end
		end
		shots[#shots + 1] = { at, eye, "colony_" .. i }
	end
	if what == "all" then
		for i in ipairs(list) do Close(i) end
	elseif tonumber(what) and list[tonumber(what)] then
		Close(tonumber(what))
	else
		for k, s in ipairs(TW.Colony and TW.Colony.All or {}) do
			local at = Vector(s.X, s.Y, s.Z)
			shots[#shots + 1] = { at, at + OVER, "colony_over_" .. k }
		end
	end
	file.CreateDir("tw_live")
	local settlements = {} -- why each settlement's last placement went as it did (refusals by reason)
	for _, s in ipairs(TW.Colony.All) do settlements[#settlements + 1] = { Id = s.Id, Why = s.Why, Tried = s.Tried } end
	file.Write("tw_live/colony.json", util.TableToJSON({ Buildings = rows, Settlements = settlements, Shots = #shots }, true))
	for k, shot in ipairs(shots) do
		timer.Simple((k - 1) * STEP, function() Live.Film(shot[1], shot[2], shot[3]) end)
	end
	MsgN("[TW-live] colony: " .. #rows .. " buildings, " .. #shots .. " shots to data/tw_shots")
end

--- tw_live_report colonyinfo: what each settlement is doing and why it waits, with nothing filmed (tw_live/colonyinfo.json).
Live.Probes.colonyinfo = function()
	local c, ways, rows = TW.Colony, TW.Ways, {}
	for _, s in ipairs(c.All) do
		local kinds = {}
		for _, st in ipairs(s.Works) do kinds[#kinds + 1] = st.Kind end
		rows[#rows + 1] = { Side = IsValid(s.Side) and s.Side:GetFactionName() or "gone", Why = s.Why, Works = kinds,
			Build = s.Build and s.Build.Kind, Tier = s.Tier, People = s.People, Beds = s.Beds,
			Wait = s.NextPlace and math.floor(s.NextPlace - CurTime()), Job = TW.JobRunning and TW.JobRunning("colony_place_" .. s.Id) }
	end
	file.Write("tw_live/colonyinfo.json", util.TableToJSON({ Why = c.Why, WaysReady = ways and ways.Ready or false,
		WaysOn = TW.CV.Ways and TW.CV.Ways:GetBool(), Bases = #TW.ActiveBases(), Map = game.GetMap(), Settlements = rows }, true))
end

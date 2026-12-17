-- Works (dev/docs/REDESIGN.md section 2, phase 3): everything a side builds in the world, in one registry. A work is a
-- forward post (sv_expand.lua), a piece of cover or a mine (sv_fort.lua), a nest (sv_emplace.lua) or a structure
-- (tw_structure). The registry owns the TW_Fort flag the war map draws by (cl_warmap.lua), fires TW_WorkBuilt(work) and
-- TW_WorkLost(work, why), and is the one way a blast wrecks works: each kind's builder says how (Works.Kind). The
-- builders keep their own lists and timers; the registry has no timer.
TW = TW or {}
local W = TW.Works or {}
TW.Works = W
W.KINDS = { post = true, cover = true, mine = true, nest = true, structure = true }
-- Drawn on the war map. A mine stays hidden; a post's cache is the post itself, placed by the expansion, not a fort piece.
W.FLAGGED = { cover = true, nest = true, structure = true }
W.MAX = 2048 -- no war holds this many works: past it the registry refuses rather than grows
W.List = W.List or {}   -- live works, oldest first: { Kind, Ent, Site, Owner, Parts, Built }
W.ByEnt = W.ByEnt or {} -- [entity] = its work
W.Kinds = W.Kinds or {} -- [kind] = { Radius, Wreck = function(work, from) }, from the kind's builder

local function Flag(ent, on) if IsValid(ent) and ent.SetNW2Bool then ent:SetNW2Bool("TW_Fort", on) end end

--- Kind's builder says how a blast takes one down (Def.Wreck(work, from)) and how far a blast reaches it (Def.Radius).
--- A kind with no Wreck is never lost to a blast.
function W.Kind(kind, def)
	if W.KINDS[kind] and type(def) == "table" then W.Kinds[kind] = def end
end

--- Takes Work (or the work of an entity) off the registry; its flag goes at once. Why: "wrecked" (a blast), "taken"
--- (an enemy overran it), "retired" (its builder took it down), "gone" (the entity vanished). Returns the work, or nil
--- when it was not registered.
function W.Lose(what, why)
	local work = W.ByEnt[what] or what
	if type(work) ~= "table" or work.Ent == nil or W.ByEnt[work.Ent] ~= work then return nil end
	W.ByEnt[work.Ent] = nil
	for i = #W.List, 1, -1 do if W.List[i] == work then table.remove(W.List, i) break end end
	Flag(work.Ent, false)
	for _, part in ipairs(work.Parts or {}) do Flag(part, false) end
	if hook and hook.Run then hook.Run("TW_WorkLost", work, why or "retired") end
	return work
end

--- Drops the works whose entity has gone, each lost as "gone".
function W.Prune()
	for i = #W.List, 1, -1 do
		local work = W.List[i]
		if work and not IsValid(work.Ent) then W.Lose(work, "gone") end
	end
end

--- Registers Ent as a work of Kind at Site for Owner (a base); Parts are more entities that share its flag (a nest's
--- mount). Returns the work (the same one when Ent is already registered), or nil when the kind is unknown, the entity
--- gone or the registry full.
function W.Add(kind, ent, site, owner, parts)
	if not W.KINDS[kind] or not IsValid(ent) then return nil end
	if W.ByEnt[ent] then return W.ByEnt[ent] end
	if #W.List >= W.MAX then W.Prune() end
	if #W.List >= W.MAX then return nil end
	local work = { Kind = kind, Ent = ent, Site = site, Owner = owner, Parts = type(parts) == "table" and parts or nil, Built = CurTime and CurTime() or 0 }
	W.List[#W.List + 1] = work
	W.ByEnt[ent] = work
	if W.FLAGGED[kind] then
		Flag(ent, true)
		for _, part in ipairs(work.Parts or {}) do Flag(part, true) end
	end
	if hook and hook.Run then hook.Run("TW_WorkBuilt", work) end
	return work
end

--- The works within Radius of Pos (of Kind only, when given), oldest first.
function W.Near(pos, radius, kind)
	local out, radiusSqr = {}, radius * radius
	for _, work in ipairs(W.List) do
		local ent = work.Ent
		if (not kind or work.Kind == kind) and IsValid(ent) and ent:GetPos():DistToSqr(pos) < radiusSqr then out[#out + 1] = work end
	end
	return out
end

--- A blast at Pos: every work whose kind can be wrecked, within Radius (else that kind's own Radius), is lost as
--- "wrecked" and then taken down by its builder. Returns how many.
function W.Wreck(pos, radius)
	local hit = {}
	for _, work in ipairs(W.List) do
		local def = W.Kinds[work.Kind]
		local reach = def and def.Wreck and (radius or def.Radius)
		if reach and IsValid(work.Ent) and work.Ent:GetPos():DistToSqr(pos) < reach * reach then hit[#hit + 1] = work end
	end
	for _, work in ipairs(hit) do
		W.Lose(work, "wrecked")
		W.Kinds[work.Kind].Wreck(work, pos)
	end
	return #hit
end

if hook and hook.Add then
	hook.Add("EntityRemoved", "TW_Works", function(ent) if W.ByEnt[ent] then W.Lose(ent, "gone") end end)
end

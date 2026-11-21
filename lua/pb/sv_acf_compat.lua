-- ACF compatibility helpers: read controller links in either ACF-3 format and walk link collections.
PB = PB or {}
-- ACF link fields, both formats: ACF-3 dev keeps an entity's links in ACF_LiveData (LINKED_ENTITY_FIELD /
-- LINKED_ENTITY_ARRAY_FIELD: a value, or an array of entities); master kept them on the entity table (a value, or a set
-- { [entity] = true }). PB reads every controller link through these two.
function PB.ACFLink(t, name)
	if not t then return nil end
	local l = t.ACF_LiveData
	local v = l and l[name]
	if v ~= nil then return v end
	return t[name]
end

--- Calls Fn(entity) for every valid entity in a link collection of either format.
function PB.ACFEach(t, name, fn)
	local v = PB.ACFLink(t, name)
	if type(v) ~= "table" then return end
	for k, x in pairs(v) do
		local e = (type(k) ~= "number" and IsValid(k)) and k or (IsValid(x) and x) or nil
		if e then fn(e) end
	end
end

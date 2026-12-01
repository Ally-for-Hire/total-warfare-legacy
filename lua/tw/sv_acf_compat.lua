-- ACF compatibility helpers: read controller links in either ACF-3 format and walk link collections.
TW = TW or {}
-- ACF link fields, both formats: ACF-3 dev keeps an entity's links in ACF_LiveData (LINKED_ENTITY_FIELD /
-- LINKED_ENTITY_ARRAY_FIELD: a value, or an array of entities); master kept them on the entity table (a value, or a set
-- { [entity] = true }). TW reads every controller link through these two.
function TW.ACFLink(ent, name)
	if not ent then return nil end
	local live = ent.ACF_LiveData
	local value = live and live[name]
	if value ~= nil then return value end
	return ent[name]
end

--- Calls Fn(entity) for every valid entity in a link collection of either format.
function TW.ACFEach(ent, name, callback)
	local links = TW.ACFLink(ent, name)
	if type(links) ~= "table" then return end
	for key, val in pairs(links) do
		local target = (type(key) ~= "number" and IsValid(key)) and key or (IsValid(val) and val) or nil
		if target then callback(target) end
	end
end

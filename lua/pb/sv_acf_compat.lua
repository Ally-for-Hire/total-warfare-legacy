-- ACF compatibility helpers: read controller links in either ACF-3 format and walk link collections.
PB = PB or {}
-- ACF link fields, both formats: ACF-3 dev keeps an entity's links in ACF_LiveData (LINKED_ENTITY_FIELD /
-- LINKED_ENTITY_ARRAY_FIELD: a value, or an array of entities); master kept them on the entity table (a value, or a set
-- { [entity] = true }). PB reads every controller link through these two.
function PB.ACFLink(T, Name)
	if not T then return nil end
	local L = T.ACF_LiveData
	local V = L and L[Name]
	if V ~= nil then return V end
	return T[Name]
end

--- Calls Fn(entity) for every valid entity in a link collection of either format.
function PB.ACFEach(T, Name, Fn)
	local V = PB.ACFLink(T, Name)
	if type(V) ~= "table" then return end
	for K, X in pairs(V) do
		local E = (type(K) ~= "number" and IsValid(K)) and K or (IsValid(X) and X) or nil
		if E then Fn(E) end
	end
end

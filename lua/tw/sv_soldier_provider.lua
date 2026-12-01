-- The soldier provider: our own infantry engine (tw_soldier, sv_infantry*.lua) registered with the provider registry
-- (sv_providers.lua). Entries are the infantry kinds; Catalog lists them for the faction builder and the menu.
TW = TW or {}

local function Kinds() return TW.Infantry and TW.Infantry.Kinds or {} end

TW.Providers.Register("soldier", {
	Available = function() return TW.Infantry ~= nil end,
	--- Whether an entry (an infantry kind id) exists.
	Has = function(entry) return Kinds()[entry] ~= nil end,
	--- What this provider can field: { Id, Label, Roles }.
	Catalog = function()
		local out = {}
		for _, kind in ipairs(TW.InfantryKinds or {}) do
			if Kinds()[kind.Id] then out[#out + 1] = { Id = kind.Id, Label = kind.Label, Roles = { "line", "heavy" } } end
		end
		return out
	end,
})

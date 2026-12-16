-- A soldier asked to play an activity its model lacks stands in the model's reference pose (a T-pose in game). Every
-- model TW fields, with every weapon pose set, must get a real sequence for every animation the soldier picks.
local MODELS = { "models/combine_soldier.mdl", "models/combine_super_soldier.mdl", "models/combine_soldier_prisonguard.mdl",
	"models/police.mdl", "models/humans/group03/male_07.mdl", "models/humans/group03/female_02.mdl", "models/humans/group03m/male_01.mdl" }
for _, name in ipairs({ "leet", "guerilla", "phoenix", "arctic", "urban", "gasmask", "riot", "swat", "dod_german" }) do
	MODELS[#MODELS + 1] = "models/player/" .. name .. ".mdl"
end

local function Broken(prop, label, set, bad)
	for key, act in pairs(set) do
		local seq = prop:SelectWeightedSequence(act)
		local name = seq >= 0 and string.lower(prop:GetSequenceName(seq)) or "none"
		if seq < 0 or name == "reference" or name == "ragdoll" then bad[#bad + 1] = label .. " " .. key .. " (" .. name .. ")" end
	end
end

local function Fake(prop, fields)
	fields.SelectWeightedSequence = function(_, act) return prop:SelectWeightedSequence(act) end
	return fields
end

return {
	groupName = "TW: Soldier animations",

	cases = {
		{
			name = "No model and weapon pose set picks an animation the model does not have",
			func = function()
				local pick = scripted_ents.GetStored("tw_soldier").t.PickAnims
				local prop = ents.Create("prop_dynamic")
				prop:SetModel(MODELS[1])
				prop:Spawn()
				local bad = {}
				for _, model in ipairs(MODELS) do
					if util.IsValidModel(model) then
						prop:SetModel(model)
						for _, kind in ipairs({ "rifle", "pistol", "rpg", "shotgun", "ar2" }) do
							Broken(prop, model .. " " .. kind, pick(Fake(prop, { Wep = { Act = kind } })), bad)
						end
					end
				end
				for name, def in pairs(TW.Arch.ByName) do
					for _, model in ipairs(def.Models) do
						if util.IsValidModel(model) then
							prop:SetModel(model)
							Broken(prop, model .. " " .. name, pick(Fake(prop, { Arch = def })), bad)
						end
					end
				end
				prop:Remove()
				expect(table.concat(bad, "; ")).to.equal("")
			end,
		},
	},
}

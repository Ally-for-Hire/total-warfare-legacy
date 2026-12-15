-- `tw_live_report vdress`: dresses one generated IFV as Foundry.Dupe would (nothing spawned) and says what came out or
-- why not. -> data/tw_live/vdress.json
local out = { HasDress = TW.Dress ~= nil, HasWear = TW.Dress and TW.Dress.Wear ~= nil, HasForm = TW.Dress and TW.Dress.Form ~= nil,
	HasKit = TW.Kit ~= nil, HasDressV1 = TW.Foundry.DressV1 ~= nil }
local recipe = { Class = "ifv", Seed = 671318, Tier = 2, Livery = "woodland" }
local ok, err = pcall(function()
	local design = TW.Foundry.Design(recipe)
	local shape = TW.Style.Shape(design, recipe.Tier)
	local looks, why = TW.Foundry.DressV1(recipe, design, shape, TW.Plates.Mesh(shape))
	out.Dressed, out.Why = looks ~= nil, not looks and tostring(why) or nil
end)
out.Error = not ok and tostring(err) or nil
file.Write("tw_live/vdress.json", util.TableToJSON(out, true))
MsgN("[TW-live] vdress written")

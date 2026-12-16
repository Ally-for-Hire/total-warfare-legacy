-- Vehicle guns and the hits on vehicles, for the battle cam's war reporter (sv_battlecam_action.lua). Reads only:
-- both hooks return nothing, so ACF fires and damages exactly as before. Without ACF they are never called.
local Cam = TW.Cam

hook.Add("ACF_PreFireWeapon", "TW_BattleCamAction", function(gun)
	if not next(Cam.Watchers) then return end
	local base = Cam.BaseOf(gun)
	if base then Cam.Note("Shot", gun:GetPos(), base) end
end)
hook.Add("ACF_OnDamageEntity", "TW_BattleCamAction", function(ent)
	if not next(Cam.Watchers) then return end
	local base = Cam.BaseOf(ent)
	if base then Cam.Note("Hit", ent:GetPos(), base) end
end)

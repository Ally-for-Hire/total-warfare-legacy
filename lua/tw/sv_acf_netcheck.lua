-- The ACF provider's part of the problem list (sv_netcheck.lua): what to tell an admin when ACF-3, its All-In-One
-- controller, the vehicle library or the weapon pack is missing or the wrong version, the controller methods TW drives
-- vehicles with, the error sentences ACF vehicles produce, and the facts the list reads. Loaded after sv_netcheck.lua.
TW = TW or {}
local NC = TW.NetCheck
local P = TW.Providers.ByName.acf

local SWEP_LINK = "https://github.com/ACF-Team/ACF-3-SWEPs"
local ACF_LINK = "https://github.com/ACF-Team/ACF-3"

--- The methods of ACF-3's All-In-One controller (acf_controller) that TW drives every vehicle with. NC.ControllerLacks
--- names the first one a controller's entity table does not have, or nil (also for no table: no controller at all is
--- another problem row). An ACF-3 of another version would otherwise fail on every vehicle, every tick. Not listed:
--- CONTROLLER_OPTIONAL, which a vehicle fights without (Unit:AIO backs off a call that fails).
NC.CONTROLLER_METHODS = { "ProcessDrivetrain", "ProcessDrivetrainLowFreq", "ProcessTurrets", "RegroupWeapons", "LaseTarget", "AnalyzeCams" }
NC.CONTROLLER_OPTIONAL = { ProcessGuidance = true }
function NC.ControllerLacks(controller)
	if type(controller) ~= "table" then return nil end
	for _, name in ipairs(NC.CONTROLLER_METHODS) do
		if type(controller[name]) ~= "function" then return name end
	end
end

table.insert(NC.ADDON_OF, { "^acf_", "ACF-3" })
NC.ERROR_TEXT[#NC.ERROR_TEXT + 1] = { "no acf all-in-one controller", "That dupe has no ACF All-In-One controller, so TW cannot drive it. Pick a dupe that has one." }
NC.ERROR_TEXT[#NC.ERROR_TEXT + 1] = { "no controller", "A vehicle was built but has no ACF All-In-One controller, so TW cannot drive it." }

--- The problems ACF's absence or age causes. Facts as War.Facts gathers them (sv_problems.lua).
function P.Problems(facts)
	local out = {}
	local function addProblem(row) out[#out + 1] = row end
	if not facts.HasVehicleMod then
		addProblem({ Id = "no_vehicle_mod", Sev = 3, Text = "ACF-3 is not installed on this server. TW needs it for every vehicle and gun.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	end
	if facts.HasVehicleMod and facts.HasController == false then
		addProblem({ Id = "old_vehicle_mod", Sev = 3, Text = "This ACF-3 has no All-In-One controller, so TW's vehicles cannot drive. Update ACF-3 to the current version and change the map.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	elseif facts.HasVehicleMod and facts.ControllerLacks then
		addProblem({ Id = "old_vehicle_mod", Sev = 3, Text = "This ACF-3's All-In-One controller is not the version TW drives vehicles with (it has no " .. (NC.Str(facts.ControllerLacks, 40) or "?")
			.. "). Update ACF-3 to the current version and change the map.", Link = ACF_LINK, LinkLabel = "Copy ACF-3 link" })
	end
	if facts.HasVehicleMod and (facts.LibraryEnabled or 0) == 0 then
		addProblem({ Id = "no_vehicles", Sev = 3, Text = "No vehicles are available to build. ACF's bundled vehicles were not found or are all switched off.", Fix = "veh_reseed", FixLabel = "Reload ACF's vehicles", Admin = true })
	end
	if facts.InfantryOn and facts.HasVehicleMod and not facts.HasSweps and not facts.SwepsUnused then -- NextBots never use it
		addProblem({ Id = "no_sweps", Sev = 1, Text = "The ACF weapon pack is not installed, so infantry use the built-in HL2 RPG fallback. Rockets still hurt armour; the pack gives them proper ACF launchers.",
			Link = SWEP_LINK, LinkLabel = "Copy SWEP pack link" })
	end
	return out
end

--- What is installed: ACF, its controller, the weapon pack.
function P.Facts(facts)
	local controller = scripted_ents and scripted_ents.GetStored("acf_controller")
	local infantry = TW.Infantry
	facts.HasVehicleMod = ACF ~= nil
	facts.HasController = controller ~= nil
	facts.ControllerLacks = controller and NC.ControllerLacks(controller.t) or nil
	facts.HasSweps = infantry and infantry.HasSweps and infantry.HasSweps() or false
	facts.SwepsUnused = infantry and infantry.UseBots and infantry.UseBots() or false
end

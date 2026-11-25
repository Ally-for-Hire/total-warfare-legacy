-- PB settings as the engine sees them: every Var in sh_config.lua is a registered pb_* convar whose default lies in its
-- own bounds. A live Lua reload can leave a new setting in PB.CV that the engine does not know yet ("Unknown command"
-- until a map load); a fresh server load must never.
return {
	groupName = "PB: Settings",

	cases = {
		{
			name = "Every PB setting is a registered pb_ convar",
			func = function()
				local count = 0
				for key, convar in pairs(PB.Convars) do
					count = count + 1
					local found = GetConVar("pb_" .. key) -- may be a different userdata than CreateConVar's: compare names
					expect(found).to.exist()
					expect(found:GetName()).to.equal(convar:GetName())
				end
				expect(count).to.beGreaterThan(20)
			end,
		},
		{
			name = "Every default lies within the setting's bounds",
			func = function()
				for _, convar in pairs(PB.Convars) do
					local defaultValue = tonumber(convar:GetDefault())
					local minValue, maxValue = convar:GetMin(), convar:GetMax()
					if defaultValue == nil then -- a text setting: it must not carry numeric bounds either
						expect(minValue).to.beNil()
						expect(maxValue).to.beNil()
					else
						if minValue then expect(defaultValue).to.beGreaterThan(minValue - 1e-9) end
						if maxValue then expect(defaultValue).to.beLessThan(maxValue + 1e-9) end
					end
				end
			end,
		},
		{
			name = "Faked drive is off by default and readable through FakeDrive.Enabled",
			func = function()
				local convar = GetConVar("pb_fake_drive")
				expect(convar).to.exist()
				expect(convar:GetDefault()).to.equal("0")
				expect(PB.FakeDrive.Enabled()).to.equal(convar:GetBool())
				expect(GetConVar("pb_fake_drive_unseen"):GetDefault()).to.equal("0") -- background shortcuts are opt-in
				expect(GetConVar("pb_soldier_fake_walk"):GetDefault()).to.equal("0")
				expect(GetConVar("pb_render_trim"):GetDefault()).to.equal("0") -- visual perf hooks are opt-in
				expect(GetConVar("pb_detail_lod"):GetDefault()).to.equal("0")
			end,
		},
	},
}

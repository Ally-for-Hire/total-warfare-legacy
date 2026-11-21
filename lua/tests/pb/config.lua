-- PB settings as the engine sees them: every Var in sh_config.lua is a registered pb_* convar whose default lies in its
-- own bounds. A live Lua reload can leave a new setting in PB.CV that the engine does not know yet ("Unknown command"
-- until a map load); a fresh server load must never.
return {
	groupName = "PB: Settings",

	cases = {
		{
			name = "Every PB setting is a registered pb_ convar",
			func = function()
				local n = 0
				for key, cv in pairs(PB.Convars) do
					n = n + 1
					local found = GetConVar("pb_" .. key) -- may be a different userdata than CreateConVar's: compare names
					expect(found).to.exist()
					expect(found:GetName()).to.equal(cv:GetName())
				end
				expect(n).to.beGreaterThan(20)
			end,
		},
		{
			name = "Every default lies within the setting's bounds",
			func = function()
				for _, cv in pairs(PB.Convars) do
					local default = tonumber(cv:GetDefault())
					local lo, hi = cv:GetMin(), cv:GetMax()
					if default == nil then -- a text setting: it must not carry numeric bounds either
						expect(lo).to.beNil()
						expect(hi).to.beNil()
					else
						if lo then expect(default).to.beGreaterThan(lo - 1e-9) end
						if hi then expect(default).to.beLessThan(hi + 1e-9) end
					end
				end
			end,
		},
		{
			name = "Faked drive is off by default and readable through FakeDrive.Enabled",
			func = function()
				local cv = GetConVar("pb_fake_drive")
				expect(cv).to.exist()
				expect(cv:GetDefault()).to.equal("0")
				expect(PB.FakeDrive.Enabled()).to.equal(cv:GetBool())
				expect(GetConVar("pb_fake_drive_unseen"):GetDefault()).to.equal("0") -- background shortcuts are opt-in
				expect(GetConVar("pb_soldier_fake_walk"):GetDefault()).to.equal("0")
				expect(GetConVar("pb_render_trim"):GetDefault()).to.equal("0") -- visual perf hooks are opt-in
				expect(GetConVar("pb_detail_lod"):GetDefault()).to.equal("0")
			end,
		},
	},
}

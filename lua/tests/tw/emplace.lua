-- Emplacement model checks in the engine: a model with no cached answer is not loaded in the asking tick; the job
-- emplace_models asks the engine and a later pass gets the answer (sv_emplace.lua Em.Known).
return {
	groupName = "TW: Emplacements",

	cases = {
		{
			name = "An unknown model is answered by the background job, not in the asking tick",
			async = true,
			timeout = 15,
			func = function()
				local model = "models/props_c17/oildrum001.mdl"
				TW.Fort.Valid[model] = nil
				expect(TW.Emplace.Known(model)).to.equal(false)
				expect(TW.JobRunning("emplace_models")).to.equal(true)
				local name = "TW_TestEmplaceKnown"
				timer.Create(name, 0.1, 0, function()
					if TW.Fort.Valid[model] == nil then return end
					timer.Remove(name)
					expect(TW.Emplace.Known(model)).to.equal(true)
					done()
				end)
			end,
		},
	},
}

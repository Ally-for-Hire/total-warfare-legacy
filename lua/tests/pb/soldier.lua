-- PB soldiers against the engine and ACF: a pb_soldier has a physics object (ACF damages only entities with one, so
-- without it ACF rounds and blasts left soldiers untouched), ACF calls it Squishy, and engine damage lowers its health.
return {
	groupName = "PB: Soldier",

	afterEach = PBTest.Cleanup,

	cases = {
		{
			name = "A soldier has a physics object, ACF damages it as Squishy, and engine damage lowers its health",
			when = function() return scripted_ents.GetStored("pb_soldier") ~= nil end,
			async = true,
			coroutine = true,
			timeout = 6,
			func = function(state)
				PBTest.WaitForReady()
				local npc = ents.Create("pb_soldier")
				npc:SetPos(PBTest.Spot() + Vector(0, 0, 20))
				npc:Spawn()
				PBTest.Track(state, npc)
				expect(IsValid(npc:GetPhysicsObject())).to.beTrue()
				if ACF and ACF.Check then expect(ACF.Check(npc)).to.equal("Squishy") end
				local healthBefore = npc:Health()
				local damageInfo = DamageInfo()
				damageInfo:SetDamage(5) damageInfo:SetDamageType(DMG_BULLET) damageInfo:SetAttacker(game.GetWorld()) damageInfo:SetInflictor(game.GetWorld())
				npc:TakeDamageInfo(damageInfo)
				expect(npc:Health()).to.beLessThan(healthBefore)
				done()
			end,
		},
	},
}

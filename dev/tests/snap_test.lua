-- tw_soldier.lua (client): a soldier coming back into view is drawn at his networked origin until the engine's stale
-- interpolation has run out, then left to the engine again.
return function(check, root)
	local saved = { Client = CLIENT, Ent = ENT, Add = hook.Add, Time = CurTime, Send = AddCSLuaFile }
	local hooks, now = {}, 10
	CLIENT, ENT, CurTime = true, {}, function() return now end
	AddCSLuaFile = function() end
	hook.Add = function(name, _, fn) hooks[name] = fn end
	local chunk = assert(loadfile(root .. "lua/entities/tw_soldier.lua"))
	chunk()
	local drawnAt, engineAt = nil, Vector(0, 0, 0)
	local soldier = { IsValid = function() return true end, GetClass = function() return "tw_soldier" end, GetParent = function() end,
		GetPos = function() return engineAt end,
		GetNetworkOrigin = function() return Vector(500, 0, 0) end, GetNetworkAngles = function() return Angle(0, 0, 0) end,
		SetRenderOrigin = function(_, at) drawnAt = at end, SetRenderAngles = function() end }

	check("snap: back in view, drawn where the server says; later left to the engine", function()
		hooks.NotifyShouldTransmit(soldier, true)
		assert(drawnAt and drawnAt.x == 500)
		now = 10.1 hooks.Think()
		assert(drawnAt, "still held")
		engineAt = Vector(490, 0, 0)
		now = 10.2 hooks.Think()
		assert(drawnAt == nil, "released once the engine has caught up")
		hooks.NotifyShouldTransmit(soldier, true)
		assert(drawnAt == nil, "never overridden when it was right to begin with")
	end)

	CLIENT, ENT, hook.Add, CurTime, AddCSLuaFile = saved.Client, saved.Ent, saved.Add, saved.Time, saved.Send
end

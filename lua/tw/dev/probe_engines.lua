-- Dev probe (tw_live_report engines): where each TW vehicle's ACF engine is, on the server and on the client (ACF plays
-- the engine's sound from the client's engine entity). -> data/tw_live/engines.json (server) and engines_cl.txt (client).
local rows, ids = {}, {}
for _, unit in ipairs(TW.Units and TW.Units.List or {}) do
	if unit.Alive and IsValid(unit.Baseplate) then
		for _, ent in ipairs(unit.Ents or {}) do
			if IsValid(ent) and ent:GetClass() == "acf_engine" then
				local plate = unit.Baseplate
				local parent = ent:GetParent()
				local gun = unit.Gun1
				rows[#rows + 1] = { Name = tostring(unit.Entry and unit.Entry.Name), Index = ent:EntIndex(), Pos = tostring(ent:GetPos()), Local = tostring(plate:WorldToLocal(ent:GetPos())),
					GunLocal = IsValid(gun) and tostring(plate:WorldToLocal(gun:GetPos())) or "none",
					PlatePos = tostring(plate:GetPos()), Parent = IsValid(parent) and parent:GetClass() or "none", Model = ent:GetModel() }
				ids[#ids + 1] = ent:EntIndex()
			end
		end
	end
end
file.CreateDir("tw_live")
file.Write("tw_live/engines.json", util.TableToJSON(rows, true))
SetGlobalString("TW_ProbeEngines", table.concat(ids, ","))
timer.Simple(1, function() for _, human in ipairs(player.GetHumans()) do
	human:SendLua("local t={} for i in GetGlobalString('TW_ProbeEngines'):gmatch('%d+') do local e=Entity(i+0) local v=e:IsValid() t[#t+1]=i..' '..tostring(v and e:GetPos())..' '..tostring(v and e:IsDormant()) end file.Write('tw_live/engines_cl.txt',table.concat(t,'|'))")
end end)
MsgN("[TW-live] engines probe: " .. #rows .. " engines")

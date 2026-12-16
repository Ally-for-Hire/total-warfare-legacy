-- Resource zones (sv_extract.lua sends them every few seconds): what each is, who holds it, how far its rig stands and
-- why. Nothing is drawn over a zone: the rig built on it is how it is seen. The sign that once hung over each zone is
-- taken down here too, so a running game loses it on reload.
TW = TW or {}
local CX = TW.ExtractClient or {}
TW.ExtractClient = CX
CX.Zones = CX.Zones or {}

net.Receive("TW_Zones", function()
	local n = net.ReadUInt(6)
	local zones = {}
	for k = 1, n do
		zones[k] = { Pos = net.ReadVector(), Kind = net.ReadString(), Stage = net.ReadInt(4), Owner = net.ReadString(),
			Color = net.ReadVector(), Why = net.ReadString(), Rate = net.ReadFloat() }
	end
	CX.Zones = zones
end)
hook.Remove("PostDrawTranslucentRenderables", "TW_Extract")

-- One-time carry-over from PB NPC Bases: the mod became Total Warfare and its data folders became tw_bases and tw.
-- Copies what a player would miss (saved bases per map, the vehicle library with enlisted designs, the campaign, what the
-- generals learned, each vehicle type's brain record, the dev switch) from the old folders into the new, never over a file
-- that already exists, once (tw_bases/migrated.txt says it ran). The old folders are left alone: nothing is deleted.
-- Not carried: debug recordings, navigation caches (rebuilt on first load) and the dev live channel.

TW.Migrate = TW.Migrate or {}
local M = TW.Migrate

M.MARKER = "tw_bases/migrated.txt"
M.FROM_TO = {
	{ "pb_bases/maps", "tw_bases/maps" },
	{ "pb_bases/adapt", "tw_bases/adapt" },
	{ "pb/brains", "tw/brains" },
}
M.FILES = { { "pb_bases/vehicles.json", "tw_bases/vehicles.json" }, { "pb_bases/campaign.json", "tw_bases/campaign.json" },
	{ "pb_bases/dev.txt", "tw_bases/dev.txt" } }

--- Copies every file of data/From into data/To that To does not have yet. Returns how many were copied.
function M.CopyDir(from, to)
	local files = file.Find(from .. "/*", "DATA")
	if not files or #files == 0 then return 0 end
	file.CreateDir(to)
	local copied = 0
	for _, name in ipairs(files) do
		if not file.Exists(to .. "/" .. name, "DATA") then
			local data = file.Read(from .. "/" .. name, "DATA")
			if data then file.Write(to .. "/" .. name, data) copied = copied + 1 end
		end
	end
	return copied
end

--- Copies one file unless the new one exists.
function M.CopyFile(from, to)
	if file.Exists(to, "DATA") or not file.Exists(from, "DATA") then return 0 end
	local data = file.Read(from, "DATA")
	if not data then return 0 end
	file.Write(to, data)
	return 1
end

--- Runs once per install. Returns how many files were copied, or nil when it had already run.
function M.Run()
	if file.Exists(M.MARKER, "DATA") then return nil end
	file.CreateDir("tw_bases")
	local total = 0
	for _, pair in ipairs(M.FROM_TO) do total = total + M.CopyDir(pair[1], pair[2]) end
	for _, pair in ipairs(M.FILES) do total = total + M.CopyFile(pair[1], pair[2]) end
	file.Write(M.MARKER, tostring(total) .. " files carried over from PB NPC Bases\n")
	if total > 0 then TW.Print("[TW] carried over " .. total .. " saved files from PB NPC Bases (data/pb_bases, data/pb)") end
	return total
end

if file and file.Exists then M.Run() end

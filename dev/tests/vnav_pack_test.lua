-- The vehicle route cache is compressed a piece at a time (one call over the whole lattice froze a server for 0.3 s).
-- It must read back exactly, still read a one-stream cache, and give "" for a damaged one.
return function(check, root)
	local saved = { Compress = util and util.Compress, Decompress = util and util.Decompress }
	util = util or {}
	util.Compress = function(text) return "z" .. text end
	util.Decompress = function(data) if data:sub(1, 1) == "z" then return data:sub(2) end end
	-- Load only the packing functions, from the shipped source.
	local f = assert(io.open(root .. "lua/tw/sv_vnav.lua", "rb"))
	local source = f:read("*a"):gsub("\r\n", "\n")
	f:close()
	local block = assert(source:match("(VN%.PACK_MAGIC, VN%.PIECE.-)\n%-%-%- True when"), "packing block found")
	local vn = assert(loadstring("local VN, Stage = {}, function() end\n" .. block .. "\nreturn VN"))()
	vn.PIECE = 7
	local text = "a lattice that is\nlonger than one piece, with 12\nnewlines and digits"
	local packed = vn.Pack(text)
	check(vn.Unpack(packed) == text, "vnav pack: pieces read back exactly")
	check(vn.Unpack("z" .. text) == text, "vnav pack: a one-stream cache still reads")
	check(vn.Unpack(packed:sub(1, #packed - 3)) == "", "vnav pack: a cut-off cache reads as nothing")
	check(vn.Unpack(vn.PACK_MAGIC .. "999999999\nz") == "", "vnav pack: a length past the end reads as nothing")
	util.Compress, util.Decompress = saved.Compress, saved.Decompress
end

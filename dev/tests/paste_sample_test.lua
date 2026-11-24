-- Paste line sampler (sv_paste.lua P.Sampled): test-only attribution of a slow factory's time to source lines.
return function(check, root)
	local p = PB.Paste
	if not p.Sampled then dofile(root .. "lua/pb/dev/sv_paste_prof.lua") end
	local function Busy(n)
		local x = 0
		for i = 1, n do x = x + math.sin(i) end -- the slow line
		return x
	end
	local prevFn = function() end
	debug.sethook(prevFn, "", 100000)
	local ms, ok, a = p.Sampled(50, Busy, 2e6)
	local fn, mask, count = debug.gethook()
	check(ok and type(a) == "number", "paste sample: the sampled call runs and returns its result")
	check(fn == prevFn and count == 100000, "paste sample: a hook set before (Starfall's CPU quota) is put back")
	debug.sethook()
	local top = p.TopLines(ms, 3)
	check(#top >= 1 and top[1].Line:find("paste_sample_test", 1, true) ~= nil, "paste sample: the busy loop's own file tops the list")
	check(top[1].Ms > 0, "paste sample: lines carry milliseconds")
	local ms2, ok2, err = p.Sampled(50, function() error("boom", 0) end)
	check(not ok2 and err == "boom" and debug.gethook() == nil, "paste sample: a throwing call reports its error and leaves no hook behind")
	check(jit == nil or jit.status(), "paste sample: the JIT is back on afterwards")
end

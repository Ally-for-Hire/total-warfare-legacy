-- Silhouette variety report for the vehicle style genome (dev/docs/VEHICLE_GEN.md G3): the seven schools' pairwise
-- distance matrix and the spread of random mixes. "Enough difference" is the mix numbers going up.
-- Run from the addon root:  luajit dev/tools/style_report.lua [mixes=60] [tier=2]
PB = PB or {}
dofile("lua/pb/sv_style.lua")
local Style = PB.Style
local mixes, tier = tonumber(arg and arg[1]) or 60, tonumber(arg and arg[2]) or 2

local masks = {}
for _, key in ipairs(Style.SCHOOLS) do masks[key] = Style.Silhouette(Style.DATA[key], tier) end
io.write(string.format("tier %d%-4s", tier, ""))
for _, key in ipairs(Style.SCHOOLS) do io.write(string.format("%9s", key)) end
print()
local low, sum, n, pair = 1, 0, 0, ""
for _, a in ipairs(Style.SCHOOLS) do
	io.write(string.format("%-10s", a))
	for _, b in ipairs(Style.SCHOOLS) do
		local d = Style.Distance(masks[a], masks[b])
		io.write(string.format("%9.3f", d))
		if a < b then
			sum, n = sum + d, n + 1
			if d < low then low, pair = d, a .. "/" .. b end
		end
	end
	print()
end
print(string.format("schools: mean %.3f, closest %s %.3f", sum / n, pair, low))

local m = {}
for seed = 1, mixes do m[seed] = Style.Silhouette(Style.Mix(seed), tier) end
local ms, mn, mlow, near = 0, 0, 1, 0
for i = 1, mixes do
	for j = i + 1, mixes do
		local d = Style.Distance(m[i], m[j])
		ms, mn, mlow = ms + d, mn + 1, math.min(mlow, d)
		if d < 0.02 then near = near + 1 end
	end
end
print(string.format("%d mixes: mean pairwise %.3f, closest %.3f, pairs under 0.02: %d of %d", mixes, ms / mn, mlow, near, mn))

-- Real size ranges per mission, for `luajit dev/tools/concept.lua audit seeds=1-30`. t = combat mass, tonnes; L = hull or
-- fuselage length without gun barrel or tail boom (helicopters: boom included), W = width, H = height over the ground to
-- the highest roof, all metres. From published figures of the named vehicles, rounded outward.
return {
	mbt = { t = { 40, 72 }, L = { 6.3, 8.3 }, W = { 3.1, 3.9 }, H = { 2.1, 3.1 }, like = "T-72, Leopard 2, M1, K2" },
	light_tank = { t = { 13, 42 }, L = { 4.8, 7.2 }, W = { 2.4, 3.5 }, H = { 2.1, 3.1 }, like = "AMX-13, M41, 2S25, M10" },
	tank_destroyer = { t = { 14, 45 }, L = { 4.8, 7.2 }, W = { 2.4, 3.7 }, H = { 1.7, 2.6 }, like = "StuG III, Jagdpanzer Kanone, Strv 103" },
	ifv = { t = { 12, 45 }, L = { 5.4, 8.1 }, W = { 2.7, 3.8 }, H = { 2.0, 3.5 }, like = "BMP-1, Bradley, Puma" },
	apc = { t = { 9, 38 }, L = { 4.8, 8.1 }, W = { 2.4, 3.2 }, H = { 1.8, 3.2 }, like = "M113, BTR-80, Boxer" },
	recon = { t = { 4, 18 }, L = { 4.4, 7 }, W = { 2.2, 3 }, H = { 1.8, 3 }, like = "BRDM-2, Fennek" },
	spg = { t = { 15, 57 }, L = { 6, 8.5 }, W = { 2.7, 3.7 }, H = { 2.4, 3.6 }, like = "2S1, M109, PzH 2000" },
	mortar_carrier = { t = { 6, 30 }, L = { 4.6, 7.2 }, W = { 2.3, 3.1 }, H = { 1.8, 3 }, like = "M1064, AMV Nemo" },
	spaag = { t = { 14, 48 }, L = { 5.8, 8 }, W = { 2.8, 3.8 }, H = { 2.2, 3.6 }, like = "Shilka, 2S6, Gepard" },
	truck = { t = { 8, 35 }, L = { 6.4, 10.5 }, W = { 2.3, 2.8 }, H = { 2.6, 3.8 }, like = "Ural-4320, MAN HX" },
	armoured_car = { t = { 3, 14 }, L = { 4.2, 6.8 }, W = { 2.0, 2.7 }, H = { 1.8, 3 }, like = "HMMWV, Tigr, MRAPs" },
	attack_helicopter = { t = { 4, 12 }, L = { 11, 18 }, W = { 1, 3.5 }, H = { 2.8, 5 }, like = "AH-1, AH-64, Mi-24" },
	transport_helicopter = { t = { 4, 24 }, L = { 12, 21 }, W = { 2, 3.5 }, H = { 3, 5.5 }, like = "UH-1, UH-60, Mi-8" },
	fighter = { t = { 10, 30 }, L = { 14, 22 }, W = { 8, 15 }, H = { 4, 6.5 }, like = "F-16, Su-27, F-15" },
	attack_aircraft = { t = { 8, 23 }, L = { 13, 18 }, W = { 12, 19 }, H = { 3.5, 5.5 }, like = "A-10, Su-25" },
	transport_aircraft = { t = { 20, 80 }, L = { 20, 36 }, W = { 25, 42 }, H = { 7, 12 }, like = "C-27, C-130" },
	patrol_boat = { t = { 5, 70 }, L = { 9, 25 }, W = { 2.8, 6 }, H = { 1.5, 6 }, like = "Mk VI, fast patrol craft" },
}

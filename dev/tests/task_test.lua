-- Background work pop-ups (sh_task.lua): the words and bar a job shows over its life, and the server's watcher over
-- TW.Jobs and the paster: quick work is never shown, long work is shown from its first second to its end, a failure
-- says so, and the next run of the same job knows how long it takes.
return function(check, root)
	local saved = { SERVER = SERVER, CLIENT = CLIENT, Task = TW.Task, Jobs = TW.Jobs, Paste = TW.Paste, CurTime = CurTime, timer = timer, hook = hook }
	local now = 100
	SERVER, CLIENT, TW.Task, TW.Jobs, TW.Paste = false, false, nil, {}, {}
	CurTime = function() return now end
	dofile(root .. "lua/tw/sh_task.lua")
	local t = TW.Task

	local function Says(task, at, words)
		local text = t.Text(task, at)
		check(text:find(words, 1, true) ~= nil, "task: '" .. text .. "' says '" .. words .. "'")
	end
	Says({ State = 0, Began = 103 }, 100.2, "starts in 3 s")
	Says({ State = 0, Began = 100 }, 104, "4 s so far")
	Says({ State = 0, Began = 100, Eta = 10 }, 104, "about 6 s left")
	Says({ State = 0, Began = 100, Share = 0.5 }, 104, "about 4 s left")
	Says({ State = 0, Began = 100, Eta = 2 }, 104, "longer than last time")
	Says({ State = 1, Began = 100, Ended = 107 }, 130, "Done in 7 s")
	Says({ State = 2, Began = 100, Ended = 102, Note = "boom" }, 130, "Failed after 2 s: boom")
	local _, share = t.Text({ State = 0, Began = 100, Eta = 10 }, 105)
	check(share == 0.5, "task: the bar follows the expected time")
	_, share = t.Text({ State = 0, Began = 100, Eta = 2 }, 105)
	check(share == nil, "task: no bar once the expected time has passed")

	local sent = {}
	t.Send = function(task) sent[#sent + 1] = { Id = task.Id, State = task.State, Began = task.Began, Eta = task.Eta, Note = task.Note, Label = task.Label } end
	local function Run(seconds) for _ = 1, seconds * 2 do now = now + 0.5 t.Watch(now) end end
	TW.Jobs.quick = true
	t.Watch(now)
	TW.Jobs.quick = nil
	Run(2)
	check(#sent == 0, "task: work shorter than a second never pops up")
	TW.Jobs.nav_build = true
	local first = now
	t.Watch(now)
	Run(4)
	check(#sent == 1 and sent[1].State == 0 and sent[1].Began == first and sent[1].Label == "Building soldier navigation",
		"task: a long job pops up once, timed from its start")
	TW.Jobs.nav_build = nil
	Run(1)
	check(#sent == 2 and sent[2].State == 1, "task: and says done when it ends")
	TW.Jobs.nav_build = true
	t.Watch(now)
	Run(2)
	check(sent[3] and sent[3].Eta and sent[3].Eta >= 4, "task: the next run expects the last run's time")
	t.JobFailed("nav_build", "sv_nav.lua:1: boom")
	TW.Jobs.nav_build = nil
	Run(1)
	check(sent[4] and sent[4].State == 2 and sent[4].Note:find("boom", 1, true), "task: a job that errors says failed")
	sent = {}
	TW.Jobs.vnav_solve = true
	t.Watch(now)
	Run(3)
	check(#sent == 0, "task: everyday route planning stays quiet")
	Run(3)
	check(#sent == 1, "task: but shows when it backs up")
	TW.Jobs.vnav_solve = nil
	TW.Paste.Active = {}
	Run(3)
	TW.Paste.Active, TW.Paste.Last = nil, { Err = "no entities" }
	Run(1)
	check(sent[#sent].Id == "job:paste" and sent[#sent].State == 2, "task: a vehicle build is shown, and its failure")

	sent = {}
	t.Start("x", "A thing", { StartsIn = 3 })
	check(sent[1].Began == now + 3, "task: a thing announced ahead counts down")
	t.End("x", true)
	t.End("x", false)
	check(#sent == 2 and sent[2].State == 1, "task: ending twice reports once")

	SERVER, CLIENT, TW.Task, TW.Jobs, TW.Paste = saved.SERVER, saved.CLIENT, saved.Task, saved.Jobs, saved.Paste
	CurTime, timer, hook = saved.CurTime, saved.timer, saved.hook
end

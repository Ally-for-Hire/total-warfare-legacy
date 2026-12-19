"""Run TW's GLuaTest suite (lua/tests/tw, helpers in lua/gluatest/extensions/tw.lua) on a swarm clone of the server.

The clone (dev/tools/swarm.py: links to the dedicated server, owning only addons/, data/, lua/, cfg/, settings/ and its
log) gets swarm's addon set (ACF-3, CFW, ...), a snapshot of this checkout with the GLuaTest suite copied in (swarm's
snapshot skips folders named tests), GLuaTest itself junctioned from the main server, and a driver that runs only TW's
groups, writes data/tw_gluatest/results.json and quits. Swarm's scenario probe is removed from the clone. The main
server is never written (project rule, CLAUDE.md "Server runs"); the clone is reset by the next swarm run that uses it.
The server starts minimized without taking focus and is stopped by its own PID (tree) only if it does not quit itself.

Usage: python dev/tools/gluatest_ds.py [--map gm_flatgrass] [--instance 40] [--timeout 400] [--only emplace,water]
--only runs just those spec files of lua/tests/tw (names without .lua), for example to get past one that hangs.
Results and the server log are copied to dev/tools/runs/gluatest-<map>/. Exit code 0 only when every spec file ran as a
group and every TW case passed (none failed or empty).
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import selftest as S  # noqa: E402 - shared paths and junction helpers
import swarm as W  # noqa: E402 - clone build, reset and launch

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

DRIVER = r'''-- Written by dev/tools/gluatest_ds.py into its staged copy only; never part of TW.
if not SERVER then return end
local OUT = "tw_gluatest/results.json"
hook.Add("GLuaTest_RunTestFiles", "TW_GLuaTestDriver", function(files)
	for i = #files, 1, -1 do
		if files[i].project ~= "tw" then table.remove(files, i) end
	end
end)
hook.Add("GLuaTest_Finished", "TW_GLuaTestDriver", function(groups, results, duration)
	local out = { Duration = duration, Groups = #groups, Cases = {} }
	for _, g in ipairs(groups) do -- a file that failed to load has no case results: report it as a failed case
		if g.includeError then
			out.Cases[#out.Cases + 1] = { Group = g.fileName or "?", Name = "(file failed to load)", Result = "fail",
				Reason = tostring(g.includeError.reason or ""), Line = g.includeError.lineNumber }
		end
	end
	for _, r in ipairs(results) do
		local e = r.errInfo
		out.Cases[#out.Cases + 1] = {
			Group = r.testGroup and (r.testGroup.groupName or r.testGroup.fileName) or "?",
			Name = r.case and r.case.name or "?",
			Result = r.success and "pass" or (r.skipped and "skipped" or (r.empty and "empty" or "fail")),
			Reason = e and tostring(e.reason or "") or nil,
			Line = e and e.lineNumber or nil,
		}
	end
	file.CreateDir("tw_gluatest")
	file.Write(OUT, util.TableToJSON(out, true))
	timer.Simple(1, function() game.ConsoleCommand("quit\n") end)
end)
'''


def arg(args, name, default):
    return args[args.index(name) + 1] if name in args else default


def main():
    args = sys.argv[1:]
    map_name, n = arg(args, "--map", "gm_flatgrass"), int(arg(args, "--instance", "40"))
    timeout = float(arg(args, "--timeout", "400"))
    only = [s for s in arg(args, "--only", "").split(",") if s]
    gluatest = S.ADDONS / "GLuaTest"
    if not (gluatest / "lua" / "gluatest").is_dir():
        print(f"FAIL GLuaTest is not installed in {S.ADDONS}")
        return 1
    if not S.ACF3.is_dir():
        print(f"FAIL ACF-3 not found at {S.ACF3} (set TW_ACF3)")
        return 1

    W.wait_for_capacity(1, 0)
    root = W.ensure_instance(n)
    W.reset_instance(root, "", map_name=map_name)
    gm = root / "garrysmod"
    (gm / "lua" / "autorun" / "server" / "tw_selftest.lua").unlink(missing_ok=True)  # swarm's scenario probe: not here
    shutil.rmtree(gm / "data" / "tw_selftest", ignore_errors=True)
    S.make_junction(gm / "addons" / "GLuaTest", W.real_target(gluatest))
    snap = gm / "addons" / S.REPO.name
    shutil.copytree(os.path.join(ROOT, "lua", "tests"), snap / "lua" / "tests")
    if only:  # just the named spec files
        for spec in (snap / "lua" / "tests" / "tw").glob("*.lua"):
            if spec.stem not in only:
                spec.unlink()
    (snap / "lua" / "autorun" / "server").mkdir(parents=True, exist_ok=True)
    (snap / "lua" / "autorun" / "server" / "tw_gluatest_driver.lua").write_text(DRIVER, encoding="utf-8", newline=chr(10))

    log = gm / "console.log"
    log_start = 0
    out = gm / "data" / "tw_gluatest" / "results.json"
    result = None
    proc = W.launch(root, map_name, n)
    try:
        t0 = time.time()
        while time.time() - t0 < timeout:
            if out.exists():
                time.sleep(0.5)  # written in one call; a short wait covers the file system
                result = json.loads(out.read_text(encoding="utf-8"))
                break
            if proc.poll() is not None:
                break
            time.sleep(2)
        try:
            proc.wait(20)
        except subprocess.TimeoutExpired:
            pass
    finally:
        if proc.poll() is None:
            subprocess.run(["taskkill", "/PID", str(proc.pid), "/T", "/F"], capture_output=True)
            proc.wait(10)
    keep = S.REPO / "dev" / "tools" / "runs" / f"gluatest-{map_name}"
    keep.mkdir(parents=True, exist_ok=True)
    if log.exists():
        shutil.copyfile(log, keep / "console.log")
    if out.exists():
        shutil.copyfile(out, keep / "results.json")

    errors = []
    if os.path.exists(log):
        with open(log, encoding="utf-8", errors="replace") as f:
            f.seek(log_start)
            for line in f:
                # Stack frames ("  3. name - file:line") belong to an error line already kept; the scheduler group's
                # deliberate "pbtest" failures and their frames are expected.
                if re.match(r"\s+\d+\. ", line) or "pbtest" in line:
                    continue
                if "lua/tw/" in line or "[TW]" in line or "dev/tests/tw/" in line or "gluatest/extensions/tw" in line:
                    errors.append(line.rstrip())
    if result is None:
        print(f"FAIL no results from the server (timeout {timeout:.0f} s or it exited)")
        for line in errors[:30]:
            print("  " + line)
        return 1
    cases = result.get("Cases", [])
    bad = [c for c in cases if c["Result"] not in ("pass", "skipped")]
    for c in cases:
        line = f"{c['Result'].upper():7} {c['Group']}: {c['Name']}"
        if c["Result"] not in ("pass", "skipped"):
            line += f"  ({c.get('Reason') or ''}{' line ' + str(c['Line']) if c.get('Line') else ''})"
        print(line)
    if errors:
        print(f"TW lines in the server log ({len(errors)}):")
        for line in errors[:30]:
            print("  " + line)
    specs = len(only) if only else sum(1 for _, _, names in os.walk(os.path.join(ROOT, "lua", "tests", "tw")) for n in names if n.endswith(".lua"))
    if result.get("Groups", 0) != specs:  # every spec file must have been run as a group
        print(f"FAIL {result.get('Groups', 0)} groups ran, {specs} spec files in lua/tests/tw")
    ok = bool(cases) and not bad and result.get("Groups", 0) == specs
    print(f"{'PASS' if ok else 'FAIL'} gluatest: {len(cases) - len(bad)}/{len(cases)} cases, "
          f"{result.get('Groups', 0)} groups, {result.get('Duration', 0):.1f} s")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())

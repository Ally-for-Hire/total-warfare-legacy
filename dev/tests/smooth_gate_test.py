"""The S1 verdict side (dev/tools/selftest.py s1_*): numbers, the `smooth` gate, verdict.json and result.json merging.
Run:  python dev/tests/smooth_gate_test.py"""
import json, pathlib, sys, tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
import selftest as S

tw = {"T": 10, "Ms": 80, "Class": "tw", "Cause": "hook Tick/TW_Jobs"}
spawn = {"T": 20, "Ms": 90, "Class": "outside", "Cause": "outside TW", "VehicleSpawn": {}}
report = {"limit_ms": 50, "ticks": 1000, "worst_ms": 90, "over_total": 2, "tw_over": 1, "outside_over": 1, "harness_over": 0,
          "spawn_over": 1, "spawn_tw_over": 0, "events": [tw, spawn],
          "causes": [{"class": "outside", "cause": "outside TW", "count": 1, "worst_ms": 90, "total_ms": 90, "first_t": 20, "last_t": 20,
                      "worst_t": 20, "spawn_count": 1},
                     {"class": "tw", "cause": "hook Tick/TW_Jobs", "count": 1, "worst_ms": 80, "total_ms": 80, "first_t": 10, "last_t": 10,
                      "worst_t": 10, "spawn_count": 0},
                     {"class": "tw", "cause": "timer TW_Late", "count": 2, "worst_ms": 70, "total_ms": 130, "first_t": 900, "last_t": 1150,
                      "worst_t": 1150, "spawn_count": 0}]}

n = S.s1_numbers(report)
assert n["smooth"] is False and n["tw_caused"] == 1 and n["outside_caused"] == 1 and n["worst_tick_ms"] == 90
assert n["vehicle_spawn_stalls"] == 1 and n["vehicle_spawn_at"] == [20]
# The cause rows are the complete record: a cause whose events the list no longer holds is still named.
assert n["causes"] == report["causes"] and n["tw_causes"] == ["hook Tick/TW_Jobs", "timer TW_Late"]
assert S.s1_numbers(dict(report, causes=None))["tw_causes"] == ["hook Tick/TW_Jobs"] and S.s1_numbers(dict(report, causes=None))["causes"] == []
clean = S.s1_numbers(dict(report, tw_over=0, events=[spawn], over_total=1))
assert clean["smooth"] is True and clean["outside_caused"] == 1, "an outside stall alone does not fail smooth"
assert S.s1_numbers(None)["smooth"] is False and S.s1_numbers({"ticks": 0})["measured"] is False, "no measurement never passes"
# The ceiling: TW's single worst tick once play can have begun (T >= PLAY_FROM_S); outside and map-load ticks do not count.
assert n["tw_ceiling"] is True and n["tw_worst_play_ms"] == 80, "80 ms is under the 100 ms ceiling"
hitch = {"T": 30, "Ms": 150, "Class": "tw", "Cause": "timer TW_Fort"}
assert S.s1_numbers(dict(report, events=[tw, spawn, hitch]))["tw_ceiling"] is False, "a 150 ms TW tick in play fails"
assert S.s1_numbers(dict(report, events=[tw, spawn, dict(hitch, T=2)]))["tw_ceiling"] is True, "map load is not play"
late = dict(report, causes=report["causes"] + [{"class": "tw", "cause": "timer TW_Fort", "count": 1, "worst_ms": 150, "worst_t": 40}])
assert S.s1_numbers(late)["tw_ceiling"] is False, "a cause row keeps a hitch the event list dropped"
assert S.s1_numbers(dict(report, events=[tw, dict(spawn, Ms=400)]))["tw_ceiling"] is True, "an outside stall is not TW's"
assert not S.s1_numbers(None).get("tw_ceiling"), "no measurement never passes the ceiling"

with tempfile.TemporaryDirectory() as d:
    out, run = pathlib.Path(d, "out"), pathlib.Path(d, "run")
    out.mkdir(), run.mkdir()
    (out / "smooth.json").write_text(json.dumps(report))
    (run / "result.json").write_text(json.dumps({"reason": "done"}))
    (run / "verdict.json").write_text(json.dumps({"moved": True, "numbers": {}}))
    nums = S.s1_archive(out, run)
    res = json.loads((run / "result.json").read_text())
    assert res["s1"]["causes"] == report["causes"] and res["s1"]["tw_over"] == 1 and res["s1"]["smooth"] is False and (run / "smooth.json").exists()
    line = S.s1_verdict(run, S.s1_numbers(res["s1"]))
    v = json.loads((run / "verdict.json").read_text())
    assert v["smooth"] is False and v["moved"] is True and v["numbers"]["s1"]["tw_caused"] == 1 and "smooth: False" in line
    (out / "smooth.json").unlink()
    assert S.s1_archive(out, run)["measured"] is False
print("smooth_gate_test: ok")

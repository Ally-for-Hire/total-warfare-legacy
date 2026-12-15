"""The S1 verdict side (dev/tools/selftest.py s1_*): numbers, the `smooth` gate, verdict.json and result.json merging.
Run:  python dev/tests/smooth_gate_test.py"""
import json, pathlib, sys, tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "tools"))
import selftest as S

tw = {"T": 10, "Ms": 80, "Class": "tw", "Cause": "hook Tick/TW_Jobs"}
spawn = {"T": 20, "Ms": 90, "Class": "outside", "Cause": "outside TW", "VehicleSpawn": {}}
report = {"limit_ms": 50, "ticks": 1000, "worst_ms": 90, "over_total": 2, "tw_over": 1, "outside_over": 1, "harness_over": 0,
          "spawn_over": 1, "spawn_tw_over": 0, "events": [tw, spawn]}

n = S.s1_numbers(report)
assert n["smooth"] is False and n["tw_caused"] == 1 and n["outside_caused"] == 1 and n["worst_tick_ms"] == 90
assert n["tw_causes"] == ["hook Tick/TW_Jobs"] and n["vehicle_spawn_stalls"] == 1 and n["vehicle_spawn_at"] == [20]
clean = S.s1_numbers(dict(report, tw_over=0, events=[spawn], over_total=1))
assert clean["smooth"] is True and clean["outside_caused"] == 1, "an outside stall alone does not fail smooth"
assert S.s1_numbers(None)["smooth"] is False and S.s1_numbers({"ticks": 0})["measured"] is False, "no measurement never passes"

with tempfile.TemporaryDirectory() as d:
    out, run = pathlib.Path(d, "out"), pathlib.Path(d, "run")
    out.mkdir(), run.mkdir()
    (out / "smooth.json").write_text(json.dumps(report))
    (run / "result.json").write_text(json.dumps({"reason": "done"}))
    (run / "verdict.json").write_text(json.dumps({"moved": True, "numbers": {}}))
    nums = S.s1_archive(out, run)
    res = json.loads((run / "result.json").read_text())
    assert res["s1"]["tw_over"] == 1 and res["s1"]["smooth"] is False and (run / "smooth.json").exists()
    line = S.s1_verdict(run, S.s1_numbers(res["s1"]))
    v = json.loads((run / "verdict.json").read_text())
    assert v["smooth"] is False and v["moved"] is True and v["numbers"]["s1"]["tw_caused"] == 1 and "smooth: False" in line
    (out / "smooth.json").unlink()
    assert S.s1_archive(out, run)["measured"] is False
print("smooth_gate_test: ok")

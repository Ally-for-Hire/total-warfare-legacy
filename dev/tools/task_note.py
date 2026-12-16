"""Tell the running game about work that slows it (test suites, server runs): a pop-up for as long as it lasts.

    with task_note.task("Running the full checks", 420) as result:
        result.ok = run()

One file per job in data/tw_live/tasks (read by lua/tw/dev/sv_live_cmd.lua): expected seconds, label, and the outcome
once it ends. Does nothing when the game's data folder is not there; never fails the work it reports.
"""
import contextlib
import os
import pathlib
import types

LIVE = pathlib.Path(r"C:\Program Files (x86)\Steam\steamapps\common\GarrysMod\garrysmod\data\tw_live")


def _write(path, text):
    try:
        path.parent.mkdir(exist_ok=True)
        path.write_text(text, encoding="utf-8")
    except OSError:
        pass


@contextlib.contextmanager
def task(label, seconds):
    result = types.SimpleNamespace(ok=False)
    path = LIVE / "tasks" / f"{os.getpid()}.txt"
    head = f"{int(seconds)}\n{label}\n"
    if LIVE.is_dir():
        _write(path, head)
    try:
        yield result
    finally:
        if LIVE.is_dir():
            _write(path, head + ("done" if result.ok else "failed"))

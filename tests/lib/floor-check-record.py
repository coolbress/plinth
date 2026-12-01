"""Run scripts/floor-check.py and record what it gave (#1103).

    python3 floor-check-record.py <record dir> <checker> <checker args...>

tests/floor-check-golden.sh puts a `python3` first on PATH that sends every
`python3 <checker> ...` of tests/floor-check-cases.sh here. The checker runs
unchanged, with its stdin and stderr; its stdout is passed through once
all three runs below have ended, and one JSON record is written: the arguments, the exit code, stdout,
the --verdicts file, and the ids and states the checker emitted
(FLOOR_CHECK_TRACE, copied to the caller's own trace when it set one). A run
that asked for no --verdicts file is run a second time with one, and that
file and exit code are recorded too: --verdicts also adds the next action to
stdout, so the case's own run cannot carry it. The same run is made once
more with --format json (#1105), its document and exit code recorded for the
golden test to validate against the schema.
Nothing here judges; the golden test compares.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

record_dir, checker, *args = sys.argv[1:]
stamp = f"{time.time_ns():020d}.{os.getpid()}"
trace = Path(record_dir) / f"{stamp}.trace"
# GIT_OPTIONAL_LOCKS=0 for all three runs: they run at once, and `git status`
# otherwise refreshes the index under an index.lock that another run's look at
# a worktree's git directory can see (#1364: CI read one such run as "holds
# more than a quiet worktree's"). The checker only reads, so nothing it prints
# depends on that refresh.
os.environ["GIT_OPTIONAL_LOCKS"] = "0"
env = {**os.environ, "FLOOR_CHECK_TRACE": str(trace)}
# `floor-check records` keeps a state file in the cache (#1109): the first run
# writes it, so each run again below starts from a copy of the state the first
# one saw, or it would read another window.
cache = os.environ.get("XDG_CACHE_HOME")
states = {f.relative_to(cache): f.read_bytes() for f in Path(cache).glob("plinth/*/records.json")} if cache else {}
scratch: list[str] = []


def again(base: dict[str, str]) -> dict[str, str]:
    if not cache:
        return base
    d = tempfile.mkdtemp()
    scratch.append(d)
    for rel, data in states.items():
        (Path(d) / rel).parent.mkdir(parents=True, exist_ok=True)
        (Path(d) / rel).write_bytes(data)
    return {**base, "XDG_CACHE_HOME": d}


# The two extra runs start with the case's own run, not after it (#1364): each
# reads its own copy of the records state taken above, writes only its own
# file, and this returns only when all three have ended, so the fixture does
# not change under them. Run one after another they made the golden step
# three times the cases test.
verdicts = second = None
extra_v = None
q = None
if "--verdicts" in args[:-1]:
    v = Path(args[args.index("--verdicts") + 1])
    if not v.is_absolute():
        v = Path.cwd() / v
elif not any(a.startswith("--print-") for a in args):
    extra_v = Path(record_dir) / f"{stamp}.verdicts"
    q = subprocess.Popen([sys.executable, checker, *args, "--verdicts", str(extra_v)], stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, env=again(dict(os.environ)))
j = None
if not any(a.startswith("--print-") for a in args) and "--format" not in args:
    plain = [a for i, a in enumerate(args) if a != "--verdicts" and (i == 0 or args[i - 1] != "--verdicts")]
    j = subprocess.Popen([sys.executable, checker, *plain, "--format", "json"], stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL,
                         env=again({k: v for k, v in os.environ.items() if k != "FLOOR_CHECK_TRACE"}))

p = subprocess.run([sys.executable, checker, *args], stdout=subprocess.PIPE, env=env, check=False)

if "--verdicts" in args[:-1]:
    verdicts = v.read_text(encoding="utf-8") if v.is_file() else "<no file>"
as_json = None
if j is not None:
    out, _ = j.communicate()
    as_json = {"exit": j.returncode, "stdout": out.decode("utf-8", "replace")}
if q is not None and extra_v is not None:
    q.wait()
    second = {"exit": q.returncode, "verdicts": extra_v.read_text(encoding="utf-8") if extra_v.is_file() else "<no file>"}
    extra_v.unlink(missing_ok=True)
sys.stdout.buffer.write(p.stdout)
sys.stdout.buffer.flush()
# Whether the run read a root with a .plinth-adoption.yml (#1112): the runs
# without one stay byte for byte the golden ones through every ticket that reads it.
root = Path(args[args.index("--root") + 1]) if "--root" in args[:-1] else Path.cwd()
adoption = (root / ".plinth-adoption.yml").exists()
emitted = trace.read_text(encoding="utf-8").splitlines() if trace.is_file() else []
trace.unlink(missing_ok=True)
# tests/floor-check-cases.sh reads its own trace to judge by id and state:
# the lines go there too when it set one.
if os.environ.get("FLOOR_CHECK_TRACE") and emitted:
    with open(os.environ["FLOOR_CHECK_TRACE"], "a", encoding="utf-8") as t:
        t.write("".join(f"{line}\n" for line in emitted))
(Path(record_dir) / f"{stamp}.json").write_text(json.dumps({
    "args": args, "exit": p.returncode, "stdout": p.stdout.decode("utf-8", "replace"),
    "verdicts": verdicts, "second": second, "emitted": emitted, "adoption": adoption, "json": as_json,
}), encoding="utf-8")
for d in scratch:
    shutil.rmtree(d, ignore_errors=True)
sys.exit(p.returncode)

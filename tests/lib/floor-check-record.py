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

from __future__ import annotations

import atexit
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

record_dir, checker, *args = sys.argv[1:]
# Records sort by name: in time, and when tests/floor-check-cases.sh runs its
# groups in parallel (#1135), by group first, so they keep the serial order.
# One case at a time (PLINTH_CASES_SERIAL=1) no group process names one: the
# region the run is in, which is the group that runs it otherwise (#1521).
group = os.environ.get("PLINTH_CASES_GROUP", "") or os.environ.get("PLINTH_CASES_REGION", "")
stamp = (f"{int(group):04d}." if group.isdigit() else "") + f"{time.time_ns():020d}.{os.getpid()}"
trace = Path(record_dir) / f"{stamp}.trace"
# GIT_OPTIONAL_LOCKS=0 for all three runs: `git status` otherwise refreshes
# the index under an index.lock (#1364). The checker only reads, so nothing it
# prints depends on that refresh.
os.environ["GIT_OPTIONAL_LOCKS"] = "0"
env = {**os.environ, "FLOOR_CHECK_TRACE": str(trace)}
# `floor-check records` keeps a state file in the cache (#1109): the first run
# writes it, so each run again below starts from a copy of the state the first
# one saw, or it would read another window.
cache = os.environ.get("XDG_CACHE_HOME")
states = {f.relative_to(cache): f.read_bytes() for f in Path(cache).glob("plinth/*/records.json")} if cache else {}
scratch: list[str] = []

# The two extra runs (--verdicts, --format json) start with the case's own run
# (#1364), and each runs in state of its own, so no run can see a file another
# writes (#1316: the kind, not the one index.lock CI showed). Each gets its own
# copy of the root it reads and of HOME, when they are fixtures under the
# golden test's folder, and its own TMPDIR and XDG_CACHE_HOME (with a copy of
# the records state). A copy's path is written back as the original's in what
# the run printed, so the records are the same as a run in place. A fixture
# too large to copy is not shared at the same time: that run is made alone,
# after the case's own run has ended. What stays shared is read only, but for
# the stand-in tools' logs, which only collect lines (an append, an empty
# file made): the cases read them after this returns, for presence, and the
# serial recorder made the same calls. The checker, the plinth checkout and
# the API fixtures are read only. A
# fixture too large to copy, or one that cannot be copied whole, is read in
# place by a run made alone after the case's own run.
WORK = Path(record_dir).resolve().parent
started: list[subprocess.Popen] = []


@atexit.register
def _cleanup() -> None:
    """On any way out, the extra runs still going are stopped and every copy
    is removed (#1364 review): nothing is left behind a raise or a Ctrl-C."""
    for proc in started:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
    for d in scratch:
        shutil.rmtree(d, ignore_errors=True)
COPY_LIMIT = 2000   # files in a fixture copied for a run; a larger one runs alone


def files_in(d: Path, limit: int) -> int:
    n = 0
    for _, dirs, fs in os.walk(d, followlinks=False):
        n += len(fs) + len(dirs)
        if n > limit:
            break
    return n


def under_work(p: Path) -> bool:
    return WORK in p.parents and Path(record_dir).resolve() not in (p, *p.parents)


def outward_links(orig: Path, copy: Path) -> None:
    """In a copy, a link that leaves the copied folder (`.gitconfig ->
    ../gitconfig`, a fixture's own) is made absolute to what it named, so the
    run reads the same file as the case's own run; a link inside the folder
    stays relative and names the copy's file (#1364)."""
    for dirpath, dirs, files in os.walk(copy, followlinks=False):
        for n in dirs + files:
            link = Path(dirpath) / n
            if not link.is_symlink():
                continue
            target = os.readlink(link)
            if os.path.isabs(target):
                continue
            was = Path(orig) / link.relative_to(copy)
            resolved = Path(os.path.normpath(was.parent / target))
            if resolved != orig and orig not in resolved.parents:
                link.unlink()
                link.symlink_to(resolved)


class Isolated:
    """One extra run's own state: copies of its fixtures, TMPDIR, the cache."""

    def __init__(self, run_args: list[str], base: dict[str, str]):
        self.d = Path(tempfile.mkdtemp(dir=str(WORK / "iso") if (WORK / "iso").is_dir() else None))
        scratch.append(str(self.d))
        self.maps: list[tuple[str, str]] = []   # (copy, original), longest original first
        self.alone = False
        root = Path(run_args[run_args.index("--root") + 1]) if "--root" in run_args[:-1] else Path.cwd()
        home = Path(base.get("HOME", "")) if base.get("HOME") else None
        wanted = [p.resolve() for p in (root, home) if p is not None and p.is_dir()]
        for p in sorted({w for w in wanted if under_work(w)}, key=lambda x: len(str(x))):
            if any(str(p).startswith(o + os.sep) or str(p) == o for _, o in self.maps):
                continue   # inside a fixture already copied
            if files_in(p, COPY_LIMIT) > COPY_LIMIT:
                self.alone = True
                continue
            c = self.d / f"f{len(self.maps)}"
            try:
                shutil.copytree(p, c, symlinks=True)
                outward_links(p, c)
            except (OSError, shutil.Error):
                # A fixture that cannot be copied whole (a file made unreadable on
                # purpose, say) is not shared either: the run is made alone, after.
                shutil.rmtree(c, ignore_errors=True)
                self.alone = True
                continue
            self.maps.append((str(c), str(p)))
        if self.alone:
            self.maps = []   # a run made alone reads the originals, as the serial recorder did
        self.maps.sort(key=lambda m: -len(m[1]))
        self.args = [self.forward(a) for a in run_args]
        self.cwd = self.forward(str(Path.cwd().resolve()))
        e = {**base, "TMPDIR": str(self.d / "tmp")}
        (self.d / "tmp").mkdir()
        if home is not None:
            e["HOME"] = self.forward(str(home.resolve()))
        if cache:
            c = self.d / "cache"
            for rel, data in states.items():
                (c / rel).parent.mkdir(parents=True, exist_ok=True)
                (c / rel).write_bytes(data)
            c.mkdir(exist_ok=True)
            e["XDG_CACHE_HOME"] = str(c)
        self.env = e

    def forward(self, s: str) -> str:
        for c, o in self.maps:
            r = os.path.realpath(s) if s.startswith(os.sep) else s
            for x in (s, r):
                if x == o or x.startswith(o + os.sep):
                    return c + x[len(o):]
        return s

    def back(self, text: str) -> str:
        for c, o in self.maps:
            text = text.replace(c, o)
        return text


class Alone:
    """A run made alone, after the case's own, in place: what any failure to
    set up its own state falls back to, so no run goes unrecorded."""

    def __init__(self, run_args: list[str], base: dict[str, str]):
        self.args, self.cwd, self.alone = run_args, str(Path.cwd()), True
        self.env = dict(base)
        # Still its own cache and TMPDIR: the records state a run writes must not
        # reach the case's next run.
        d = Path(tempfile.mkdtemp(dir=str(WORK / "iso") if (WORK / "iso").is_dir() else None))
        scratch.append(str(d))
        (d / "tmp").mkdir()
        self.env["TMPDIR"] = str(d / "tmp")
        if cache:
            for rel, data in states.items():
                (d / "cache" / rel).parent.mkdir(parents=True, exist_ok=True)
                (d / "cache" / rel).write_bytes(data)
            (d / "cache").mkdir(exist_ok=True)
            self.env["XDG_CACHE_HOME"] = str(d / "cache")

    def back(self, text: str) -> str:
        return text


def start(run_args: list[str], base: dict[str, str], stdout) -> tuple[Isolated | Alone, subprocess.Popen | None]:
    try:
        iso: Isolated | Alone = Isolated(run_args, base)
    except Exception:   # noqa: BLE001 - any setup failure: run it alone, in place
        iso = Alone(run_args, base)
    if iso.alone:
        return iso, None
    proc = subprocess.Popen([sys.executable, checker, *iso.args], stdout=stdout, stderr=subprocess.DEVNULL,
                            stdin=subprocess.DEVNULL, env=iso.env, cwd=iso.cwd)
    started.append(proc)
    return iso, proc


# A mode that prints something else and exits makes no report, so no extra runs:
# the --print-* flags, and --guess-archetype (#1106), which prints its own JSON.
MODE = any(a.startswith("--print-") or a == "--guess-archetype" for a in args)
verdicts = second = None
extra_v = None
q = q_iso = None
if "--verdicts" in args[:-1]:
    v = Path(args[args.index("--verdicts") + 1])
    if not v.is_absolute():
        v = Path.cwd() / v
elif not MODE:
    extra_v = Path(record_dir) / f"{stamp}.verdicts"
    q_args = [*args, "--verdicts", str(extra_v)]
    q_iso, q = start(q_args, dict(os.environ), subprocess.DEVNULL)
j = j_iso = None
plain: list[str] = []
if not MODE and "--format" not in args:
    plain = [a for i, a in enumerate(args) if a != "--verdicts" and (i == 0 or args[i - 1] != "--verdicts")]
    j_iso, j = start([*plain, "--format", "json"], {k: v for k, v in os.environ.items() if k != "FLOOR_CHECK_TRACE"},
                     subprocess.PIPE)

p = subprocess.run([sys.executable, checker, *args], stdout=subprocess.PIPE, env=env, check=False)

# A run whose fixture was too large to copy is made now, alone.
if q_iso is not None and q is None:
    q = subprocess.Popen([sys.executable, checker, *q_iso.args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         stdin=subprocess.DEVNULL, env=q_iso.env, cwd=q_iso.cwd)
    q.wait()
if j_iso is not None and j is None:
    j = subprocess.Popen([sys.executable, checker, *j_iso.args], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                         stdin=subprocess.DEVNULL, env=j_iso.env, cwd=j_iso.cwd)

if "--verdicts" in args[:-1]:
    verdicts = v.read_text(encoding="utf-8") if v.is_file() else "<no file>"
as_json = None
if j is not None and j_iso is not None:
    out, _ = j.communicate()
    as_json = {"exit": j.returncode, "stdout": j_iso.back(out.decode("utf-8", "replace"))}
if q is not None and q_iso is not None and extra_v is not None:
    q.wait()
    second = {"exit": q.returncode,
              "verdicts": q_iso.back(extra_v.read_text(encoding="utf-8")) if extra_v.is_file() else "<no file>"}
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

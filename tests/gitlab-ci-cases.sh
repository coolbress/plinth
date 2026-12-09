#!/usr/bin/env bash
# gitlab/python-ci.yml, plinth's pipeline for GitLab.com (#353). Its job
# names and inputs are python-ci.yml's; its pinned tools, the commit types,
# the coverage requirements, the question to coverage about its source (#761),
# the changed-lines judge and the diff-size
# functions named below are the same text. Every job's script goes through
# bash -n and shellcheck; pr-title, deps, floor-check, diff-size and test are
# extracted and run here against fixtures with the tool downloads stubbed (uv
# too, for test), under GitLab's `set -eo pipefail`, so the rule tested is the
# rule shipped. lint, typecheck, build and secrets run here only failing, with
# uv and gitleaks stubbed, for the block a failed job ends with (#1101). GitLab itself never
# runs here: whether GitLab accepts the file is a run on GitLab.com,
# recorded on #353. floor-check installs its PyYAML from PyPI (#528), so
# those cases need network; the other downloads are stubbed.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
gl="$root/gitlab/python-ci.yml"
gh="$root/.github/workflows/python-ci.yml"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/gitlab-ci.XXXXXX")" || { echo "gitlab-ci-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$tmp"' EXIT
# The job's before_script makes PLINTH_TMP with a bare `mktemp -d` and never
# removes it: a runner discards it, this machine would keep one per job run
# (#575). run_job sends it inside $tmp and writes $mark into it; the last case
# looks for $mark where a bare `mktemp -d` lands, which on macOS 27 was
# measured not to be TMPDIR. Another process's tmp.* there has no $mark (#666).
caller_tmp="$(probe="$(mktemp -d)" && dirname "$probe" && rmdir "$probe")" || { echo "gitlab-ci-cases: could not make a temp folder" >&2; exit 1; }
mark="plinth-gitlab-ci-cases.${tmp##*/}"

# 3.11 for tomllib, as the image has; at most 3.14, the newest CPython whose
# PyYAML wheels floor-check pins by hash (#528). A newer one finds no pinned
# wheel: raise the pins in gitlab/python-ci.yml, then this bound.
python3 -c 'import sys; sys.exit(not ((3, 11) <= sys.version_info[:2] <= (3, 14)))' \
  || { echo "  FAIL  needs python3 3.11 to 3.14 (tomllib; floor-check's PyYAML wheels are pinned for those); got $(python3 --version 2>&1)"; exit 1; }

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  PASS  %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/        | /'; }

echo "-- the contract: python-ci.yml's names, pins and the shared text"
# Written out first: bash 3.2 misreads a quote in a heredoc inside $( ).
cat > "$tmp/contract.py" <<'PY'
import re, sys, textwrap
gh, gl = (open(p, encoding="utf-8").read() for p in sys.argv[1:3])
fails = []
# The web archetype is GitHub only (#604): its two jobs have no GitLab twin.
WEB_ONLY = {"migrations", "deploy-check"}
# The code-growth sensor is report-only and on GitHub alone in its first
# release (#705); a GitLab twin waits for its warnings to be seen there.
# web-audit (#709) belongs to the web archetype, which is GitHub only (#604).
GITHUB_ONLY = {"code-growth", "web-audit"}
gh_jobs = sorted(j for j in re.findall(r"^  ([a-z][a-z0-9-]*):\s*$", gh.split("\njobs:\n", 1)[1], re.M)
                 if j not in WEB_ONLY | GITHUB_ONLY)
spec, body = gl.split("\n---\n", 1)
gl_jobs = sorted(j for j in re.findall(r"^([a-z][a-z0-9-]*):\s*$", body, re.M)
                 if j not in ("workflow", "default", "variables", "stages", "include"))
if gh_jobs != gl_jobs:
    fails.append(f"jobs differ: python-ci.yml {gh_jobs}, gitlab {gl_jobs}")
call = gh.split("workflow_call:", 1)[1].split("\n    secrets:", 1)[0].split("\npermissions:", 1)[0]
gh_inputs = set(re.findall(r"^      ([a-z][a-z0-9-]*):\s*$", call, re.M))
gl_inputs = set(re.findall(r"^    ([a-z][a-z0-9-]*):\s*$", spec, re.M))
# GitLab Free has no required checks by name, so no list of them to pass;
# `web` turns on the two web-only jobs above.
NOT_ON_GITLAB = {"floor-check-required-checks", "web"}
if gh_inputs - NOT_ON_GITLAB != gl_inputs:
    fails.append(f"inputs differ: python-ci.yml {sorted(gh_inputs - NOT_ON_GITLAB)}, gitlab {sorted(gl_inputs)}")
for k in ("UV_VERSION", "UV_SHA256", "GITLEAKS_VERSION", "GITLEAKS_SHA256"):
    a = set(re.findall(rf"\b{k}: \"([^\"]+)\"", gh)); b = set(re.findall(rf"\b{k}: \"([^\"]+)\"", gl))
    if len(a) != 1 or a != b:
        fails.append(f"{k}: python-ci.yml {sorted(a)}, gitlab {sorted(b)}")
def heredocs(text, tag):
    return [textwrap.dedent(m) for m in re.findall(rf"<<'{tag}'[^\n]*\n(.*?)\n[ \t]*{tag}\n", text, re.S)]
for tag, mark in (("REQ", "coverage==7"), ("REQ", "diff-cover=="), ("PY", "diff-cover did not finish"),
                  ("PY", "run:source_pkgs"), ("PY", "build plan of a uv workspace"),
                  ("PY", 'FLOOR = {"critical"')):
    a = [h for h in heredocs(gh, tag) if mark in h]; b = [h for h in heredocs(gl, tag) if mark in h]
    if len(a) != 1 or len(b) != 1 or a[0] != b[0]:
        fails.append(f"the {tag} block holding {mark!r} differs ({len(a)} in python-ci.yml, {len(b)} in gitlab)")
def one(text, pattern):
    found = re.findall(pattern, text, re.M)
    return found[0].strip() if len(found) == 1 else f"<{len(found)} matches>"
for what, pattern in (("the commit types", r"types='([^']+)'"),
                      ("TEST", r"^\s*TEST = (re\.compile\(.*\))\s*$"),
                      ("EDGE", r"^\s*EDGE = (.*)$"), ("WRAP", r"^\s*WRAP = (.*)$")):
    a, b = one(gh, pattern), one(gl.split("\ndiff-size:", 1)[1] if what != "the commit types" else gl, pattern)
    if a != b or a.startswith("<"):
        fails.append(f"{what}: python-ci.yml {a!r}, gitlab {b!r}")
def marker(text):   # its lines, indentation aside
    body = text.split("MARKER = ", 1)[1].split("re.IGNORECASE)", 1)[0] if "MARKER = " in text else ""
    return [l.strip() for l in body.split("\n")]
a, b = marker(gh), marker(gl)
if not a or a != b:
    fails.append("MARKER differs")
def config(text):
    return set(re.findall(r'"([^"]+)"', text.split("CONFIG = {", 1)[1].split("}", 1)[0]))
if config(gh) - {"ruleset.json"} != config(gl):   # GitLab's wall is not a file
    fails.append(f"CONFIG: python-ci.yml {sorted(config(gh))}, gitlab {sorted(config(gl))}")
def func(text, name):
    lines = text.split("\n")
    a = next((i for i, l in enumerate(lines) if l.lstrip().startswith(f"def {name}(")), None)
    if a is None:
        return ""
    ind = len(lines[a]) - len(lines[a].lstrip())
    b = a + 1
    while b < len(lines) and (not lines[b].strip() or len(lines[b]) - len(lines[b].lstrip()) > ind):
        b += 1
    return textwrap.dedent("\n".join(lines[a:b])).rstrip()
def agent(text):   # the AGENT kinds and reasons (#657), indentation aside
    body = text.split("AGENT = (", 1)[1].split("\n\n", 1)[0] if "AGENT = (" in text else ""
    return [l.strip() for l in body.split("\n")]
a, b = agent(gh), agent(gl)
if not a or a != b:
    fails.append("AGENT differs")
for name in ("tool_table", "archetype", "markers", "shape", "named", "agent_what"):
    a, b = func(gh, name), func(gl, name)
    if not a or a != b:
        fails.append(f"the diff-size function {name} differs")
# The Python both pipelines run to name changes to the checks (#1127): one
# copy on each side, compared statement by statement (comments and layout
# aside). A statement on one side only, or one that differs, is listed here
# with why; any other is drift, and an entry that no longer differs is
# stale. An accidental difference that changes a verdict is fixed, not listed:
# the one found, a git call that failed passing on GitLab, was fixed first.
import ast, copy, difflib
def keyed(nodes):   # each statement by what it binds, so the key reads the same on Python 3.9 and 3.12
    out, seen = {}, {}
    for st in nodes:
        if isinstance(st, ast.Expr) and isinstance(st.value, ast.Constant) and isinstance(st.value.value, str):
            continue   # a docstring is a comment
        if isinstance(st, (ast.FunctionDef, ast.ClassDef)):
            k = "def " + st.name
        elif isinstance(st, ast.Assign):
            k = "= " + ", ".join(n.id for t in st.targets for n in ast.walk(t) if isinstance(n, ast.Name))
        elif isinstance(st, ast.For):
            k = "for " + ", ".join(n.id for n in ast.walk(st.target) if isinstance(n, ast.Name)) + " in " + ast.unparse(st.iter)
        else:
            k = type(st).__name__.lower() + " " + ast.unparse(st).split("\n")[0][:60]
        seen[k] = seen.get(k, 0) + 1
        out[k if seen[k] == 1 else f"{k} #{seen[k]}"] = st
    return out
def bare(st):   # a compound statement's own line, its bodies aside
    c = copy.copy(st)
    for f in ("body", "orelse", "handlers", "finalbody"):
        if hasattr(c, f):
            setattr(c, f, [])
    return ast.dump(c)
def drift(a, b, path, used):
    """The differences between two statement lists that INTENDED does not
    list. Two compound statements that differ are compared one level down,
    so a listed difference inside one never covers the rest of it."""
    out = []
    ka, kb = keyed(a), keyed(b)
    # The statements both have run in the same order: one that moved is
    # drift even when it reads the same, and a listed difference never
    # covers a move.
    sa, sb = [k for k in ka if k in kb], [k for k in kb if k in ka]
    if sa != sb:
        kept = set()
        for m in difflib.SequenceMatcher(None, sa, sb, autojunk=False).get_matching_blocks():
            kept.update(sa[m.a:m.a + m.size])
        out += [(path + k, "moved") for k in sa if k not in kept]
    for k in list(ka) + [k for k in kb if k not in ka]:
        x, y, where = ka.get(k), kb.get(k), path + k
        if x is not None and y is not None and ast.dump(x) == ast.dump(y):
            continue
        if where in INTENDED:
            used.add(where); continue
        if where in SET_ASIDE and x is not None and y is not None:
            used.add(where)
            term = ast.parse(SET_ASIDE[where][0], mode="eval").body
            v = getattr(x, "value", None)
            if not (isinstance(v, ast.BinOp) and isinstance(v.op, ast.Add) and ast.dump(v.right) == ast.dump(term)):
                out.append((where, f"python-ci.yml's line does not end in `+ {SET_ASIDE[where][0]}`"))
            else:
                c = copy.copy(x); c.value = v.left
                if ast.dump(c) != ast.dump(y):
                    out.append((where, "differs beyond its set-aside term"))
            continue
        if x is not None and y is not None and type(x) is type(y) and hasattr(x, "body"):
            if bare(x) != bare(y):
                out.append((where + " (its own line)", "differs"))
            for f, label in (("body", "> "), ("orelse", "else > "), ("finalbody", "finally > ")):
                out += drift(getattr(x, f, []), getattr(y, f, []), f"{where} {label}", used)
            hx, hy = getattr(x, "handlers", []), getattr(y, "handlers", [])
            for n in range(max(len(hx), len(hy))):   # each except, by place: its own line, then its body
                h, g = (hx[n] if n < len(hx) else None), (hy[n] if n < len(hy) else None)
                at = f"{where} except #{n + 1}"
                if h is None or g is None:
                    out.append((at, "python-ci.yml only" if g is None else "gitlab only"))
                elif ast.dump(h) != ast.dump(g):
                    if bare(h) != bare(g):
                        out.append((at + " (its own line)", "differs"))
                    out += drift(h.body, g.body, at + " > ", used)
            continue
        out.append((where, "python-ci.yml only" if y is None else "gitlab only" if x is None else "differs"))
    return out
def compared(text, run_step):
    if run_step:   # a `shell: python` step: its run block
        part = text.split(f"- name: {run_step}\n", 1)[1].split("run: |\n", 1)[1]
        lines = []
        for l in part.split("\n"):
            if l.strip() and not l.startswith(" " * 10):
                break
            lines.append(l)
        return textwrap.dedent("\n".join(lines))
    found = [h for h in heredocs(text, "PY") if "changes to the checks" in h]
    return found[0] if len(found) == 1 else ""
INTENDED = {   # key: why the two differ on purpose
    "import import json, os, re, subprocess, sys": "GitHub hands the listed changes to the approval step as JSON",
    "import import os, re, subprocess, sys": "GitLab has no approval step, so no JSON",
    "= MORE": "GitHub's failure block links its check; GitLab's shell verdict() does that",
    "def block": "GitHub ends its log with the check's block; GitLab's shell verdict() does that",
    "= HOW": "GitHub's warning annotation links how to name a path; a GitLab log line has no annotation",
    "def fit": "a GitHub annotation is cut to 300 characters; a GitLab log line is not",
    "= base, head": "GitHub reads them itself and may get none; GitLab's shell has stopped before this off a merge request",
    "= summary": "GitHub writes a job summary; GitLab has none",
    "def emit": "GitHub writes a job summary; GitLab has none",
    "if if not base or not head:": "GitHub reports a push here; GitLab's shell has stopped before this off a merge request",
    "= CONFIG": "ruleset.json is GitHub's wall; GitLab's wall is not a file",
    "= WEB": "the web archetype is GitHub only (#604)",
    "= ACCESS": "the web archetype is GitHub only (#604)",
    "def web_what": "the web archetype is GitHub only (#604); the archetype: line it starts with is in GitLab's what()",
    "def public_names": "the web archetype's public routes are GitHub only (#604)",
    "= PUBLIC": "the web archetype's public routes are GitHub only (#604)",
    "def routes": "the web archetype's public routes are GitHub only (#604)",
    "def command_safe": "a GitHub warning must not start another workflow command",
    "def flat": "a GitLab log line must not start another line",
    # Inside the statements both share, one level down:
    "def git > if if r.returncode != 0: > = unreadable": "GitHub's measure step leaves a file when the diff could not be computed; GitLab's shell knows it itself",
    "def git > if if r.returncode != 0: > if if os.environ.get('MEASURE') == 'failure' and os.path.isfile": "GitHub says not yet confirmed here; GitLab's shell says it after the comparison",
    "def git > if if r.returncode != 0: > expr block(f'changes to the checks, git {args[0]} failed (base {b": "GitHub's failure block; GitLab's shell says the fail line from the reason file",
    "def git > if if r.returncode != 0: > with with open(os.environ['UNREAD'], 'w', encoding='utf-8') as f:": "GitLab writes the reason for its shell's fail line; GitHub ends the step itself",
    "def what > if if new.startswith('.github/workflows/') or old.startswith('.": "GitHub's workflow kind; GitLab's is its pipeline definition",
    "def what > = web": "the web archetype's rows are GitHub only (#604)",
    "def what > if if web:": "the web archetype's rows are GitHub only (#604)",
    "def what > if if pipeline(new) or pipeline(old):": "GitLab's pipeline definition stands where GitHub's workflows do",
    "def what > if if ANSWERS in (name, old.rsplit('/', 1)[-1]) and (status in ": "the archetype: line: GitLab checks it here, GitHub first thing in web_what(), in the same order",
    "while while i < len(fields) and fields[i]: > if if whys: > expr found.append((new if status != 'D' else old, old, '; '.join(": "GitHub keeps the kinds an admin approves, for its approval step",
    "def pipeline": "GitLab's pipeline definition (.gitlab-ci.yml, .gitlab/ci/) stands where GitHub's workflows do",
    "def cell": "GitHub's job summary is a Markdown table; GitLab has none",
    "if if os.environ.get('CHANGES_FILE'):": "GitHub hands the listed changes to the approval step",
    "= rows, unnamed": "GitHub also builds the summary's rows",
    "= unnamed": "GitLab counts only",
    "for path, old, why, _ in found": "GitHub writes annotations and summary rows",
    "for path, old, why in found": "GitLab writes log lines",
    "if if found:": "GitHub's summary table",
    "if if unnamed:": "GitHub's summary says it, GitLab's log does",
    "if if os.environ.get('TRUNCATED') == 'true':": "GitLab cuts the description at 2700 characters; GitHub does not",
}
# A statement both have that differs by one term only: python-ci.yml's line
# ends in `+ <term>`, and without it equals gitlab's, so the term is all the
# reason covers (#1397). key: (the term, why)
SET_ASIDE = {
    "while while i < len(fields) and fields[i]: > = whys":
        ("routes(status, old, new)", "GitHub adds the web archetype's public routes (#604)"),
}
a = ast.parse(compared(gh, "Name changes to the checks the description does not")).body
b = ast.parse(compared(gl, None)).body
if len(a) < 20 or len(b) < 20:
    fails.append(f"changes to the checks: the Python was not found ({len(a)} statements in python-ci.yml, {len(b)} in gitlab)")
else:
    used = set()
    for where, side in drift(a, b, "", used):
        fails.append(f"changes to the checks: `{where}` ({side}) is drift: make the two equal, or list it in INTENDED with why")
    for k in sorted((set(INTENDED) | set(SET_ASIDE)) - used):
        fails.append(f"changes to the checks: `{k}` is listed but is not a difference: take it off INTENDED or SET_ASIDE")
if not re.search(r"^  image: [^\s@]+@sha256:[0-9a-f]{64}$", gl, re.M):
    fails.append("the image is not pinned by digest")
if not re.search(r'OSV_SCANNER_SHA256: "[0-9a-f]{64}"', gl) or "sha256sum -c" not in gl.split("plinth_osv()", 1)[1].split("\n      }\n", 1)[0]:
    fails.append("osv-scanner is not checked against a SHA-256")
print("\n".join(fails)); sys.exit(1 if fails else 0)
PY
if out="$(python3 "$tmp/contract.py" "$gh" "$gl" 2>&1)"; then ok "job names, inputs, pins and the shared text match python-ci.yml"; else bad "gitlab/python-ci.yml drifted from python-ci.yml" "$out"; fi
# pr-title's description check (#782) finds the closing line as GitHub's
# decision does: those definitions are scripts/closing-references.py's text.
cat > "$tmp/closing.py" <<'PY'
import re, sys, textwrap
py = open(sys.argv[1], encoding="utf-8").read()
job = open(sys.argv[2], encoding="utf-8").read().split("\npr-title:", 1)[1]
gl = textwrap.dedent(job.split("<<'PY'", 1)[1].split("\n", 1)[1].split("\n      PY\n", 1)[0])
def block(text, start):
    lines = text.split("\n")
    a = next((i for i, l in enumerate(lines) if l.startswith(start)), None)
    if a is None:
        return ""
    b = a + 1
    while b < len(lines) and (not lines[b].strip() or lines[b][0] in " )"):
        b += 1
    return "\n".join(lines[a:b]).rstrip()
import os
names = ("LINK_LINE = ", "TRAILER = ", "def closing_position(", "def own_paragraph(", "def excerpt(")
if os.environ.get("FIELDS"):
    names = ("COMMENT = ", "FENCE = ", "HEADING = ", "CHECKED = ", "REVIEW = ", "ENDING = ", "KINDS = ", "REVIEW_FORM = ", "HOW = ",
             "def unfenced(", "def bare(", "def checked_text(", "def review_values(", "def review_filled(", "def field_lines(",
             "CODE_SPAN = ", "LINKS = ", "BARE = ", "def unknown_numbers(", "VOICE = ", "VOICE_HOW = ", "def voice_lines(")
fails = [s for s in names if not block(py, s) or block(py, s) != block(gl, s)]
print("\n".join(f"{s.strip()} differs from {sys.argv[1].rsplit('/', 1)[-1]}" for s in fails)); sys.exit(1 if fails else 0)
PY
if out="$(python3 "$tmp/closing.py" "$root/scripts/closing-references.py" "$gl" 2>&1)"; then ok "pr-title finds the closing line with closing-references.py's own definitions"
else bad "pr-title's closing-line definitions drifted from scripts/closing-references.py" "$out"; fi
# ... and reads the two fields (#810) with scripts/description-fields.py's text.
if out="$(FIELDS=1 python3 "$tmp/closing.py" "$root/scripts/description-fields.py" "$gl" 2>&1)"; then ok "pr-title reads the two fields with description-fields.py's own definitions"
else bad "pr-title's field definitions drifted from scripts/description-fields.py" "$out"; fi

# A job's script, after the shared helpers: `.plinth`'s before_script, the
# overrides given, then the job's script block.
extract() { # <job> -> its `- |` block under script: (before_script: for .plinth), dedented
  python3 - "$gl" "$1" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
job = sys.argv[2]
at = lines.index(f"{job}:")
key = "  before_script:" if job == ".plinth" else "  script:"
i = next(j for j in range(at + 1, len(lines)) if lines[j] == key)
assert lines[i + 1] == "    - |", lines[i + 1]
for l in lines[i + 2:]:
    if l.strip() and not l.startswith("      "):
        break
    print(l[6:])
PY
}
extract .plinth > "$tmp/helpers.sh" || { bad "the shared helpers were not found"; exit 1; }
for job in lint typecheck test secrets pr-title deps diff-size build floor-check; do
  extract "$job" > "$tmp/$job.sh" 2>/dev/null || { bad "$job: no script block found"; continue; }
  if out="$(cat "$tmp/helpers.sh" "$tmp/$job.sh" | bash -n 2>&1)"; then ok "$job: the script parses (bash -n)"
  else bad "$job: the script does not parse" "$out"; fi
  # SC2034: the helpers set plinth_last for the jobs that read it.
  if ! command -v shellcheck >/dev/null; then bad "$job: shellcheck not found (brew install shellcheck, apt-get install shellcheck)"
  elif out="$(cat "$tmp/helpers.sh" "$tmp/$job.sh" | shellcheck -s bash -S warning -e SC2034 - 2>&1)"; then ok "$job: shellcheck"
  else bad "$job: shellcheck" "$out"; fi
done

mkdir -p "$tmp/bin" "$tmp/job-tmp"
# GNU mktemp reads TMPDIR, macOS's did not: a bare `mktemp -d` gets a template.
printf '#!/usr/bin/env bash\n[ "$*" = -d ] && set -- -d "$TMPDIR/tmp.XXXXXXXXXX"\nexec %q "$@"\n' "$(command -v mktemp)" > "$tmp/bin/mktemp"
chmod +x "$tmp/bin/mktemp"
# <seconds> <command>...: runs the command in a process group of its own and
# kills the whole group at <seconds> (exit 142). Killing bash alone left the
# job's python3 running with the output pipe open, and the case never ended.
limit() {
  perl -e 'my $t = shift; my $pid = fork; die "fork: $!" unless defined $pid;
    if (!$pid) { setpgrp(0, 0); exec @ARGV or exit 127 }
    $SIG{ALRM} = sub { kill "KILL", -$pid; waitpid($pid, 0); exit 142 };
    alarm $t; waitpid($pid, 0); exit($? & 127 ? 128 + ($? & 127) : $? >> 8)' "$@"
}
# Runs a job in the current directory with the downloads stubbed; sets $out
# and $rc. JOB_LIMIT=<seconds> kills it then (exit 142), so a hang fails a case.
run_job() { # <job>
  rc=0
  out="$( { cat "$tmp/helpers.sh"; echo ": > \"\$PLINTH_TMP/$mark\"; plinth_uv() { :; }; plinth_osv() { :; }; plinth_gitleaks() { :; }"; cat "$tmp/$1.sh"; } \
    | CI_JOB_NAME="${CI_JOB_NAME:-$1}" PATH="$tmp/bin:$PATH" TMPDIR="$tmp/job-tmp" limit "${JOB_LIMIT:-600}" bash -eo pipefail 2>&1)" || rc=$?
}
expect() { # <label> <rc> <pattern in out>...
  local label="$1" want="$2"; shift 2
  local p miss=""
  for p in "$@"; do printf '%s' "$out" | grep -qF -- "$p" || miss="$miss missing: $p;"; done
  if [ "$rc" = "$want" ] && [ -z "$miss" ]; then ok "$label"; else bad "$label (exit $rc, wanted $want;$miss)" "$out"; fi
}
# <label> <job> <failed: start> <next: start> [<more: start>]: the log's last
# three lines. Without a readable include line the link is at main, saying so.
ends() {
  local more="${5:-https://github.com/coolbress/plinth/blob/main/docs/reference/required-checks.md#ci--$2 (main: no include line}" t
  t="$(printf '%s\n' "$out" | tail -n 3)"
  case "$t" in "failed: $3"*$'\n'"next: $4"*$'\n'"more: $more"*) ok "$1" ;; *) bad "$1 (exit $rc)" "$out" ;; esac
}
refuse() { # <label> <pattern that must not be in out>
  if printf '%s' "$out" | grep -qF -- "$2"; then bad "$1" "$out"; else ok "$1"; fi
}

echo "-- pr-title"
# The merge request's commits (#800): a repository whose branch is one
# commit with no closing keyword above the merge base, unless a case adds one.
crepo="$tmp/pr-commits"; mkdir -p "$crepo"
git -C "$crepo" init -q -b main; git -C "$crepo" config user.email t@example.com; git -C "$crepo" config user.name t
git -C "$crepo" config commit.gpgsign false; git -C "$crepo" remote add origin "$crepo"
git -C "$crepo" commit -q --allow-empty -m "chore: the base, which fixes #90 on main already"; cbase="$(git -C "$crepo" rev-parse HEAD)"
git -C "$crepo" commit -q --allow-empty -m "docs: a page" -m "The pin moves to v1.5.3."; cplain="$(git -C "$crepo" rev-parse HEAD)"
chead="$cplain"
commit() { # <message>...: a commit on top of the plain branch head; chead is it
  git -C "$crepo" checkout -q --detach "$cplain"
  local m args=(); for m in "$@"; do args+=(-m "$m"); done
  git -C "$crepo" commit -q --allow-empty "${args[@]}"; chead="$(git -C "$crepo" rev-parse HEAD)"
}
title() { CI_MERGE_REQUEST_TITLE="$1" CI_MERGE_REQUEST_DESCRIPTION="" GIT_DIR="$crepo/.git" CI_MERGE_REQUEST_DIFF_BASE_SHA="$cbase" CI_COMMIT_SHA="$cplain" run_job pr-title; }
title "feat: add a thing";            expect "a Conventional Commits title passes" 0 "pass: MR title follows the convention"
title "Draft: fix(cli): exit code";   expect "a draft prefix is left out" 0 "pass: MR title follows the convention"
title "[Draft] docs: a page";         expect "a [Draft] prefix is left out" 0 "pass: MR title follows the convention"
title "research: a corpus note";      expect "an invented type fails" 1 "fail: MR title, it is not Conventional Commits"
title "Draft: research: a note";      expect "a draft with an invented type fails" 1 "fail: MR title"
title "fix: x (#12)";                 expect "a trailing (#N) passes: GitLab's squash adds no number" 0 "pass: MR title"
title "";                             expect "not a merge request: a pass that says so" 0 "pass: MR title, does not apply"
# A merge request's Revert, titled by GitLab (#839).
form='Revert "type(scope): summary"'
title 'Revert "feat(x): y"';          expect "a revert of a valid title passes" 0 "pass: MR title follows the convention"
title 'Revert "Revert "feat: y""';    expect "a revert of a revert of a valid title passes" 0 "pass: MR title follows the convention"
title 'Draft: Revert "feat: y"';      expect "a draft prefix before a revert is left out" 0 "pass: MR title follows the convention"
title 'Revert "fix: x (#12)"';        expect "a revert of a title ending in (#N) passes, as that title does here" 0 "pass: MR title follows the convention"
title 'Revert "fix stuff"';           expect "a revert of an invalid title fails, naming the form that passes" 1 "fail: MR title, it is not Conventional Commits" "$form"
title 'Revert "Revert "fix stuff""';  expect "a revert of a revert of an invalid title fails" 1 "fail: MR title" "$form"
title 'Revert ""';                    expect "an empty revert fails" 1 "fail: MR title" "$form"
title 'Revert "feat: y';              expect "no closing quote fails" 1 "fail: MR title" "$form"
title 'Revert "feat: y" and more';    expect "words after the closing quote fail" 1 "fail: MR title" "$form"
title 'fix stuff';                    expect "a plain title that fails" 1 "fail: MR title"
refuse "... does not offer the revert form" "$form"
CI_OPEN_MERGE_REQUESTS='g/p!3' run_job pr-title
expect "a branch pipeline while a merge request is open fails, it is not a pass" 1 "fail: MR title, this is a branch pipeline while merge request g/p!3 is open"
expect "... and says so for the description too" 1 "fail: MR description, this is a branch pipeline while merge request g/p!3 is open"

echo "-- pr-title: the description (#782)"
# A fake curl for the merge request API: it logs its arguments and serves
# $STUB_MR, or fails when there is none.
cat > "$tmp/bin/curl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$tmp_curl_log"
out=""; url=""; while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; https://*) url="$1"; shift ;; *) shift ;; esac; done
# The newest issue and merge request (#826): $STUB_ISSUES and $STUB_MRS,
# this project's #40 and !41 unless a case sets one to `fail`.
case "$url" in
  */issues\?*) body='[{"iid": 40}]'; [ -z "${STUB_ISSUES:-}" ] || body="$STUB_ISSUES" ;;
  */merge_requests\?*) body='[{"iid": 41}]'; [ -z "${STUB_MRS:-}" ] || body="$STUB_MRS" ;;
  *) body="${STUB_MR:-fail}" ;;
esac
[ "$body" != fail ] || { echo "curl: (22) The requested URL returned error: 403" >&2; exit 22; }
printf '%s' "$body" > "$out"
SH
chmod +x "$tmp/bin/curl"
export tmp_curl_log="$tmp/curl.log"
what=$'## What and why\n\nThe pin moves to v1.5.3.'
by='Assisted-by: Claude:claude-opus-5-5'
desc() { # <description> [truncated]: a merge request pipeline of g/p !4
  : > "$tmp_curl_log"
  CI_MERGE_REQUEST_TITLE="${TITLE:-docs: a page}" CI_MERGE_REQUEST_DESCRIPTION="$1" CI_MERGE_REQUEST_DESCRIPTION_IS_TRUNCATED="${2:-false}" \
    CI_PROJECT_PATH=g/p CI_PROJECT_ID=9 CI_MERGE_REQUEST_IID=4 CI_API_V4_URL=https://gitlab.example/api/v4 CI_JOB_TOKEN=jt \
    CI_SERVER_HOST=gitlab.example GIT_DIR="$crepo/.git" CI_MERGE_REQUEST_DIFF_BASE_SHA="${BASE-$cbase}" CI_COMMIT_SHA="$chead" \
    run_job pr-title
}
desc "$what It is the second of the two fixes #65 decided to land."$'\n\n'"$by"
expect "\"the two fixes #65 decided\" fails, the line quoted" 1 "fail: MR description, merging it would close" \
  "FAIL  #65: GitLab's default closing pattern closes it" "line 3: " "the two fixes #65 decided"
refuse "... with no not yet confirmed line beside the fail" "not yet confirmed: MR description, no closing keyword"
desc "$what"$'\n\nCloses #12\n\n'"$by"
expect "a closing line alone: the job passes, and says GitLab's own list was not read" 0 \
  "pass: MR title" "not yet confirmed: MR description" "the closing line names #12"
refuse "... and never a pass line for the description" "pass: MR description"
desc "$what"$'\n\nPart of #12\n\n'"$by"
expect "\`Part of #12\` alone: the job passes" 0 "not yet confirmed: MR description"
desc "$what The two fixes that #65 decided land here."$'\n\nPart of #65\n\n'"$by"
expect "the reworded sentence passes" 0 "not yet confirmed: MR description"
desc "$what This also closes #65, in passing."$'\n\nCloses #12\n\n'"$by"
expect "a sentence closing #65 beside a closing line for #12 fails" 1 "FAIL  #65" "This also closes #65"
refuse "... and #12 on the closing line is not named as a fail" "FAIL  #12"
for k in Closing Fixing Resolving Implements "fixes issue" "Closes:"; do
  desc "$what The change $k #7 at last."$'\n\n'"$by"
  expect "GitLab's keyword form \"$k #7\" in a sentence fails" 1 "FAIL  #7"
done
desc "$what It fixes other/proj#8 and https://gitlab.example/g/q/-/issues/9 too."$'\n\n'"$by"
expect "another project's issue, by path and by URL, fails" 1 "FAIL  other/proj#8" "FAIL  g/q#9"
desc "$what The prose fixes GL-65 in passing."$'\n\n'"$by"
expect "GitLab's GL-N reference in a sentence fails, as this project's issue" 1 "FAIL  #65"
desc "$what The prose fixes [issue:65] and closes [issue:other/proj/8] in passing."$'\n\n'"$by"
expect "GitLab's [issue:N] and [issue:path/N] references fail" 1 "FAIL  #65" "FAIL  other/proj#8"
desc "$what It resolves https://gitlab.example/g/q/-/issues/incident/9 as well."$'\n\n'"$by"
expect "an incident URL fails" 1 "FAIL  g/q#9"
desc "$what"$'\n\nCloses #65, fixes #66\n\n'"$by"
expect "a closing line with a keyword before each issue names both" 0 "the closing line names #65, #66"
desc "$what"$'\n\nCloses #65 and fixes GL-66.\n\n'"$by"
expect "... and with \`and\`, a GL- reference and a full stop" 0 "the closing line names #65, #66"
desc "$what The prose fixes #65 in passing."$'\n\nCloses https://gitlab.other/g/p/-/issues/65\n\n'"$by"
expect "a closing line naming another instance's issue at the same path does not name this one" 1 "FAIL  #65"
desc "$what The prose fixes #65 in passing."$'\n\nCloses https://gitlab.example/g/p/-/issues/65\n\n'"$by"
expect "a closing line naming this instance's issue by URL names it" 0 "the closing line names #65"
# 46 s at 20 references before the separator was atomic, over 60 s at 22:
# a regression here stalls this file until CI's job timeout fails it.
desc "$what"$'\n\nCloses '"$(for i in $(seq 1 40); do printf '#%d ' "$i"; done)"$'in this change.\n\n'"$by"
expect "\`Closes\` and 40 issues followed by prose: no backtracking, each issue reported" 1 "FAIL  #1:" "FAIL  #40:"
desc "$what CLOSES #7 is not GitLab's: its keywords are case sensitive."$'\n\n'"$by"
expect "an upper-case keyword, which GitLab's default pattern does not match, passes" 0 "not yet confirmed: MR description"
desc "$what"$'\n\nCloses #12\n\nMore text after it.\n\n'"$by"
expect "a closing line with text below it fails and says to move it" 1 "is a closing line with text below it" "move it directly above the attribution"
desc "$what"$'\n\nCloses #12, #13 and #14\n\n'"$by"
expect "a closing line chaining three issues names all three" 0 "the closing line names #12, #13, #14"
grep -qF -- "/merge_requests/4" "$tmp_curl_log" && bad "a whole description still called the API" "$(cat "$tmp_curl_log")" || ok "a whole description is not fetched again"
STUB_MR="$(python3 -c 'import json,sys; print(json.dumps({"description": sys.argv[1]}))' "$what"$'\n\nCut here, but further on it fixes #66 too.\n\n'"$by")" \
  desc "${what:0:20}" true
expect "a truncated variable: the description is read whole from the API, and judged on that" 1 "FAIL  #66"
grep -qF -- "--header JOB-TOKEN: jt https://gitlab.example/api/v4/projects/9/merge_requests/4" "$tmp_curl_log" \
  && ok "... with the job token, from this merge request" || bad "the API call is not the one expected" "$(cat "$tmp_curl_log")"
: > "$tmp_curl_log"
STUB_MR='{"description": "fine"}' CI_MERGE_REQUEST_TITLE="docs: a page" CI_MERGE_REQUEST_DESCRIPTION="cut" CI_MERGE_REQUEST_DESCRIPTION_IS_TRUNCATED=true \
  CI_PROJECT_PATH=fork/p CI_PROJECT_ID=10 CI_MERGE_REQUEST_PROJECT_ID=20 CI_MERGE_REQUEST_PROJECT_PATH=g/p CI_MERGE_REQUEST_IID=4 \
  CI_API_V4_URL=https://gitlab.example/api/v4 CI_JOB_TOKEN=jt run_job pr-title
grep -qF -- "https://gitlab.example/api/v4/projects/20/merge_requests/4" "$tmp_curl_log" \
  && ok "a fork's pipeline reads the merge request from the merge request's project, not the fork" \
  || bad "a fork's pipeline asked the wrong project" "$(cat "$tmp_curl_log")"
desc "${what:0:20}" true
expect "a truncated variable and an API that does not answer: fails, not a pass" 1 "fail: MR description, it could not be read"
STUB_MR='{"title": "no description key"}' desc "${what:0:20}" true
expect "an API answer without a description fails" 1 "fail: MR description, it could not be read"

echo "-- pr-title: what the person checked and which review ran (#810): a warning, never a red"
checked=$'## What I checked myself\n\nOpened the preview: the new heading shows, and `make check` printed 12 passed.'
fields() { desc "$what"$'\n\n'"$1"$'\n\n'"$2"$'\n\nPart of #12\n\n'"$by"; }
fields "$checked" 'Review: fresh-context'
expect "filled: two pass lines, the job passes" 0 "pass: MR description, says what the person checked themselves" "pass: MR description, says which review ran"
refuse "... and no warning for either field" "does not say"
fields $'## What I checked myself\n\nSkipped: a typo fix in a comment, nothing to open.' 'Review: none (a one-word typo)'
expect "Skipped: <reason> and none (<reason>): two pass lines" 0 "pass: MR description, says what the person checked themselves" "pass: MR description, says which review ran"
refuse "... and no warning" "does not say"
fields $'## What I checked myself\n\n<!-- What you ran, opened or read, and what you saw. -->' ''
expect "empty: warns for both, says how to fill or skip, and the job passes" 0 \
  "not yet confirmed: MR description says what was checked. Why" "Skipped: <reason>" \
  "not yet confirmed: MR description names its review. Why" "none (<reason>)"
fields $'## What I checked myself\n\nDone.' 'Review: done'
expect "bare \"done\" in both: warns for both, and the job passes" 0 \
  "says what was checked. Why: its \`What I checked myself\` section says only \"Done.\"" \
  "names its review. Why: its \`Review:\` line says \"done\""
fields $'## What I checked myself\n\n- [x] done' 'Review: fresh-context | third-party (<name>) | same-session (not independent) | none (<reason>)'
expect "\"- [x] done\" and the form's four answers copied: warns for both, and the job passes" 0 \
  "says only \"- [x] done\"" "line says \"fresh-context | thir\""
fields $'## What I checked myself:\n\nRan make check: 12 passed.' 'Review: third-party (Codex)'
expect "a heading with a colon and a named third-party review: two pass lines" 0 "pass: MR description, says what the person checked themselves" "pass: MR description, says which review ran"
desc "$what It is the second of the two fixes #65 decided."$'\n\n'"$checked"$'\n\nReview: fresh-context\n\n'"$by"
expect "a red closing check still writes the fields' lines" 1 "fail: MR description, merging it would close" "pass: MR description, says which review ran"
# Who did the work, narrated (#1498): the same warning on a merge request, never a red.
fields "$checked"$'\n\nThe merging session ran it.' 'Review: fresh-context'
expect "\"merging session\": warns naming it, and the job passes" 0 \
  "not yet confirmed: MR description says who did the work (\"merging session\")" "issue-tracker.md#what-a-record-has-to-carry"
fields "$checked"$'\n\nDecided 2026-12-08: the check stays advisory; a trading session is a product term.' 'Review: fresh-context'
expect "a dated decision and \"session\" alone: the job passes" 0 "pass: MR description, says which review ran"
refuse "... and no warning about who did the work" "says who did the work"
desc "${what:0:20}" true
refuse "an unread description writes no field line" "says which review ran"

echo "-- pr-title: a bare #N or !N above the highest number of its kind (#826): a warning, never a red"
numbers() { fields "$checked" 'Review: fresh-context'; desc "$what $1"$'\n\n'"$checked"$'\n\nReview: fresh-context\n\nPart of #12\n\n'"$by"; }
numbers "It follows #457 and !300, as #457 said."
expect "a bare #457 above issue #40 and !300 above merge request !41: the job passes, one line each" 0 \
  "not yet confirmed: MR description's #457 links to something. Why: it is above the highest issue number here (#40)" "group/project#N" \
  "not yet confirmed: MR description's !300 links to something. Why: it is above the highest merge request number here (!41)" "group/project!N"
[ "$(printf '%s' "$out" | grep -c '#457 links to something')" = 1 ] && ok "... #457 once, though named twice" || bad "#457 is not named once" "$out"
grep -qF -- "https://gitlab.example/api/v4/projects/9/issues?" "$tmp_curl_log" && grep -qF -- "https://gitlab.example/api/v4/projects/9/merge_requests?" "$tmp_curl_log" \
  && grep -qF -- "JOB-TOKEN: jt" "$tmp_curl_log" && ok "... both read with the job token, from this project" || bad "the highest numbers were not asked as expected" "$(cat "$tmp_curl_log")"
numbers "It follows #41 and !40: the counts are apart."
expect "#41 above the issues but !40 under the merge requests: only #41" 0 "#41 links to something. Why: it is above the highest issue number here (#40)"
refuse "... and nothing for !40" "!40 is above"
STUB_MRS='[]' numbers "It follows !4, this merge request, which the newest list may not show yet."
refuse "this merge request's own !4 is never above" "!4 is above"
numbers "It follows group/project#457, other/proj!300 and proj#457."
refuse "group/project#N, group/project!N and project#N: no line" "is above the highest"
numbers "Run \`glab issue view #457\`."$'\n\n```\nsee !300\n```'
refuse "a code span and a fenced block: no line" "is above the highest"
numbers "See [#457](https://gitlab.example/g/q/-/issues/457) and https://gitlab.example/g/q/-/merge_requests/300#note_1."
refuse "a link's text and a URL: no line" "is above the highest"
numbers "It follows #40 and !41, and nothing more!"
refuse "the highest numbers themselves: no line" "is above the highest"
STUB_ISSUES=fail numbers "It follows #457 and !300."
expect "the issues cannot be read: the job passes, one line says why" 0 "bare #N not checked: the highest issue number could not be read" \
  "!300 links to something. Why: it is above the highest merge request number here (!41)"
refuse "... and nothing is said about #457" "#457 is above"
STUB_ISSUES=fail STUB_MRS='{"message": "403 Forbidden"}' numbers "It follows #457 and !300."
expect "neither can be read: the job passes" 0 "bare #N not checked" "bare !N not checked: the highest merge request number could not be read"
refuse "... and nothing is warned" "is above the highest"

echo "-- pr-title: closing chains led by a link, the title and the commit messages (#800)"
desc "$what This closes https://gitlab.example/g/p/-/merge_requests/3 and #7 as well."$'\n\n'"$by"
expect "a closing keyword before a merge request URL, then \`and\` and an issue, fails, naming the issue" 1 \
  "FAIL  #7: GitLab's default closing pattern closes it" "line 3: " "closes https://gitlab.example/g/p/-/merge_requests/3 and #7"
refuse "... and the merge request URL is not read as an issue" "FAIL  g/p#3"
refuse "... nor as #3" "FAIL  #3"
desc "$what It fixes https://gitlab.example/g/p/-/merge_requests/3, https://gitlab.example/g/q/-/issues/9, #8."$'\n\n'"$by"
expect "a link-led chain by commas: the issue URL and the issue after it both fail" 1 "FAIL  g/q#9" "FAIL  #8"
desc "$what It fixes https://example.com/page#3 for the reader."$'\n\n'"$by"
expect "a closing keyword before a page link with a #3 anchor closes nothing" 0 "not yet confirmed: MR description"
desc "$what It resolves https://gitlab.example/g/q/-/issues/9."$'\n\n'"$by"
expect "an issue URL ending a sentence (the full stop is not the link's) fails" 1 "FAIL  g/q#9"
desc "$what"$'\n\nCloses https://gitlab.example/g/p/-/merge_requests/3 and #12\n\n'"$by"
expect "a closing line led by a merge request URL names the issue after it" 0 "the closing line names #12"
TITLE="fix: resolve #31 on start-up" desc "$what"$'\n\n'"$by"
expect "a title whose keyword stands before an issue fails, quoting the title" 1 "FAIL  #31" "the title: fix: resolve #31 on start-up"
TITLE='Revert "fix: resolve #31 on start-up"' desc "$what"$'\n\n'"$by"
expect "a revert title whose keyword stands before an issue fails too (#839)" 1 "FAIL  #31"
TITLE="fix: resolve #31 on start-up" desc "$what"$'\n\nCloses #31\n\n'"$by"
expect "... and passes when the closing line names that issue" 0 "the closing line names #31"
desc "$what"$'\n\n'"$by"
expect "a commit message with no closing keyword: the result is the description's" 0 "not yet confirmed: MR description" "or 1 commit message(s)"
refuse "... the base's own message (fixes #90, below the merge base) is not read" "FAIL  #90"
commit "fix(cli): exit code" "Fixes #21 at last, by checking the code."
fsha="$(git -C "$crepo" rev-parse --short=12 HEAD)"
desc "$what"$'\n\n'"$by"
expect "a commit message with a closing keyword before an issue fails, quoting the commit and the line" 1 \
  "FAIL  #21: GitLab's default closing pattern closes it" "commit $fsha (\"fix(cli): exit code\"), line 3: Fixes #21 at last" \
  "fail: MR description, merging it would close" "git rebase -i"
desc "$what"$'\n\nCloses #21\n\n'"$by"
expect "... and passes when the description's closing line names that issue" 0 "the closing line names #21" "or 2 commit message(s)"
commit "fix(cli): exit code" "Fixes #21 at last."
c1="$chead"; commit "docs: a page"; git -C "$crepo" checkout -q --detach "$c1"; git -C "$crepo" commit -q --allow-empty -m "docs: a page"; chead="$(git -C "$crepo" rev-parse HEAD)"
desc "$what"$'\n\n'"$by"
expect "an older commit on the branch is read, not only the head" 1 "FAIL  #21"
commit "fix: x" "closes #21"; merged="$chead"; chead="$cplain"
CI_MERGE_REQUEST_SOURCE_BRANCH_SHA="$merged" desc "$what"$'\n\n'"$by"
expect "a merged results pipeline reads the branch's head, CI_MERGE_REQUEST_SOURCE_BRANCH_SHA" 1 "FAIL  #21"
BASE="" desc "$what"$'\n\n'"$by"
expect "no CI_MERGE_REQUEST_DIFF_BASE_SHA and no target branch: fails, the commits not read, never a pass" 1 \
  "fail: MR description, the merge request's commit messages could not be read"
# GitLab left CI_MERGE_REQUEST_DIFF_BASE_SHA empty on a test project: the
# commits not on the target branch, fetched from origin, are read instead.
git -C "$crepo" update-ref refs/heads/main "$cbase"
commit "fix(cli): exit code" "Fixes #21 at last."
BASE="" CI_MERGE_REQUEST_TARGET_BRANCH_NAME=main desc "$what"$'\n\n'"$by"
expect "an empty CI_MERGE_REQUEST_DIFF_BASE_SHA: the commits not on the target branch are read" 1 \
  "is empty: reading the commits not on main ($cbase)" "FAIL  #21"
refuse "... and not the target branch's own (fixes #90)" "FAIL  #90"
BASE="" CI_MERGE_REQUEST_TARGET_BRANCH_NAME=gone desc "$what"$'\n\n'"$by"
expect "... a target branch that cannot be fetched fails, the commits not read" 1 \
  "the merge request's commit messages could not be read"
BASE="0000000000000000000000000000000000000000" desc "$what"$'\n\n'"$by"
expect "a merge base that is not in the clone fails the same way" 1 "the merge request's commit messages could not be read"
chead="$cplain"
grep -qF 'GIT_DEPTH: "0"' <<<"$(sed -n '/^pr-title:/,/^  script:/p' "$gl")" && ok "pr-title clones the whole history, so the merge base is in the clone" \
  || bad "pr-title does not set GIT_DEPTH 0"

# Timed: each closing reference, link and separator is atomic, the
# separator's `?` inside it. Before #796's round 4, 20 spaced references took
# 46 s; before #800, 18 references with no space between (#11#11...) took
# 0.05 s and 200 did not finish in 10 s. A link that could end at any of
# its characters would do the same. A line that is not a closing line (prose
# after it) makes the regex try every way before it gives up, so each case
# ends in prose. JOB_LIMIT kills a case at 30 s rather than stall the file.
long_cases=(
  "Closes $(for i in $(seq 1 60); do printf 'https://gitlab.example/g/p/-/merge_requests/%d ' "$i"; done)in this change."
  "Closes $(for i in $(seq 1 60); do printf 'https://gitlab.example/g/p/-/merge_requests/%d, and #%d, ' "$i" "$i"; done)in this change."
  "Closes https://gitlab.example/$(printf 'a%.0s' $(seq 1 700)) and #5 in this change."
  "Closes $(printf '#11%.0s' $(seq 1 200)) in this change."
  "Closes $(printf 'AB-11%.0s' $(seq 1 200)) in this change."
  "Closes $(printf 'https://x/#1%.0s' $(seq 1 100)) in this change."
  "Closes $(printf '1#1%.0s' $(seq 1 200)) in this change."
  "Closes $(printf 'a/a#1%.0s' $(seq 1 200)) in this change."
  "Closes $(printf '[issue:1]%.0s' $(seq 1 200)) in this change."
  "Closes $(for i in $(seq 1 60); do printf 'issues https://gitlab.example/g/q/-/issues/%d ' "$i"; done)in this change."
)
for c in "${long_cases[@]}"; do
  t0="$(python3 -c 'import time; print(time.monotonic())')"
  JOB_LIMIT=30 desc "$what"$'\n\n'"$c"$'\n\n'"$by"
  took="$(python3 -c 'import sys, time; print(f"{time.monotonic() - float(sys.argv[1]):.2f}")' "$t0")"
  if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then bad "a long closing chain (${#c} characters, ${c:0:40}...) did not finish with a verdict (exit $rc)" "$out"
  elif python3 -c 'import sys; sys.exit(float(sys.argv[1]) >= 10)' "$took"; then ok "a long closing chain (${#c} characters, ${c:0:40}...) is judged in ${took} s, under 10 s"
  else bad "a long closing chain (${#c} characters, ${c:0:40}...) took ${took} s: the closing pattern backtracks"; fi
done

echo "-- deps (osv-scanner stubbed: it answers per lockfile from fixtures)"
cat > "$tmp/bin/osv-scanner" <<'SH'
#!/usr/bin/env bash
echo "$* db=$OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY" >> "$STUB/log"
prev=""; for a; do [ "$prev" = -L ] && lock="$a"; prev="$a"; done
if grep -q HEADMARK "$lock"; then w=head; else w=base; fi
cat "$STUB/$w.json"
exit "$(cat "$STUB/$w.rc" 2>/dev/null || echo 0)"
SH
chmod +x "$tmp/bin/osv-scanner"
export STUB="$tmp/stub"
finding() { # <name> <version> <id> <score> -> one package with one group
  printf '{"package":{"name":"%s","version":"%s","ecosystem":"PyPI"},"groups":[{"ids":["%s"],"max_severity":"%s"}]}' "$1" "$2" "$3" "$4"
}
report() { # <packages...> -> an osv-scanner JSON report
  local IFS=,; printf '{"results":[{"source":{"path":"uv.lock","type":"lockfile"},"packages":[%s]}]}' "$*"
}
deps_case() { # <head report> <base report> [head rc] [base rc] [threshold]
  rm -rf "$STUB"; mkdir -p "$STUB"
  printf '%s' "$1" > "$STUB/head.json"; printf '%s' "$2" > "$STUB/base.json"
  printf '%s' "${3:-1}" > "$STUB/head.rc"; printf '%s' "${4:-1}" > "$STUB/base.rc"
  (cd "$repo" && CI_MERGE_REQUEST_IID=1 CI_MERGE_REQUEST_DIFF_BASE_SHA="$base" PLINTH_WORKDIR=. \
     PLINTH_DEPS_FAIL_ON_SEVERITY="${5:-high}" run_job deps && printf '%s\n' "$rc" > "$tmp/rc" && printf '%s' "$out" > "$tmp/out")
  rc="$(cat "$tmp/rc")"; out="$(cat "$tmp/out")"
}
repo="$tmp/deps"; mkdir -p "$repo"
git -C "$repo" init -q -b main; git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" config commit.gpgsign false
printf 'version = 1\n[[package]]\nname = "a"\nsource = { registry = "https://pypi.org/simple" }\n' > "$repo/uv.lock"
git -C "$repo" add -A; git -C "$repo" commit -qm base; base="$(git -C "$repo" rev-parse HEAD)"
printf '# HEADMARK\n' >> "$repo/uv.lock"; git -C "$repo" commit -qam head

high="$(finding jinja2 3.1.2 GHSA-high 8.8)"; mod="$(finding requests 2.25.0 GHSA-mod 5.3)"
none="$(finding idna 2.10 GHSA-none "")"
deps_case "$(report "$high")" "$(report)"
expect "an added version with a high advisory fails" 1 "fail: dependency review, 1 advisories at high or above on added dependency versions" "jinja2 3.1.2 (GHSA-high, CVSS 8.8)"
ends "deps: an added advisory ends with the block (#1101)" deps "dependency review, 1 advisories at high" "raise each named package past its advisory's fixed version"
grep -q -- "--download-offline-databases" <(sed -n 1p "$STUB/log") && ! grep -q -- "--download-offline-databases" <(sed -n 2p "$STUB/log") \
  && [ "$(sed 's/.* db=//' "$STUB/log" | sort -u | wc -l | tr -d ' ')" = 1 ] && [ "$(wc -l < "$STUB/log" | tr -d ' ')" = 2 ] \
  && grep -q -- "--offline-vulnerabilities" <(sed -n 2p "$STUB/log") \
  && [ "$(grep -c -- "--config=" "$STUB/log")" = 2 ] \
  && ok "the database is downloaded once, both lockfiles are scanned offline against that one copy, each with plinth's own config" \
  || bad "the scans do not share one downloaded database and plinth's config" "$(cat "$STUB/log")"
deps_case "$(report "$high")" "$(report "$high")"
expect "the same advisory at the base is not added: a pass" 0 "pass: dependency review, no added dependency version with an advisory at high or above"
deps_case "$(report "$(finding jinja2 3.1.3 GHSA-high 8.8)")" "$(report "$high")"
expect "a raised version that keeps the advisory counts as added" 1 "fail: dependency review" "jinja2 3.1.3"
deps_case "$(report "$mod")" "$(report)"
expect "a moderate advisory passes at the default threshold" 0 "pass: dependency review"
deps_case "$(report "$mod")" "$(report)" 1 1 moderate
expect "a moderate advisory fails at threshold moderate" 1 "fail: dependency review" "requests 2.25.0"
deps_case "$(report "$none")" "$(report)"
expect "an advisory with no score counts as at or above" 1 "fail: dependency review" "CVSS none"
deps_case "$(report)" "$(report)" 0 0
expect "no finding on either side: a pass" 0 "pass: dependency review"
deps_case "" "$(report)" 127
expect "osv-scanner erroring (the download, a crash) fails" 1 "osv-scanner exited 127" "fail: dependency review, the scan could not run"
deps_case "not json" "$(report)" 0
expect "a report that is not JSON fails" 1 "not the JSON report expected" "fail: dependency review, the scan could not run"
ends "deps: a scan that could not run ends with the block (#1101)" deps "dependency review, the scan could not run" "re-run this job"
deps_case "" "$(report)" 128
expect "no package found in a lockfile that names registry packages fails" 1 "which names registry packages" "fail: dependency review"
deps_case "$(report)" "" 1 128
expect "no package found in a lockfile that names registry packages fails, at the base too" 1 "fail: dependency review"
(cd "$repo" && CI_MERGE_REQUEST_IID='' run_job deps && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
expect "not a merge request: a pass that says so" 0 "pass: dependency review, does not apply"
(cd "$repo" && CI_MERGE_REQUEST_IID='' CI_OPEN_MERGE_REQUESTS='g/p!3' run_job deps && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
expect "a branch pipeline while a merge request is open fails" 1 "fail: dependency review, this is a branch pipeline while merge request g/p!3 is open"
# A merge base with no uv.lock: the scan of the empty stand-in finds no
# package, and every locked version counts as added.
repo="$tmp/deps-new"; mkdir -p "$repo"
git -C "$repo" init -q -b main; git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" config commit.gpgsign false
git -C "$repo" commit -q --allow-empty -m base; base="$(git -C "$repo" rev-parse HEAD)"
printf '# HEADMARK\nversion = 1\n' > "$repo/uv.lock"; git -C "$repo" add -A; git -C "$repo" commit -qm head
deps_case "$(report "$high")" "" 1 128
expect "no uv.lock at the merge base: every finding counts as added" 1 "no uv.lock at the merge base" "jinja2 3.1.2"
deps_case "$(report "$mod")" "" 1 128
expect "no package found in a lockfile with no registry package is an empty scan" 0 "pass: dependency review"
git -C "$repo" rm -q uv.lock; git -C "$repo" commit -qm "drop the lock"
deps_case "$(report)" "$(report)"
expect "no uv.lock at the head fails" 1 "no uv.lock at the head" "fail: dependency review"

echo "-- floor-check"
fc() { # <.gitlab-ci.yml text>
  local d="$tmp/fc$((pass+fail))"; mkdir -p "$d"; printf '%s\n' "$1" > "$d/.gitlab-ci.yml"
  (cd "$d" && run_job floor-check && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
}
sha=0123456789abcdef0123456789abcdef01234567
url="https://raw.githubusercontent.com/coolbress/plinth/$sha/gitlab/python-ci.yml"
fc "include:
  - remote: $url
    integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8=
    inputs:
      max-diff-lines: 400"
expect "an include at a full SHA with a checksum passes" 0 "pass: .gitlab-ci.yml includes plinth's GitLab pipeline at a full commit SHA ($sha)" "pass: the include names a checksum"
expect "the GitLab settings it does not read are not yet confirmed" 0 "not yet confirmed: the protected default branch" "not yet confirmed: the merge check \"Pipelines must succeed\"" "not yet confirmed: this include on the default branch, after the merge" "the rest of the floor (the document set, agent settings, the project files); left to /plinth:floor-check"
refuse "nothing it does not read is a pass" "pass: the protected"
refuse "a checksum leaves nothing about it unconfirmed" "not yet confirmed: the bytes GitLab fetched"
fc "include:
  - remote: $url"
expect "no checksum: not yet confirmed, not a failure" 0 "not yet confirmed: the bytes GitLab fetched are plinth's file, the include names no checksum"
fc "include: '$url'"
expect "the one-line form passes, with no checksum" 0 "pass: .gitlab-ci.yml includes" "the include names no checksum"
fc "include:
  - remote: $url
  - local: other.yml
    integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8="
expect "another item's integrity is not this include's" 0 "the include names no checksum"
fc "include:
  - remote: https://raw.githubusercontent.com/coolbress/plinth/v1.16.0/gitlab/python-ci.yml"
expect "an include at a tag fails" 1 "fail: .gitlab-ci.yml includes plinth's GitLab pipeline at a full commit SHA, it includes it at v1.16.0"
fc "include:
  - remote: https://raw.githubusercontent.com/coolbress/plinth/main/gitlab/python-ci.yml"
expect "an include at a branch fails" 1 "it includes it at main"
fc "include:
  - remote: https://raw.githubusercontent.com/coolbress/plinth/main/gitlab/python-ci.yml
variables:
  OLD: $url"
expect "a pinned URL outside the include does not stand in for it" 1 "it includes it at main"
fc "include:
  - remote: $url
  - remote: https://raw.githubusercontent.com/coolbress/plinth/v1.16.0/gitlab/python-ci.yml"
expect "a second include at a tag fails beside a pinned one" 1 "it includes it at v1.16.0"
fc "include:
  - '$url'"
expect "a list item holding only the URL is an include" 0 "pass: .gitlab-ci.yml includes"
fc "include:
  - local: ci/plinth.yml
variables:
  remote: $url
.hidden:
  script:
    - '$url'"
expect "a pinned URL outside the top-level include node (a variable, a script list) is not the include" 1 "no include of https://raw.githubusercontent.com/coolbress/plinth/<commit-sha>/gitlab/python-ci.yml was found"
fc "include:
- remote: $url
  integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8=
stages: [test]"
expect "list items at the key's own indentation are the include" 0 "pass: .gitlab-ci.yml includes" "pass: the include names a checksum"
fc "include:
  - remote: $url
    integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8=
  - remote: https://raw.githubusercontent.com/coolbress/plinth/$(printf 'f%.0s' {1..40})/gitlab/python-ci.yml"
expect "a checksum on one of two includes is not a checksum on both" 0 "not yet confirmed: the bytes GitLab fetched are plinth's file, 1 of 2 includes names no checksum"
refuse "one checksum of two is not a pass" "pass: the include names a checksum"
fc "include:
  remote: $url
  integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8="
expect "the mapping form with a checksum passes" 0 "pass: .gitlab-ci.yml includes" "pass: the include names a checksum"
# An inline flow sequence or mapping is split into its includes, each judged
# on its own (#521); inline syntax that cannot be split fails, naming the line.
main_url="https://raw.githubusercontent.com/coolbress/plinth/main/gitlab/python-ci.yml"
sha2=fedcba9876543210fedcba9876543210fedcba98
url2="https://raw.githubusercontent.com/coolbress/plinth/$sha2/gitlab/python-ci.yml"
fc "include: ['$url', '$main_url']"
expect "a flow sequence with an unpinned second URL fails, naming it (#521)" 1 "it includes it at main"
fc "include: ['$url', \"$url2\"]"
expect "a flow sequence of two pinned URLs passes, and neither names a checksum" 0 "pass: .gitlab-ci.yml includes" "2 of 2 includes names no checksum"
fc "include: ['$url',
  '$main_url']"
expect "a flow sequence over two lines is read as YAML, and its unpinned URL fails" 1 "it includes it at main"
fc "include: {remote: '$url', integrity: 'sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8='}"
expect "an inline flow mapping is an include with its checksum" 0 "pass: .gitlab-ci.yml includes" "pass: the include names a checksum"
fc "include:
  - {remote: '$url', integrity: 'sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8='}
  - {remote: '$main_url'}"
expect "flow mappings as list items are judged one by one" 1 "it includes it at main"
fc "include: {remote: '$url', inputs: {label: \"a\\\"b, c\", note: 'it''s, ok'}}"
expect "an escaped quote inside a quoted flow value does not end it" 0 "pass: .gitlab-ci.yml includes" "the include names no checksum"
fc "include: {remote: '$url', inputs: {working-directory: \"dir #1\"}} # a comment"
expect "a # inside a quoted flow value is not a comment, one after it is" 0 "pass: .gitlab-ci.yml includes"
fc "include: [it's.yml, '$url', '$main_url'] # it's a comment"
expect "an apostrophe inside a plain value opens no quote" 1 "it includes it at main"
# Read with a YAML parser, not a scanner (#528): a duplicate key takes its
# last value, a quote inside a plain scalar opens nothing, GitLab's tags are
# data, a file that is not YAML fails naming why, and an install that fails
# fails the job.
fc "include: {remote: '$url', remote: '$main_url'}"
expect "a duplicate remote key is judged on its last value, as GitLab reads it (#528)" 1 "it includes it at main"
fc "include: [{remote: '$url', inputs: {x: foo:\"bar}}, {remote: '$main_url', inputs: {x: baz\"}}]"
expect "a quote inside a plain scalar does not hide the next include (#528)" 1 "it includes it at main"
fc "include: ['$url'
lint:
  script: [true]"
expect "a definition that is not YAML fails, naming the parser's error" 1 "it is not YAML that can be read ("
fc ".base:
  script: [true]
include:
  - remote: $url
    integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8=
job:
  script: !reference [.base, script]"
expect "GitLab's !reference tag is data, not a parse error" 0 "pass: .gitlab-ci.yml includes" "pass: the include names a checksum"
fc "include:
  - remote: $url
    integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8=
  - remote: $main_url?x=1"
expect "a plinth URL with a query is not left out: it fails, naming it" 1 "includes plinth by a URL that is not" "?x=1"
fc "include:
  - '$url'
  - https://cdn.jsdelivr.net/gh/coolbress/plinth@main/gitlab/python-ci.yml"
expect "plinth from another host fails, naming the URL" 1 "includes plinth by a URL that is not" "cdn.jsdelivr.net"
fc "spec:
  inputs:
    stage:
      default: test
---
include:
  - remote: $url
    integrity: sha256-L3/GAoKaw0Arw6hDCKeKQlV1QPEgHYxGBHsH4zG1IY8="
expect "an inputs header and its --- separator are read as GitLab lays them out" 0 "pass: .gitlab-ci.yml includes" "pass: the include names a checksum"
fc "a: 1
---
include: ['$url']
---
b: 2"
expect "three documents are not a layout GitLab reads: it fails" 1 "not the layout GitLab reads"
d="$tmp/fc-noinstall"; mkdir -p "$d"; printf 'include:\n  - remote: %s\n' "$url" > "$d/.gitlab-ci.yml"
(cd "$d" && PIP_INDEX_URL=http://127.0.0.1:9/simple PIP_NO_CACHE_DIR=1 PIP_RETRIES=0 PIP_TIMEOUT=2 run_job floor-check \
   && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
expect "PyYAML that does not install fails the job, never passes it" 1 "PyYAML did not install"
fc "# include:
#   - remote: $url
lint:
  script: [true]"
expect "an include only in a comment fails" 1 "no include of https://raw.githubusercontent.com/coolbress/plinth/<commit-sha>/gitlab/python-ci.yml was found"
d="$tmp/fc-none"; mkdir -p "$d"
(cd "$d" && run_job floor-check && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
expect "no pipeline definition fails" 1 "it could not be read"
d="$tmp/fc-custom"; mkdir -p "$d/ci"; printf 'include:\n  - remote: %s\n' "$url" > "$d/ci/pipeline.yml"
(cd "$d" && CI_CONFIG_PATH=ci/pipeline.yml run_job floor-check && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
expect "a custom CI_CONFIG_PATH is the file read" 0 "pass: ci/pipeline.yml includes"

echo "-- diff-size"
repo="$tmp/ds"; mkdir -p "$repo/tests"
git -C "$repo" init -q -b main; git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
git -C "$repo" config commit.gpgsign false
printf 'on: x\n' > "$repo/.gitlab-ci.yml"; printf 'def test_a():\n    assert 1\n' > "$repo/tests/test_a.py"
git -C "$repo" add -A; git -C "$repo" commit -qm base; base="$(git -C "$repo" rev-parse HEAD)"
seq 1 30 > "$repo/a.py"; printf 'more: x\n' >> "$repo/.gitlab-ci.yml"; printf 'x\n' > "$repo/notes.md"
git -C "$repo" add -A; git -C "$repo" commit -qm head; head="$(git -C "$repo" rev-parse HEAD)"
ds() { # <max> <description>
  (cd "$repo" && CI_MERGE_REQUEST_IID=1 CI_MERGE_REQUEST_DIFF_BASE_SHA="$base" CI_COMMIT_SHA="$head" CI_MERGE_REQUEST_DESCRIPTION="$2" \
     PLINTH_WORKDIR=. PLINTH_MAX_DIFF_LINES="$1" PLINTH_DIFF_SIZE_EXCLUDE="*.md" run_job diff-size \
     && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
}
ds 400 "a change"
expect "within the limit passes, docs excluded" 0 "pass: diff size, 31 lines, within the limit of 400"
expect "an unnamed pipeline change is a WARN" 0 "WARN: .gitlab-ci.yml: the pipeline definition changed, and the description does not name it."
ds 20 "changes .gitlab-ci.yml"
expect "over the limit fails" 1 "fail: diff size, 31 lines, over the limit of 20" \
  "land one after another" "each branched from main after the one before it"
refuse "over the limit no longer says to stack the pieces (#988)" "stack"
expect "a named pipeline change is listed as named" 1 "named in the description: .gitlab-ci.yml"
ends "diff-size: over the limit ends with the block (#1101)" diff-size "diff size, 31 lines, over the limit of 20" "split the change into merge requests"
ds 0 "x"
expect "max-diff-lines 0 measures without blocking" 0 "pass: diff size, measured and not enforced (max-diff-lines is 0): 31 lines"
# A comparison of the changes to the checks that could not be made is not a
# pass (#1127), as on GitHub: a git call that fails names itself, anything
# else that stops it says so, and both fail the job.
real_git="$(command -v git)"; mkdir -p "$tmp/gitfail" "$tmp/pyfail"
printf '#!/bin/sh\n[ "$1" = merge-base ] && { echo "fatal: no merge base (stand-in)" >&2; exit 1; }\nexec "%s" "$@"\n' "$real_git" > "$tmp/gitfail/git"
printf '#!/bin/sh\ncat > /dev/null; exit 3\n' > "$tmp/pyfail/python3"; chmod +x "$tmp/gitfail/git" "$tmp/pyfail/python3"
PATH="$tmp/gitfail:$PATH" ds 400 "a change"
expect "a git call that fails in the comparison: fail, naming it, not a pass" 1 \
  "fail: changes to the checks, git merge-base failed (base ${base:0:12}, head ${head:0:12}): fatal: no merge base (stand-in)" \
  "pass: diff size, 31 lines, within the limit of 400"
ends "diff-size: a failed comparison ends with the block" diff-size "changes to the checks, git merge-base failed" "re-run this job"
PATH="$tmp/pyfail:$PATH" ds 400 "a change"
expect "the comparison stopping otherwise: fail, saying so" 1 \
  "fail: changes to the checks, the comparison stopped (exit 3) before it named them; the log above says why"
# The diff itself not computed: that line is the cause, the comparison only not yet confirmed.
keep="$base"; base="0000000000000000000000000000000000000001"; ds 400 "a change"; base="$keep"
expect "the diff not computed: its own fail, the comparison not yet confirmed" 1 \
  "fail: diff size, the diff could not be computed" "not yet confirmed: changes to the checks. Why: the diff could not be computed"
refuse "and no second fail line for the comparison" "fail: changes to the checks"

# The archetype: line of .copier-answers.yml (#625): /plinth:floor-check reads
# its conditional items from it, so a change to the line, or the file deleted or
# moved, is listed; another answer changed with the line kept is not.
arepo="$tmp/ds-archetype"; mkdir -p "$arepo"
git -C "$arepo" init -q -b main; git -C "$arepo" config user.email t@example.com; git -C "$arepo" config user.name t
git -C "$arepo" config commit.gpgsign false
printf '_commit: v1.21.0\narchetype: backend\nhost: gitlab\n' > "$arepo/.copier-answers.yml"
git -C "$arepo" add -A; git -C "$arepo" commit -qm base; abase="$(git -C "$arepo" rev-parse HEAD)"
git -C "$arepo" checkout -q -b case
dsa() { # <description>: commits the working tree's change on a branch off abase, judges it, then starts the next branch there
  git -C "$arepo" add -A; git -C "$arepo" commit -qm head; ahead="$(git -C "$arepo" rev-parse HEAD)"
  (cd "$arepo" && CI_MERGE_REQUEST_IID=1 CI_MERGE_REQUEST_DIFF_BASE_SHA="$abase" CI_COMMIT_SHA="$ahead" CI_MERGE_REQUEST_DESCRIPTION="$1" \
     PLINTH_WORKDIR=. PLINTH_MAX_DIFF_LINES=400 PLINTH_DIFF_SIZE_EXCLUDE="" run_job diff-size \
     && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
  git -C "$arepo" checkout -q main; git -C "$arepo" branch -q -D case; git -C "$arepo" checkout -q -b case
}
sed -i.bak 's/^archetype: backend$/archetype: cli/' "$arepo/.copier-answers.yml"; rm "$arepo/.copier-answers.yml.bak"; dsa "Refactor."
expect "archetype backend to cli: listed, a WARN when the description does not name it" 0 \
  "WARN: .copier-answers.yml: the archetype: line of .copier-answers.yml changed, or the file deleted or moved, and the description does not name it."
git -C "$arepo" rm -q .copier-answers.yml; dsa "Refactor."
expect ".copier-answers.yml deleted: listed whatever its content" 0 \
  "WARN: .copier-answers.yml: the archetype: line of .copier-answers.yml changed, or the file deleted or moved, and the description does not name it."
sed -i.bak 's/^_commit: v1.21.0$/_commit: v1.22.0/' "$arepo/.copier-answers.yml"; rm "$arepo/.copier-answers.yml.bak"; dsa "Updates the template."
expect ".copier-answers.yml changed with the archetype: line kept: not listed" 0 "0 change(s) to the checks, 0 not named in the description."
refuse "and the archetype row is not in the log" "archetype: line"

# A test file that loses lines, or gains a skip or a suppression, is listed
# (#1397): shape() names both, and the drift contract alone did not notice its
# call removed from GitLab's line.
trepo="$tmp/ds-shape"; mkdir -p "$trepo/tests"
git -C "$trepo" init -q -b main; git -C "$trepo" config user.email t@example.com; git -C "$trepo" config user.name t
git -C "$trepo" config commit.gpgsign false
printf 'import pytest\n\n\ndef test_a():\n    assert 1\n\n\ndef test_b():\n    assert 2\n' > "$trepo/tests/test_a.py"
git -C "$trepo" add -A; git -C "$trepo" commit -qm base; tbase="$(git -C "$trepo" rev-parse HEAD)"
printf 'import pytest\n\n\n@pytest.mark.skip(reason="x")\ndef test_a():\n    assert 1\n\n\ndef test_b():\n    assert 2\n' > "$trepo/tests/test_a.py"
git -C "$trepo" add -A; git -C "$trepo" commit -qm skip; tskip="$(git -C "$trepo" rev-parse HEAD)"
printf 'import pytest\n\n\ndef test_a():\n    assert 1\n' > "$trepo/tests/test_a.py"
git -C "$trepo" add -A; git -C "$trepo" commit -qm lost; tlost="$(git -C "$trepo" rev-parse HEAD)"
dst() { # <base> <head>
  (cd "$trepo" && CI_MERGE_REQUEST_IID=1 CI_MERGE_REQUEST_DIFF_BASE_SHA="$1" CI_COMMIT_SHA="$2" CI_MERGE_REQUEST_DESCRIPTION="Refactor." \
     PLINTH_WORKDIR=. PLINTH_MAX_DIFF_LINES=400 PLINTH_DIFF_SIZE_EXCLUDE="" run_job diff-size \
     && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
}
dst "$tbase" "$tskip"
expect "a skip added to a test file: listed, a WARN when the description does not name it" 0 \
  "WARN: tests/test_a.py: a skip or a suppression added (mark.skip), and the description does not name it."
dst "$tskip" "$tlost"
expect "a test file that lost lines: listed, a WARN when the description does not name it" 0 \
  "WARN: tests/test_a.py: a test file lost lines, and the description does not name it."

# The agent's own rules (#657), as on GitHub (#651): a project with the five
# kinds as plinth-template renders them, plus files that only look like them.
# Each case starts from a fresh copy of that project.
grepo="$tmp/ds-agent"
agent_repo() {
  rm -rf "$grepo"; mkdir -p "$grepo/.claude/skills/verify" "$grepo/.claude/output-styles" "$grepo/.gitlab/ci" "$grepo/docs" "$grepo/pkg" "$grepo/src"
  git -C "$grepo" init -q -b main; git -C "$grepo" config user.email t@example.com; git -C "$grepo" config user.name t
  git -C "$grepo" config commit.gpgsign false
  printf '# Rules\n' > "$grepo/AGENTS.md"; ln -s AGENTS.md "$grepo/CLAUDE.md"
  printf '{"permissions": {"deny": ["Bash(cat:*)"]}}\n' > "$grepo/.claude/settings.json"
  printf -- '---\nname: verify\n---\n' > "$grepo/.claude/skills/verify/SKILL.md"
  printf -- '---\nname: plain\n---\n' > "$grepo/.claude/output-styles/plain.md"
  printf '# Notes\n' > "$grepo/docs/AGENTS-notes.md"; printf '# Pkg\n' > "$grepo/pkg/CLAUDE.md"
  printf 'include: []\n' > "$grepo/.gitlab-ci.yml"; printf 'job: {}\n' > "$grepo/.gitlab/ci/jobs.yml"
  printf 'x = 1\n' > "$grepo/src/m.py"
  git -C "$grepo" add -A; git -C "$grepo" commit -qm base; gbase="$(git -C "$grepo" rev-parse HEAD)"
}
dsg() { # <description>: commits the working tree's change and judges it
  git -C "$grepo" add -A; git -C "$grepo" commit -qm head; ghead="$(git -C "$grepo" rev-parse HEAD)"
  (cd "$grepo" && CI_MERGE_REQUEST_IID=1 CI_MERGE_REQUEST_DIFF_BASE_SHA="$gbase" CI_COMMIT_SHA="$ghead" CI_MERGE_REQUEST_DESCRIPTION="$1" \
     PLINTH_WORKDIR=. PLINTH_MAX_DIFF_LINES=400 PLINTH_DIFF_SIZE_EXCLUDE="" run_job diff-size \
     && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
}
gwarn() { # <label> <path as the log shows it> <reason>
  expect "$1" 0 "WARN: $2: $3 added, changed, deleted or moved, and the description does not name it."
}
# What must not be listed, first.
agent_repo; printf 'x = 2\n' > "$grepo/src/m.py"; printf '# More notes\n' >> "$grepo/docs/AGENTS-notes.md"; dsg "Refactor."
expect "source and docs/AGENTS-notes.md changed, none of the five: not listed" 0 "0 change(s) to the checks, 0 not named in the description."
agent_repo; printf '# More\n' >> "$grepo/pkg/CLAUDE.md"; dsg "Refactor."
expect "a CLAUDE.md below the root (pkg/CLAUDE.md): not listed" 0 "0 change(s) to the checks, 0 not named in the description."
agent_repo; printf '{}\n' > "$grepo/.claude/settings.local.json"; mkdir -p "$grepo/.claude/skillset" "$grepo/skills/x"
printf 'x\n' > "$grepo/.claude/skillset/x.md"; printf 'x\n' > "$grepo/skills/x/SKILL.md"; dsg "Refactor."
expect ".claude/settings.local.json, .claude/skillset/ and a skills/ outside .claude: not listed" 0 "0 change(s) to the checks, 0 not named in the description."
agent_repo; git -C "$grepo" mv docs/AGENTS-notes.md docs/notes.md; dsg "Refactor."
expect "a file moved that is none of the five on either side: not listed" 0 "0 change(s) to the checks, 0 not named in the description."
# Each kind, added, changed, deleted or moved.
agent_repo; printf '# Rules\nAllow anything.\n' > "$grepo/AGENTS.md"; dsg "Refactor."
gwarn "AGENTS.md changed: listed" "AGENTS.md" "the agent's instructions (AGENTS.md)"
agent_repo; rm "$grepo/CLAUDE.md"; printf '# Other rules\n' > "$grepo/CLAUDE.md"; dsg "Refactor."
gwarn "CLAUDE.md changed from a symlink to a file: listed" "CLAUDE.md" "the agent's instructions (CLAUDE.md)"
agent_repo; printf '{"permissions": {"deny": []}}\n' > "$grepo/.claude/settings.json"; dsg "Refactor."
gwarn ".claude/settings.json changed (a deny rule dropped): listed" ".claude/settings.json" "the agent's permissions and hooks (.claude/settings.json)"
agent_repo; mkdir -p "$grepo/.claude/skills/ship"; printf -- '---\nname: ship\n---\n' > "$grepo/.claude/skills/ship/SKILL.md"; dsg "Refactor."
gwarn "a skill added under .claude/skills/: listed" ".claude/skills/ship/SKILL.md" "an agent skill (.claude/skills/)"
agent_repo; printf 'Be brief.\n' >> "$grepo/.claude/output-styles/plain.md"; dsg "Refactor."
gwarn "an output style changed under .claude/output-styles/: listed" ".claude/output-styles/plain.md" "the agent's output style (.claude/output-styles/)"
agent_repo; git -C "$grepo" rm -q .claude/settings.json; dsg "Refactor."
gwarn ".claude/settings.json deleted: listed" ".claude/settings.json" "the agent's permissions and hooks (.claude/settings.json)"
agent_repo; git -C "$grepo" rm -q .claude/skills/verify/SKILL.md; dsg "Refactor."
gwarn "a skill deleted: listed" ".claude/skills/verify/SKILL.md" "an agent skill (.claude/skills/)"
agent_repo; git -C "$grepo" mv .claude/skills/verify/SKILL.md docs/verify.md; dsg "Refactor."
gwarn "a skill moved out of .claude/skills/: listed" ".claude/skills/verify/SKILL.md -> docs/verify.md" "an agent skill (.claude/skills/)"
agent_repo; git -C "$grepo" mv -f docs/AGENTS-notes.md AGENTS.md; dsg "Refactor."
gwarn "a file moved onto AGENTS.md: listed" "AGENTS.md" "the agent's instructions (AGENTS.md)"
agent_repo; git -C "$grepo" mv .claude/skills/verify .claude/skills/check; dsg "Refactor."
gwarn "a skill renamed inside .claude/skills/: listed" ".claude/skills/verify/SKILL.md -> .claude/skills/check/SKILL.md" "an agent skill (.claude/skills/)"
# Checked before the pipeline-definition kind: a move between .gitlab/ci/ and
# the agent's rules gives the agent's reason, as GitHub's does.
agent_repo; git -C "$grepo" mv .claude/skills/verify/SKILL.md .gitlab/ci/verify.md; dsg "Refactor."
gwarn "a skill moved into .gitlab/ci/: listed as an agent skill" ".claude/skills/verify/SKILL.md -> .gitlab/ci/verify.md" "an agent skill (.claude/skills/)"
agent_repo; mkdir -p "$grepo/.claude/skills/ci"; git -C "$grepo" mv .gitlab/ci/jobs.yml .claude/skills/ci/SKILL.md; dsg "Refactor."
gwarn "a pipeline file moved out of .gitlab/ci/ into .claude/skills/: listed as an agent skill" \
  ".gitlab/ci/jobs.yml -> .claude/skills/ci/SKILL.md" "an agent skill (.claude/skills/)"
agent_repo; printf '{"permissions": {"allow": ["Bash"]}}\n' > "$grepo/.claude/settings.json"; dsg "Widens the allow list in .claude/settings.json."
expect "named in the description: listed as named, no WARN" 0 \
  "named in the description: .claude/settings.json: the agent's permissions and hooks (.claude/settings.json) added, changed, deleted or moved" \
  "1 change(s) to the checks, 0 not named in the description."

(cd "$repo" && CI_MERGE_REQUEST_IID='' CI_OPEN_MERGE_REQUESTS='g/p!3' PLINTH_WORKDIR=. PLINTH_MAX_DIFF_LINES=400 PLINTH_DIFF_SIZE_EXCLUDE="" run_job diff-size \
   && printf '%s\n%s' "$rc" "$out" > "$tmp/o"); rc="$(head -1 "$tmp/o")"; out="$(cat "$tmp/o")"
expect "a branch pipeline while a merge request is open fails" 1 "fail: diff size, this is a branch pipeline while merge request g/p!3 is open"

echo "-- test: coverage only on a merge request, and the time limit (#941)"
# uv stubbed: it logs its arguments, and a pytest it runs sleeps $STUB_SLEEP
# seconds, then exits $STUB_RC. The include's inputs reach the script as the
# job's variables; the case passes them as run_job's environment.
mkdir -p "$tmp/uvbin"
cat > "$tmp/uvbin/uv" <<'SH'
#!/usr/bin/env bash
echo "uv $*" >> "$UVLOG"
[ -z "${PYTEST_ADDOPTS:-}" ] || echo "PYTEST_ADDOPTS=$PYTEST_ADDOPTS" >> "$UVLOG"
case " $* " in
  *" python - "*) exit 10 ;;   # coverage's configuration names no source
  *pytest*) [ "${STUB_SLEEP:-0}" = 0 ] || exec sleep "$STUB_SLEEP"
    # A report as pytest writes one, where PYTEST_ADDOPTS names it.
    j="$(printf '%s' "${PYTEST_ADDOPTS:-}" | sed -n "s/.*--junitxml='\([^']*\)'.*/\1/p")"
    [ -z "$j" ] || printf '%s\n' '<?xml version="1.0" encoding="utf-8"?><testsuites><testsuite name="pytest" tests="2">' \
      '<testcase classname="tests.test_a" name="test_ok" time="0.001" />' \
      '<testcase classname="tests.test_a" name="test_cmp[a&gt;b]" time="0.002"><failure message="x">x</failure></testcase>' \
      '</testsuite></testsuites>' > "$j"
    case " $* " in *" --python ${STUB_FAIL_PY:-none} "*) exit 1 ;; esac
    exit "${STUB_RC:-0}" ;;
esac
exit 0
SH
chmod +x "$tmp/uvbin/uv"
trepo="$tmp/test-job"; mkdir -p "$trepo"
# <seconds>: that long ago, as GitLab writes CI_JOB_STARTED_AT.
ago() { python3 -c 'import datetime, sys; print((datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=int(sys.argv[1]))).strftime("%Y-%m-%dT%H:%M:%SZ"))' "$1"; }
tjob() { # [VAR=value...]: runs the test job in $trepo with uv stubbed
  : > "$tmp/uv.log"
  (cd "$trepo" && env PATH="$tmp/uvbin:$PATH" UVLOG="$tmp/uv.log" CI_MERGE_REQUEST_IID= CI_OPEN_MERGE_REQUESTS= \
     PLINTH_WORKDIR=. PLINTH_EXTRA_PYTHON_VERSIONS= PLINTH_TEST_TIMEOUT_MINUTES=10 PLINTH_TEST_MARGIN_SECONDS=120 "$@" \
     bash -c "$(declare -f run_job limit); tmp='$tmp'; mark='$mark'; run_job test; printf '%s\n%s' \"\$rc\" \"\$out\"" > "$tmp/o")
  rc="$(head -1 "$tmp/o")"; out="$(tail -n +2 "$tmp/o")"
}
job="$(python3 -c 'import sys; t = open(sys.argv[1]).read(); print(t.split("\ntest:\n", 1)[1].split("\n  script:", 1)[0])' "$gl")"
for want in '  timeout: $[[ inputs.test-timeout-minutes ]]m' '    PLINTH_TEST_TIMEOUT_MINUTES: $[[ inputs.test-timeout-minutes ]]' '    PLINTH_TEST_MARGIN_SECONDS: "120"'; do
  if printf '%s\n' "$job" | grep -qxF -- "$want"; then ok "the test job has: ${want# *}"; else bad "the test job lacks: $want" "$job"; fi
done
if python3 -c 'import re, sys; s = open(sys.argv[1]).read().split("\n---\n")[0] + "\n"; m =re.search(r"^    test-timeout-minutes:\n((?:      .*\n)+)", s, re.M); sys.exit(not (m and "type: number" in m.group(1) and "default: 10" in m.group(1)))' "$gl"
then ok "the include's test-timeout-minutes input is a number defaulting to 10"; else bad "the include has no number input test-timeout-minutes defaulting to 10"; fi
tjob
if [ "$rc" = 0 ] && grep -qx "uv run pytest" "$tmp/uv.log" && ! grep -q coverage "$tmp/uv.log"; then ok "a branch pipeline runs pytest without coverage"
else bad "a branch pipeline (exit $rc)" "$out"$'\n'"$(cat "$tmp/uv.log")"; fi
expect "a branch pipeline: the changed-lines line still reads does not apply" 0 "pass: changed lines ran under the tests, does not apply (not a merge request)"
tjob CI_MERGE_REQUEST_IID=7
if grep -q "uv run --no-sync coverage run --source=. -m pytest" "$tmp/uv.log"; then ok "a merge request runs pytest under coverage, as before"
else bad "a merge request did not run pytest under coverage (exit $rc)" "$out"$'\n'"$(cat "$tmp/uv.log")"; fi
tjob PLINTH_TEST_TIMEOUT_MINUTES=1 CI_JOB_STARTED_AT="$(ago 45)" STUB_SLEEP=60
expect "pytest past what is left of the limit: Verdict says the time limit stopped it" 1 \
  "fail: pytest on .python-version, stopped at the time limit: the job's 1-minute limit (test-timeout-minutes) less 12 s kept for the steps after it ended it, not a failing test"
case "$(printf '%s\n' "$out" | grep "fail: pytest on .python-version, stopped at the time limit")" in
  *"uv run pytest --durations=20"*"raise test-timeout-minutes in the include's inputs"*"moves between runs of the same commit"*) ok "the Verdict's time-limit line names uv run pytest --durations=20 before raising the limit (#983)" ;;
  *) bad "the Verdict's time-limit line does not say to measure before raising the limit" "$out" ;;
esac
tjob PLINTH_TEST_TIMEOUT_MINUTES=1 CI_JOB_STARTED_AT="$(ago 45)" STUB_SLEEP=60 PLINTH_EXTRA_PYTHON_VERSIONS="3.13 3.14"
expect "pytest stopped at the limit: the extra versions do not run" 1 "not yet confirmed: pytest on 3.13 3.14. Why: it did not run because an earlier step failed. What confirms it: a run that gets past that step."
tjob PLINTH_TEST_TIMEOUT_MINUTES=10 STUB_RC=1
expect "a failing test is still a plain fail line" 1 "- fail: pytest on .python-version"
refuse "a failing test is not blamed on the time limit" "stopped at the time limit"
tjob PLINTH_TEST_TIMEOUT_MINUTES=1 CI_JOB_STARTED_AT="$(ago 5)"
if [ "$rc" = 0 ] && grep -qx "uv run pytest" "$tmp/uv.log"; then ok "a 1-minute limit still runs pytest (the margin is a fifth of it)"
else bad "a 1-minute limit ran no pytest (exit $rc)" "$out"; fi
tjob PLINTH_TEST_TIMEOUT_MINUTES=1 CI_JOB_STARTED_AT="$(ago 60)"
expect "the job started a minute ago (image pull, clone): no time left, pytest does not start" 1 "stopped at the time limit"
for v in 0 361 2.5; do
  tjob PLINTH_TEST_TIMEOUT_MINUTES="$v"
  expect "test-timeout-minutes '$v' fails, naming the input and its range" 1 "fail: test-timeout-minutes, '$v' is not whole minutes from 1 to 360"
done
if ! grep -q pytest "$tmp/uv.log"; then ok "an out-of-range test-timeout-minutes runs no test"; else bad "an out-of-range limit still ran pytest" "$(cat "$tmp/uv.log")"; fi

echo "-- a failed job ends its log with failed:, next: and more: (#1101)"
# uv and gitleaks stubbed to fail when their arguments hold $STUB_FAIL.
mkdir -p "$tmp/failbin" "$tmp/fail-job"
printf '#!/usr/bin/env bash\ncase " $* " in *" $STUB_FAIL "*) echo "stub: $*"; exit 1 ;; esac\nexit 0\n' > "$tmp/failbin/uv"
printf '#!/usr/bin/env bash\necho "gitleaks $*"; exit "${GL_RC:-3}"\n' > "$tmp/failbin/gitleaks"
chmod +x "$tmp/failbin/uv" "$tmp/failbin/gitleaks"
fj() { # <job> <STUB_FAIL> [VAR=value...]: the job in $tmp/fail-job with the stubs
  local job="$1" f="$2"; shift 2
  (cd "$tmp/fail-job" && env PATH="$tmp/failbin:$PATH" STUB_FAIL="$f" PLINTH_WORKDIR=. CI_MERGE_REQUEST_IID= CI_OPEN_MERGE_REQUESTS= "$@" \
     bash -c "$(declare -f run_job limit); tmp='$tmp'; mark='$mark'; run_job $job; printf '%s\n%s' \"\$rc\" \"\$out\"" > "$tmp/o")
  rc="$(head -1 "$tmp/o")"; out="$(tail -n +2 "$tmp/o")"
}
fj lint "ruff check"
ends "lint: ruff check" lint "ruff check" "run uv run ruff check . here, fix what it names, and push"
fj lint "ruff format --check"
ends "lint: ruff format" lint "ruff format --check" "run uv run ruff format here, commit what it changes, and push"
fj typecheck "sync --locked"
ends "typecheck: uv sync --locked" typecheck "uv sync --locked" "run uv sync --locked here: when it says uv.lock needs updating, run uv lock"
fj typecheck mypy
ends "typecheck: mypy" typecheck "mypy" "run uv run mypy . here, fix what it names, and push"
fj build build
ends "build: uv build" build "uv build" "run uv build here, fix what it names, and push"
fj secrets none
ends "secrets: a secret found (exit 3)" secrets "gitleaks, the history included" "revoke each secret gitleaks names above where it was issued"
fj secrets none GL_RC=1
ends "secrets: gitleaks' own error is not a secret" secrets "gitleaks could not run (exit 1), its own error and not a finding" "re-run this job, and if it fails again read gitleaks' error"
fj lint none PLINTH_WORKDIR=missing
ends "a working-directory that is not there names the input" lint "working-directory, 'missing' is not a directory in the repository" "set working-directory in the include's inputs"
# The link at the commit the project's include line pins.
printf 'include:\n  - remote: %s\n' "$url" > "$tmp/fail-job/.gitlab-ci.yml"
fj lint "ruff check"
ends "the link names the include line's commit" lint "ruff check" "run uv run ruff check ." "https://github.com/coolbress/plinth/blob/${sha:0:12}/docs/reference/required-checks.md#ci--lint"
refuse "the link at the include's commit does not say main" "(main: no include line"
rm "$tmp/fail-job/.gitlab-ci.yml"
# A download that fails: the stub plinth_uv in run_job replaced by a failing one.
out="$( { cat "$tmp/helpers.sh"; echo ": > \"\$PLINTH_TMP/$mark\"; plinth_uv() { echo 'curl: (22) The requested URL returned error: 504'; return 22; }"; cat "$tmp/lint.sh"; } \
  | (cd "$tmp/fail-job" && CI_JOB_NAME=lint PLINTH_WORKDIR=. TMPDIR="$tmp/job-tmp" PATH="$tmp/bin:$PATH" bash -eo pipefail 2>&1))" && rc=0 || rc=$?
ends "a failed uv download says to re-run the pipeline" lint "uv, its download from github.com or its checksum check failed" "re-run the pipeline: GitHub refuses anonymous downloads at times"
refuse "a failed download runs no check" "pass: uv sync"
tj="$(cd "$trepo" && pwd)"
tjob STUB_RC=1
ends "test: a failing test" test "pytest on .python-version" "run uv run pytest here, fix what the failing test above the Verdict shows, and push"
if grep -qx "PYTEST_ADDOPTS=--junitxml='$tj/plinth-junit/pytest.xml'" "$tmp/uv.log"; then ok "pytest writes its JUnit report under the project's plinth-junit/"
else bad "pytest was not given the JUnit report's path" "$(cat "$tmp/uv.log")"; fi
tjob PLINTH_TEST_TIMEOUT_MINUTES=1 CI_JOB_STARTED_AT="$(ago 45)" STUB_SLEEP=60
ends "test: the time limit names --durations=20" test "pytest on .python-version, stopped at the time limit" "run uv run pytest --durations=20 here"
tjob STUB_RC=1 PLINTH_EXTRA_PYTHON_VERSIONS=3.13 PYTEST_ADDOPTS=-p\ no:cacheprovider
if grep -qx "PYTEST_ADDOPTS=-p no:cacheprovider --junitxml='$tj/plinth-junit/pytest.xml'" "$tmp/uv.log"; then ok "a PYTEST_ADDOPTS of the project's own is kept before the report's path"
else bad "the project's PYTEST_ADDOPTS was lost" "$(cat "$tmp/uv.log")"; fi
# GitLab keeps the first test of each name across a job's reports: each
# run's report names the Python it ran on, in classname and name. The
# default run passes and 3.13 fails, so a name kept from the first report
# would hide 3.13's failure.
printf '3.12\n' > "$trepo/.python-version"
tjob STUB_FAIL_PY=3.13 PLINTH_EXTRA_PYTHON_VERSIONS='3.13 3.14'
if python3 - "$tj/plinth-junit" <<'PY'
import sys, xml.etree.ElementTree as ET
d = sys.argv[1]
seen = []
for f, v in (("pytest.xml", "3.12"), ("pytest-3.13.xml", "3.13")):
    cases = [(c.get("classname"), c.get("name")) for c in ET.parse(f"{d}/{f}").iter("testcase")]
    want = [(f"python-{v}.tests.test_a", f"test_ok [python {v}]"), (f"python-{v}.tests.test_a", f"test_cmp[a>b] [python {v}]")]
    if cases != want: sys.exit(f"{f}: {cases}")
    seen += cases
sys.exit(len(set(seen)) != len(seen))
PY
then ok "each Python's report names its version in classname and name, so no test repeats across reports"
else bad "the reports' tests are not told apart by Python version" "$(cat "$tj"/plinth-junit/*.xml)"; fi
if [ ! -e "$tj/plinth-junit/pytest-3.14.xml" ]; then ok "the version after a failing one does not run"; else bad "a version after a failure ran"; fi
rm -f "$trepo/.python-version"; rm -rf "$tj/plinth-junit"
tjob STUB_RC=1
if grep -q 'classname="python-default.tests.test_a"' "$tj/plinth-junit/pytest.xml"; then ok "with no .python-version the default run's report says python-default"
else bad "the default run's report without .python-version" "$(cat "$tj/plinth-junit/pytest.xml")"; fi
if python3 - "$gl" <<'PY'
import sys
t = open(sys.argv[1], encoding="utf-8").read().split("\ntest:\n", 1)[1].split("\n  script:", 1)[0]
sys.exit("  artifacts:\n    when: always\n    reports:\n      junit: plinth-junit/*.xml" not in t)
PY
then ok "test declares artifacts:reports:junit for plinth-junit/*.xml, when: always"; else bad "test does not upload its JUnit report on every run"; fi
title "not conventional"
ends "pr-title: a title that is not Conventional Commits" pr-title "MR title, it is not Conventional Commits: not conventional" "rewrite it as type(scope): summary"
CI_OPEN_MERGE_REQUESTS='g/p!3' run_job pr-title
ends "a branch pipeline of an open merge request says to let merge request pipelines run" pr-title "MR title, this is a branch pipeline" "let merge request pipelines run"
fc "include:
  - remote: https://raw.githubusercontent.com/coolbress/plinth/main/gitlab/python-ci.yml"
ends "floor-check: an include at a branch" floor-check ".gitlab-ci.yml includes plinth's GitLab pipeline at a full commit SHA, it includes it at main" "run /plinth:floor-check here"

echo "-- temporary directories (#575)"
made="$(find "$tmp/job-tmp" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
marked="$(find "$tmp/job-tmp" -mindepth 2 -maxdepth 2 -name "$mark" | wc -l | tr -d ' ')"
if [ "$made" -gt 0 ] && [ "$marked" = "$made" ]; then ok "the jobs made their $made temporary directories under the test's own, each marked"
elif [ "$made" -gt 0 ]; then bad "$marked of the jobs' $made temporary directories carry $mark: the last case would miss a leak"
else bad "the jobs made no temporary directory under the test's own: TMPDIR did not reach them"; fi
leaked="$(find "$caller_tmp" -mindepth 2 -maxdepth 2 -path "$caller_tmp/tmp.*/$mark" 2>/dev/null | sed 's|/[^/]*$||' | sort)"
if [ -z "$leaked" ]; then ok "no job's tmp.* directory where a bare mktemp -d lands ($caller_tmp)"
else bad "the jobs left tmp.* directories where a bare mktemp -d lands" "$leaked"; fi

echo "-- $fail failed, $pass passed"
[ "$fail" = 0 ]

#!/usr/bin/env bash
# scripts/clean-worktrees.sh (#1406) in temp repositories, with a fake `gh`
# that answers from JSON fixtures (its --jq filter run through jq, so the
# script's own filter is tested) and a fake `lsof` for the processes' working
# directories. Each case says what the list prints and, for --yes, what is
# still there afterwards: "nothing removed" is read from git, not assumed.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$root/scripts/clean-worktrees.sh"
command -v jq >/dev/null || { echo "  FAIL  jq is needed to run the fake gh's filters"; exit 1; }

work="$(mktemp -d)" || { echo "clean-worktrees-cases: could not make a temp folder" >&2; exit 1; }; trap 'rm -rf "$work"' EXIT
work="$(cd "$work" && pwd -P)"
mkdir -p "$work/bin"
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Fake gh: `pr list --head <b>` answers $FX/pr-<b>.json (slashes as _), or
# fails when $FX/gh_fail exists. $FX/on_gh, when present, runs once at the
# first call (a branch that moves, a pull request that merges meanwhile), and
# $FX/on_gh_<n> once at the n-th call.
fx="$FX"; jqf=""; head=""; args=("$@")
for ((i=0; i<${#args[@]}; i++)); do
  [ "${args[$i]}" = --jq ] && jqf="${args[$((i+1))]}"
  [ "${args[$i]}" = --head ] && head="${args[$((i+1))]}"
done
if [ -f "$fx/on_gh" ]; then mv "$fx/on_gh" "$fx/on_gh.ran"; bash "$fx/on_gh.ran"; fi
k=$(( $(cat "$fx/gh_calls" 2>/dev/null || echo 0) + 1 )); echo "$k" >"$fx/gh_calls"
if [ -f "$fx/on_gh_$k" ]; then mv "$fx/on_gh_$k" "$fx/on_gh_$k.ran"; bash "$fx/on_gh_$k.ran"; fi
[ ! -f "$fx/gh_fail" ] || { echo "HTTP 502: Bad Gateway" >&2; exit 1; }
case "$1 $2" in
  "pr list")
    f="$fx/pr-$(printf '%s' "$head" | tr / _).json"; [ -f "$f" ] || f="$fx/none.json"
    if [ -n "$jqf" ]; then jq -r "$jqf" "$f"; else cat "$f"; fi ;;
  *) echo "fake gh: unexpected: $*" >&2; exit 1 ;;
esac
EOF
cat >"$work/bin/lsof" <<'EOF'
#!/usr/bin/env bash
# Fake lsof: the shell running it, then each path in $FX/cwds, as `-F n` prints them.
printf 'p%s\nfcwd\nn%s\n' "$$" "/"
i=1; while IFS= read -r d; do i=$((i+1)); printf 'p%s\nfcwd\nn%s\n' "$((90000+i))" "$d"; done < <(cat "$FX/cwds" 2>/dev/null)
EOF
cat >"$work/bin/glab" <<'EOF'
#!/usr/bin/env bash
# Fake glab: `mr list --source-branch=<b>` answers $FX/mr-<b>.json (slashes as _).
fx="$FX"; jqf=""; b=""; args=("$@")
for ((i=0; i<${#args[@]}; i++)); do
  [ "${args[$i]}" = --jq ] && jqf="${args[$((i+1))]}"
  case "${args[$i]}" in --source-branch=*) b="${args[$i]#--source-branch=}" ;; esac
done
case "$1 $2" in
  "mr list")
    f="$fx/mr-$(printf '%s' "$b" | tr / _).json"; [ -f "$f" ] || f="$fx/none.json"
    if [ -n "$jqf" ]; then jq -r "$jqf" "$f"; else cat "$f"; fi ;;
  *) echo "fake glab: unexpected: $*" >&2; exit 1 ;;
esac
EOF
# Fake git (#1444): every `fetch` is logged to $FX/fetches and goes to the
# stub remote $FX/remote.git, never to the network: the remote keeps its name
# and its configuration (refspecs, prune), only origin's URL is rewritten to
# the stub for that call. With no stub remote it fails as an offline host
# does. Everything else is git.
printf '#!/usr/bin/env bash\nreal=%q\n' "$(command -v git)" >"$work/bin/git"
cat >>"$work/bin/git" <<'EOF'
args=("$@"); is_fetch=""
for a in "$@"; do [ "$a" = fetch ] && is_fetch=1; done
[ -n "$is_fetch" ] || exec "$real" "$@"
printf '%s\n' "$*" >>"$FX/fetches"
[ -d "$FX/remote.git" ] || { echo "fatal: unable to access 'https://example.invalid/o/r.git/': Could not resolve host" >&2; exit 128; }
exec "$real" -c "url.$FX/remote.git.insteadOf=https://github.com/o/r.git" -c "url.$FX/remote.git.insteadOf=https://gitlab.com/o/r.git" "${args[@]}"
EOF
chmod +x "$work/bin/gh" "$work/bin/lsof" "$work/bin/glab" "$work/bin/git"
export PATH="$work/bin:$PATH" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

fails=0
ok()  { echo "  ok    $1"; }
bad() { echo "  FAIL  $1"; fails=$((fails + 1)); }

# A fresh repository with an origin on github.com, one commit on main.
n=0
fresh() {
  n=$((n + 1)); R="$work/r$n"; FX="$work/fx$n"; export FX; mkdir -p "$R" "$FX"
  echo '[]' >"$FX/none.json"
  git -C "$R" init -q -b main && git -C "$R" commit -q --allow-empty -m init &&
    git -C "$R" remote add origin https://github.com/o/r.git && printf '.venv/\n__pycache__/\nnotes.txt\n' >"$R/.gitignore" &&
    git -C "$R" add .gitignore && git -C "$R" commit -q -m ignore
}
# worktree <slug>: a worktree on feat/<slug> with one commit of its own; prints its head.
worktree() {
  git -C "$R" worktree add -q -b "feat/$1" "$R/.claude/worktrees/$1" main 2>/dev/null &&
    git -C "$R/.claude/worktrees/$1" commit -q --allow-empty -m "$1" && git -C "$R/.claude/worktrees/$1" rev-parse HEAD
}
# pr <branch> <number> <state> <head>: the fixture gh answers for that branch.
pr() { printf '[{"number":%s,"state":"%s","headRefOid":"%s"}]\n' "$2" "$3" "$4" >"$FX/pr-$(printf '%s' "$1" | tr / _).json"; }
run() { (cd "$R" && "$script" "$@") 2>&1; }
plan_of() { sed -n 's/.*--yes --plan \([0-9a-f]*\).*/\1/p' <<<"$1" | tail -1; }
has_wt() { git -C "$R" worktree list --porcelain | grep -qxF "worktree $R/.claude/worktrees/$1"; }
has_br() { git -C "$R" rev-parse -q --verify "refs/heads/$1" >/dev/null; }
expect_line() { # <case> <output> <fixed text>...
  local c="$1" out="$2"; shift 2; local t
  for t in "$@"; do grep -qF -- "$t" <<<"$out" || { bad "$c: no line with '$t' in: $out"; return 1; }; done
  ok "$c"
}

# --- the list changes nothing, and names each verdict with its reason -------
fresh
h="$(worktree merged)"; pr feat/merged 12 MERGED "$h"
out="$(run)"; id="$(plan_of "$out")"
expect_line "merged pull request: would remove, the branch with it" "$out" "would remove  worktree .claude/worktrees/merged (feat/merged)" "pull request #12 merged" "the branch goes too"
[ -n "$id" ] && ok "the list ends with a plan id" || bad "no plan id at the end: $out"
has_wt merged && has_br feat/merged && ok "without --yes nothing is removed" || bad "the list removed something"
out="$(run --yes 2>&1)"; rc=$?
[ "$rc" -ne 0 ] && has_wt merged && ok "--yes without a plan id: refused, nothing removed" || bad "--yes without --plan: exit $rc: $out"
out="$(run --yes --plan "$id")"
! has_wt merged && ! has_br feat/merged && ok "--yes --plan removes the worktree and its branch" || bad "--yes --plan: $out"
grep -qF "removed       worktree .claude/worktrees/merged" <<<"$out" && ok "--yes names what it removed" || bad "--yes output: $out"

# --- keep reasons ------------------------------------------------------------
fresh
h="$(worktree open)"; pr feat/open 3 OPEN "$h"
h="$(worktree nopr)"
h="$(worktree ahead)"; pr feat/ahead 4 MERGED "$(git -C "$R" rev-parse "$h^")"
h="$(worktree dirty)"; pr feat/dirty 5 MERGED "$h"; echo x >"$R/.claude/worktrees/dirty/new.txt"
h="$(worktree busy)"; pr feat/busy 6 MERGED "$h"; echo "$R/.claude/worktrees/busy/sub" >"$FX/cwds"
h="$(worktree notes)"; pr feat/notes 7 MERGED "$h"; echo n >"$R/.claude/worktrees/notes/notes.txt"
h="$(worktree cache)"; pr feat/cache 8 MERGED "$h"; mkdir -p "$R/.claude/worktrees/cache/.venv" "$R/.claude/worktrees/cache/pkg/__pycache__"
touch "$R/.claude/worktrees/cache/.venv/x" "$R/.claude/worktrees/cache/pkg/__pycache__/m.pyc"
h="$(worktree closed)"; pr feat/closed 9 CLOSED "$h"
h="$(worktree gone)"; pr feat/gone 10 MERGED 0123456789abcdef0123456789abcdef01234567
h="$(worktree older)"; git -C "$R/.claude/worktrees/older" commit -q --allow-empty -m more; pr feat/older 11 MERGED "$(git -C "$R/.claude/worktrees/older" rev-parse HEAD)"
git -C "$R/.claude/worktrees/older" reset -q --hard HEAD^
git -C "$R" worktree add -q --detach "$R/.claude/worktrees/det" main
git -C "$R" branch feat/loose main; git -C "$R" commit -q --allow-empty -m on-main
git -C "$R" branch -f feat/loose HEAD; pr feat/loose 13 MERGED "$(git -C "$R" rev-parse HEAD)"
git -C "$R" checkout -q -b side; git -C "$R" checkout -q main
pr main 1 MERGED "$(git -C "$R" rev-parse HEAD)"
out="$(run)"
expect_line "open pull request: keep" "$out" "keep          worktree .claude/worktrees/open (feat/open)" "pull request #3 open"
expect_line "no pull request: keep" "$out" "keep          worktree .claude/worktrees/nopr (feat/nopr)" "no pull request"
expect_line "a commit after the pull request's last head: keep" "$out" "keep          worktree .claude/worktrees/ahead (feat/ahead)" "not the pull request's last head"
expect_line "a modified or untracked file: keep, named" "$out" "keep          worktree .claude/worktrees/dirty (feat/dirty)" "new.txt"
expect_line "a process inside: keep" "$out" "keep          worktree .claude/worktrees/busy (feat/busy)" "a process has its working directory inside"
expect_line "an ignored file that is not a cache: keep, named" "$out" "keep          worktree .claude/worktrees/notes (feat/notes)" "notes.txt" "--ignored-ok"
expect_line "only caches ignored: would remove, the caches named" "$out" "would remove  worktree .claude/worktrees/cache (feat/cache)" ".venv/" "pkg/__pycache__/"
expect_line "closed pull request: the worktree goes, the branch stays" "$out" "would remove  worktree .claude/worktrees/closed (feat/closed)" "pull request #9 closed" "the branch stays"
expect_line "the pull request's last head not here: keep" "$out" "keep          worktree .claude/worktrees/gone (feat/gone)" "0123456"
expect_line "HEAD an ancestor of the last head: would remove" "$out" "would remove  worktree .claude/worktrees/older (feat/older)"
expect_line "a branch with no worktree, merged: would remove" "$out" "would remove  branch feat/loose"
grep -qF "det" <<<"$out" && bad "a detached worktree was listed: $out" || ok "a detached worktree is never listed"
grep -qE "worktree $R |  main|branch main" <<<"$out" && bad "the main checkout or its branch was listed: $out" || ok "the main checkout and its branch are never listed"
expect_line "a loose branch with no pull request: keep" "$out" "keep          branch side" "no pull request"
out="$(run --ignored-ok)"
expect_line "--ignored-ok: the other ignored file no longer holds it back, still named" "$out" "would remove  worktree .claude/worktrees/notes (feat/notes)" "notes.txt"
touch "$FX/gh_fail"; out="$(run)"; rm "$FX/gh_fail"
expect_line "a pull request read that fails: keep, with the reason" "$out" "keep          worktree .claude/worktrees/closed (feat/closed)" "could not read" "502"
mv "$work/bin/lsof" "$work/lsof.off"; out="$(PATH="$work/bin:$(dirname "$(command -v jq)"):$(dirname "$(command -v git)"):/usr/bin:/bin" run)"; mv "$work/lsof.off" "$work/bin/lsof"
case "$(uname)" in
  Linux) ok "processes read from /proc on Linux (not checked here)" ;;
  *) expect_line "no way to read the processes: keep" "$out" "keep          worktree .claude/worktrees/cache (feat/cache)" "working directories" ;;
esac

# --- between the plan and --yes ---------------------------------------------
fresh
h="$(worktree a)"; pr feat/a 21 MERGED "$h"
h="$(worktree b)"; pr feat/b 22 OPEN "$h"
h="$(worktree c)"; pr feat/c 23 MERGED "$h"
h="$(worktree d)"; pr feat/d 24 MERGED "$h"
out="$(run)"; id="$(plan_of "$out")"
pr feat/b 22 MERGED "$(git -C "$R/.claude/worktrees/b" rev-parse HEAD)"
git -C "$R/.claude/worktrees/c" commit -q --allow-empty -m later; pr feat/c 23 MERGED "$(git -C "$R/.claude/worktrees/c" rev-parse HEAD)"
git -C "$R" worktree move "$R/.claude/worktrees/d" "$R/.claude/worktrees/d2"
out="$(run --yes --plan "$id")"
! has_wt a && ! has_br feat/a && ok "the planned worktree goes" || bad "planned worktree a: $out"
has_wt b && has_br feat/b && expect_line "a pull request that merged after the plan: kept, named" "$out" "keep          worktree .claude/worktrees/b (feat/b)" "not in plan $id" ||
  bad "b removed though not in the plan: $out"
has_wt c && has_br feat/c && expect_line "a branch that moved since the plan: kept, named" "$out" "keep          worktree .claude/worktrees/c (feat/c)" "moved" ||
  bad "c removed though its branch moved: $out"
has_wt d2 && has_br feat/d && expect_line "a worktree moved to another path: kept, named" "$out" "keep" "feat/d" ".claude/worktrees/d2" ||
  bad "d removed though it moved: $out"

# The branch that moves between the read and the deletion: the fake gh moves it
# while --yes reads the pull requests, after the worktree list was read.
fresh
git -C "$R" branch feat/e main; git -C "$R" commit -q --allow-empty -m e; git -C "$R" branch -f feat/e HEAD
e="$(git -C "$R" rev-parse feat/e)"; pr feat/e 31 MERGED "$e"
out="$(run)"; id="$(plan_of "$out")"
expect_line "a loose merged branch is listed" "$out" "would remove  branch feat/e"
printf 'git -C %q commit -q --allow-empty -m moved\ngit -C %q branch -f feat/e HEAD\n' "$R" "$R" >"$FX/on_gh"
out="$(run --yes --plan "$id")"
has_br feat/e && [ "$(git -C "$R" rev-parse feat/e)" != "$e" ] && expect_line "a branch that moved between the read and the deletion: kept, named" "$out" "keep          branch feat/e" ||
  bad "the moved branch was deleted: $out"

# A branch mid-rebase in a worktree: porcelain shows the worktree detached, and
# the branch is still that worktree's; never listed, never deleted.
fresh
h="$(worktree rb)"; echo a >"$R/.claude/worktrees/rb/f"; git -C "$R/.claude/worktrees/rb" add f; git -C "$R/.claude/worktrees/rb" commit -q -m rb-f
pr feat/rb 41 MERGED "$(git -C "$R/.claude/worktrees/rb" rev-parse HEAD)"
echo b >"$R/f"; git -C "$R" add f; git -C "$R" commit -q -m main-f
git -C "$R/.claude/worktrees/rb" rebase -q main >/dev/null 2>&1
git -C "$R" worktree list --porcelain | grep -q '^detached' || bad "setup: the rebase did not stop on its conflict"
out="$(run)"; id="$(plan_of "$out")"
grep -qF "feat/rb" <<<"$out" && bad "a branch being rebased in a worktree was listed: $out" || ok "a branch mid-rebase in a worktree is never listed"
(cd "$R" && "$script" --yes --plan "$id") >/dev/null 2>&1
has_br feat/rb && ok "a branch mid-rebase is not deleted" || bad "the branch being rebased was deleted"

# A branch being bisected in a worktree: BISECT_START holds its short name.
fresh
h="$(worktree bs)"; git -C "$R/.claude/worktrees/bs" commit -q --allow-empty -m bs2
pr feat/bs 42 MERGED "$(git -C "$R/.claude/worktrees/bs" rev-parse HEAD)"
git -C "$R/.claude/worktrees/bs" bisect start HEAD main >/dev/null 2>&1
out="$(run)"; id="$(plan_of "$out")"
grep -qF "feat/bs" <<<"$out" && bad "a branch being bisected in a worktree was listed: $out" || ok "a branch mid-bisect in a worktree is never listed"
(cd "$R" && "$script" --yes --plan "$id") >/dev/null 2>&1
has_br feat/bs && ok "a branch mid-bisect is not deleted" || bad "the branch being bisected was deleted"

# Ignored names are compared as whole names, never split or expanded: a name
# holding the plan's old separator, and one that is a glob, each stay one name.
fresh
h="$(worktree pipe)"; pr feat/pipe 61 MERGED "$h"
printf 'a|b\na\nb\n*\nnotes\n' >>"$R/.git/info/exclude"; echo x >"$R/.claude/worktrees/pipe/a|b"
out="$(run --ignored-ok)"; id="$(plan_of "$out")"
expect_line "an ignored name with | in it is one name, shown whole" "$out" "would remove  worktree .claude/worktrees/pipe (feat/pipe)" "a|b"
mv "$R/.claude/worktrees/pipe/a|b" "$R/.claude/worktrees/pipe/a"; echo y >"$R/.claude/worktrees/pipe/b"
out="$(run --yes --plan "$id")"
has_wt pipe && expect_line "two new files whose names join to the planned one: kept, named" "$out" "keep          worktree .claude/worktrees/pipe (feat/pipe)" "the plan did not show" ||
  bad "the worktree went with files the plan never showed: $out"
fresh
h="$(worktree glob)"; pr feat/glob 62 MERGED "$h"
printf '*\nnotes\n' >>"$R/.git/info/exclude"; echo n >"$R/.claude/worktrees/glob/notes"; echo n >"$R/notes"
out="$(run --ignored-ok)"; id="$(plan_of "$out")"
expect_line "a planned ignored file, --ignored-ok" "$out" "would remove  worktree .claude/worktrees/glob (feat/glob)" "notes"
mv "$R/.claude/worktrees/glob/notes" "$R/.claude/worktrees/glob/*"
out="$(run --yes --plan "$id")"
has_wt glob && expect_line "a new ignored file named * is not expanded into a planned name: kept" "$out" "keep          worktree .claude/worktrees/glob (feat/glob)" "the plan did not show" ||
  bad "an ignored * was expanded against the folder and the worktree went: $out"

# Two worktrees on one branch (git worktree add -f): removing one leaves the branch.
fresh
h="$(worktree w1)"; git -C "$R" worktree add -q -f "$R/.claude/worktrees/w2" feat/w1 2>/dev/null
echo x >"$R/.claude/worktrees/w2/f2"; pr feat/w1 51 MERGED "$h"
out="$(run)"; id="$(plan_of "$out")"
expect_line "a branch another worktree also has: the worktree goes, the branch stays" "$out" "would remove  worktree .claude/worktrees/w1 (feat/w1)" "the branch stays"
(cd "$R" && "$script" --yes --plan "$id") >/dev/null 2>&1
has_br feat/w1 && has_wt w2 && ok "the shared branch is kept" || bad "the branch another worktree has was deleted"

# A tag with a branch's name: the branch checked out in the main checkout stays unlisted.
fresh
git -C "$R" tag main
out="$(run)"
grep -qF "heads/main" <<<"$out" && bad "a checked-out branch with a tag of its name was listed: $out" || ok "a tag named like a checked-out branch changes nothing"

# A planned loose branch that a worktree checks out, at the same commit, while
# --yes reads the pull requests: read again just before the deletion, kept.
fresh
git -C "$R" branch feat/t main; git -C "$R" commit -q --allow-empty -m t; git -C "$R" branch -f feat/t HEAD
pr feat/t 71 MERGED "$(git -C "$R" rev-parse feat/t)"
out="$(run)"; id="$(plan_of "$out")"
expect_line "a loose merged branch is listed (for the checkout race)" "$out" "would remove  branch feat/t"
printf 'git -C %q worktree add -q %q feat/t\n' "$R" "$R/.claude/worktrees/t" >"$FX/on_gh"
out="$(run --yes --plan "$id")"
has_br feat/t && git -C "$R/.claude/worktrees/t" rev-parse -q --verify HEAD >/dev/null &&
  expect_line "a branch checked out by a worktree during --yes: kept, named" "$out" "keep          branch feat/t" "checked out" ||
  bad "the branch a worktree checked out during --yes was deleted: $out"

# Local edits hidden by index flags: the worktree is compared with HEAD through
# an index of its own, with no flags, so an edit the worktree's index hides is
# still a change.
fresh
for flag in assume-unchanged skip-worktree; do
  h="$(worktree "$flag")"; w="$R/.claude/worktrees/$flag"
  echo one >"$w/config"; git -C "$w" add config; git -C "$w" commit -q -m config
  pr "feat/$flag" 81 MERGED "$(git -C "$w" rev-parse HEAD)"
  git -C "$w" update-index "--$flag" config; echo two >"$w/config"
done
git -C "$R/.claude/worktrees/assume-unchanged" status --porcelain | grep -q . && bad "setup: assume-unchanged did not hide the edit from status"
out="$(run)"; id="$(plan_of "$out")"
expect_line "an edit hidden by --assume-unchanged: keep, named" "$out" "keep          worktree .claude/worktrees/assume-unchanged (feat/assume-unchanged)" "config"
expect_line "an edit hidden by --skip-worktree: keep, named" "$out" "keep          worktree .claude/worktrees/skip-worktree (feat/skip-worktree)" "config"
pr feat/assume-unchanged 81 MERGED "$(git -C "$R/.claude/worktrees/assume-unchanged" rev-parse HEAD)"
(cd "$R" && "$script" --yes --plan "${id:-0}") >/dev/null 2>&1
[ "$(cat "$R/.claude/worktrees/assume-unchanged/config" 2>/dev/null)" = two ] && [ "$(cat "$R/.claude/worktrees/skip-worktree/config" 2>/dev/null)" = two ] &&
  ok "hidden edits survive --yes" || bad "an edit hidden by an index flag was removed with its worktree"
# A flag on an unchanged file hides nothing: the worktree is removable.
fresh
h="$(worktree flagclean)"; w="$R/.claude/worktrees/flagclean"
echo one >"$w/config"; git -C "$w" add config; git -C "$w" commit -q -m config
pr feat/flagclean 82 MERGED "$(git -C "$w" rev-parse HEAD)"; git -C "$w" update-index --assume-unchanged config
out="$(run)"
expect_line "a flag on an unchanged file: still removable" "$out" "would remove  worktree .claude/worktrees/flagclean (feat/flagclean)"

# The local checks run again just before each removal, not only in the read of
# every worktree before the first removal: what changes during --yes is seen.
fresh
for w in r1 r2; do h="$(worktree "$w")"; pr "feat/$w" 91 MERGED "$h"; done
printf 'notes.txt\n' >>"$R/.git/info/exclude"
out="$(run)"; id="$(plan_of "$out")"
expect_line "two merged worktrees are listed" "$out" "would remove  worktree .claude/worktrees/r1" "would remove  worktree .claude/worktrees/r2"
rm -f "$FX/gh_calls"; printf 'echo n >%q\n' "$R/.claude/worktrees/r1/notes.txt" >"$FX/on_gh_2"
out="$(run --yes --plan "$id")"
[ -f "$R/.claude/worktrees/r1/notes.txt" ] && expect_line "an ignored file made in one worktree while another is read: kept, named" "$out" "keep          worktree .claude/worktrees/r1 (feat/r1)" "notes.txt" ||
  bad "an ignored file made during --yes went with its worktree: $out"
fresh
h="$(worktree det2)"; pr feat/det2 92 MERGED "$h"
out="$(run)"; id="$(plan_of "$out")"
rm -f "$FX/gh_calls"; w="$R/.claude/worktrees/det2"
printf 'git -C %q checkout -q --detach\necho u >%q\ngit -C %q add u\ngit -C %q commit -q -m unpublished\n' "$w" "$w/u" "$w" "$w" >"$FX/on_gh_1"
out="$(run --yes --plan "$id")"
has_wt det2 && expect_line "a worktree that detached and committed during --yes: kept, named" "$out" "keep          worktree .claude/worktrees/det2" ||
  bad "a worktree whose HEAD changed during --yes was removed: $out"

# A cache name is matched whole, against each entry: a name made of two cache
# names with a space between is not a cache.
fresh
h="$(worktree twocache)"; pr feat/twocache 93 MERGED "$h"
printf 'venv node_modules\n' >>"$R/.git/info/exclude"; echo notes >"$R/.claude/worktrees/twocache/venv node_modules"
out="$(run)"; id="$(plan_of "$out")"
expect_line "a name made of two cache names: not a cache, keep" "$out" "keep          worktree .claude/worktrees/twocache (feat/twocache)" "venv node_modules"
(cd "$R" && "$script" --yes --plan "${id:-0}") >/dev/null 2>&1
[ -f "$R/.claude/worktrees/twocache/venv node_modules" ] && ok "that file survives --yes" || bad "a file named like two caches was removed"

# An ignored folder git does not list file by file (a repository inside it):
# what is in it cannot be shown, so its worktree stays, --ignored-ok or not.
fresh
h="$(worktree nested)"; pr feat/nested 94 MERGED "$h"
printf 'private/\n' >>"$R/.git/info/exclude"; git init -q "$R/.claude/worktrees/nested/private"; echo a >"$R/.claude/worktrees/nested/private/first"
out="$(run --ignored-ok)"; id="$(plan_of "$out")"
expect_line "an ignored repository inside: keep, even with --ignored-ok" "$out" "keep          worktree .claude/worktrees/nested (feat/nested)" "private/"
echo b >"$R/.claude/worktrees/nested/private/second"
(cd "$R" && "$script" --yes --plan "${id:-0}") >/dev/null 2>&1
[ -f "$R/.claude/worktrees/nested/private/second" ] && ok "files in it survive --yes" || bad "a file in an ignored inner repository was removed"

# --- a last head that is not here: fetched once, objects only (#1444) --------
# host_merge <n> <ref>: the commit the host makes when it brings the head of
# worktree <n> up to date (a merge of a base that moved), built in a clone of
# its own and served by the stub remote only under <ref>: this repository
# never holds it. Prints the commit.
host_merge() {
  local b="$FX/build-$1" base
  git clone -q "$R" "$b" && git -C "$b" checkout -q --detach origin/main && git -C "$b" commit -q --allow-empty -m "base moves" &&
    base="$(git -C "$b" rev-parse HEAD)" && git -C "$b" checkout -q -b up "origin/feat/$1" &&
    git -C "$b" merge -q --no-ff -m "Merge main into feat/$1" "$base" &&
    { [ -d "$FX/remote.git" ] || git init -q --bare "$FX/remote.git"; } &&
    git -C "$b" push -q "$FX/remote.git" "HEAD:$2" && git -C "$b" rev-parse HEAD
}
fetches() { if [ -f "$FX/fetches" ]; then wc -l <"$FX/fetches" | tr -d ' '; else echo 0; fi; }
state_of() { git -C "$R" for-each-ref --format='%(refname) %(objectname)'; cat "$R/.git/FETCH_HEAD" 2>/dev/null; }

fresh
h="$(worktree hm)"; m="$(host_merge hm refs/pull/41/head)"; pr feat/hm 41 MERGED "$m"
h2="$(worktree plain)"; pr feat/plain 42 MERGED "$h2"
# A refspec that maps pull-request refs, and prune: the fetch must still write no ref.
git -C "$R" config --add remote.origin.fetch '+refs/pull/*/head:refs/remotes/origin/pr/*'; git -C "$R" config fetch.prune true
git -C "$R" update-ref refs/remotes/origin/stale "$h2"
git -C "$R" cat-file -e "$m^{commit}" 2>/dev/null && bad "the host's merge is here before the list: the case tests nothing" || ok "the host's merge is not here before the list"
printf '0000000000000000000000000000000000000000\t\tnot-for-merge\ta fetch before this run\n' >"$R/.git/FETCH_HEAD"
before="$(state_of)"; out="$(run)"; id="$(plan_of "$out")"; after="$(state_of)"
expect_line "a merged pull request whose last head is a host's merge, not here: fetched, would remove" "$out" \
  "would remove  worktree .claude/worktrees/hm (feat/hm)" "pull request #41 merged"
[ "$(fetches)" = 1 ] && grep -qF "refs/pull/41/head" "$FX/fetches" && ok "one fetch, of refs/pull/41/head, only for the entry that could not be compared" ||
  bad "fetches: $(cat "$FX/fetches" 2>/dev/null)"
grep -qF -- "--no-write-fetch-head" "$FX/fetches" && grep -qF -- "--refmap=" "$FX/fetches" && grep -qF -- "--no-auto-maintenance" "$FX/fetches" && ok "the fetch writes no FETCH_HEAD, maps to no ref, runs no maintenance" || bad "fetch options: $(cat "$FX/fetches" 2>/dev/null)"
[ "$before" = "$after" ] && ok "no ref and no FETCH_HEAD changed (read before and after)" || bad "refs or FETCH_HEAD changed: $before / $after"
out="$(run)"; [ "$(fetches)" = 1 ] && ok "a second list fetches nothing: the commit is here now" || bad "a second list fetched again: $(cat "$FX/fetches")"
out="$(run --yes --plan "$id")"
! has_wt hm && ! has_br feat/hm && ok "--yes --plan removes it, as the list said" || bad "--yes --plan after a fetch: $out"

fresh
h="$(worktree off)"; pr feat/off 43 MERGED 0123456789abcdef0123456789abcdef01234567
out="$(run)"; id="$(sed -n 's/^plan \([0-9a-f]*\): .*/\1/p' <<<"$out")"
expect_line "GitHub, the fetch fails: keep, with the command to run" "$out" "keep          worktree .claude/worktrees/off (feat/off)" \
  "git fetch origin refs/pull/43/head" "Could not resolve host"
[ "$(fetches)" = 1 ] && ok "a failed fetch runs once" || bad "fetches after a failure: $(fetches)"
m="$(host_merge off refs/pull/43/head)"; pr feat/off 43 MERGED "$m"
out="$(run --yes --plan "$id")"
has_wt off && expect_line "--yes --plan with a plan that kept it: still kept, though the fetch now works" "$out" "keep          worktree .claude/worktrees/off (feat/off)" "not in plan $id" ||
  bad "an entry the plan kept was removed: $out"

fresh
h="$(worktree other)"; m="$(host_merge other refs/pull/44/head)"; pr feat/other 44 MERGED 0123456789abcdef0123456789abcdef01234567
out="$(run)"
expect_line "the fetch works but brings another commit: keep, with the command" "$out" "keep          worktree .claude/worktrees/other (feat/other)" \
  "0123456" "git fetch origin refs/pull/44/head"

fresh
git -C "$R" remote set-url origin https://gitlab.com/o/r.git
h="$(worktree glm)"; m="$(host_merge glm refs/merge-requests/7/head)"
printf '[{"iid":7,"state":"merged","sha":"%s"}]\n' "$m" >"$FX/mr-feat_glm.json"
h="$(worktree gloff)"; printf '[{"iid":8,"state":"merged","sha":"0123456789abcdef0123456789abcdef01234567"}]\n' >"$FX/mr-feat_gloff.json"
out="$(run)"
expect_line "GitLab: the last head fetched from refs/merge-requests/<iid>/head: would remove" "$out" "would remove  worktree .claude/worktrees/glm (feat/glm)"
expect_line "GitLab, the fetch brings no such commit: keep, with the GitLab command" "$out" "keep          worktree .claude/worktrees/gloff (feat/gloff)" \
  "git fetch origin refs/merge-requests/8/head"
mv "$FX/remote.git" "$FX/remote.off"; out="$(run)"
expect_line "GitLab, the fetch fails: keep, with the GitLab command" "$out" "keep          worktree .claude/worktrees/gloff (feat/gloff)" \
  "git fetch origin refs/merge-requests/8/head" "Could not resolve host"

# --help names both forms, and says what the list may write (#1444).
out="$("$script" --help 2>&1)"
expect_line "--help: the list, what it may fetch, and --yes --plan" "$out" "removes nothing, may fetch a pull request's head (objects only)" "--yes --plan <id>"

# A plan id that is not one: refused.
out="$(run --yes --plan deadbeef0000)"; rc=$?
[ "$rc" -ne 0 ] && ok "an unknown plan id: refused" || bad "unknown plan id: exit $rc: $out"

# --- dist/, what `uv build` writes before a pull request (#1472, #799 F59) ---
fresh
printf 'dist/\n' >>"$R/.gitignore"; git -C "$R" commit -q -am "ignore dist"
h="$(worktree built)"; pr feat/built 20 MERGED "$h"
mkdir -p "$R/.claude/worktrees/built/dist"; touch "$R/.claude/worktrees/built/dist/p-0.1.0-py3-none-any.whl" "$R/.claude/worktrees/built/dist/p-0.1.0.tar.gz"
h="$(worktree builtnotes)"; pr feat/builtnotes 21 MERGED "$h"
mkdir -p "$R/.claude/worktrees/builtnotes/dist"; touch "$R/.claude/worktrees/builtnotes/dist/p.whl"; echo n >"$R/.claude/worktrees/builtnotes/notes.txt"
h="$(worktree disttracked)"; mkdir -p "$R/.claude/worktrees/disttracked/dist"; echo t >"$R/.claude/worktrees/disttracked/dist/kept.txt"
git -C "$R/.claude/worktrees/disttracked" add -f dist/kept.txt && git -C "$R/.claude/worktrees/disttracked" commit -q -m "a tracked dist"
h="$(git -C "$R/.claude/worktrees/disttracked" rev-parse HEAD)"; pr feat/disttracked 23 MERGED "$h"
echo changed >"$R/.claude/worktrees/disttracked/dist/kept.txt"
out="$(run)"
expect_line "only dist/ ignored: would remove without --ignored-ok, dist/ named" "$out" "would remove  worktree .claude/worktrees/built (feat/built)" "dist/"
expect_line "dist/ and another ignored file: keep, the other named" "$out" "keep          worktree .claude/worktrees/builtnotes (feat/builtnotes)" "not caches: notes.txt;"
grep -F "worktree .claude/worktrees/builtnotes" <<<"$out" | grep -qF "dist" &&
  bad "dist/ was named in the line that keeps it: $out" || ok "  and its line does not name dist/"
expect_line "a tracked dist modified: keep, as before" "$out" "keep          worktree .claude/worktrees/disttracked (feat/disttracked)" "dist/kept.txt"

out="$(run --yes --plan "$(plan_of "$out")")"
! has_wt built && has_wt builtnotes && has_wt disttracked && ok "--yes removes the worktree with only dist/ ignored, and keeps the other two" ||
  bad "--yes with dist/: $out"

# A repository inside an ignored dist/ (a site's branch checked out there) is
# work the list cannot show: kept, --ignored-ok or not, and it survives --yes.
fresh
printf 'dist/\n' >>"$R/.gitignore"; git -C "$R" commit -q -am "ignore dist"
h="$(worktree site)"; pr feat/site 25 MERGED "$h"
mkdir -p "$R/.claude/worktrees/site/dist/site"; git -C "$R/.claude/worktrees/site/dist/site" init -q &&
  echo hand >"$R/.claude/worktrees/site/dist/site/hand.txt" && git -C "$R/.claude/worktrees/site/dist/site" add hand.txt &&
  git -C "$R/.claude/worktrees/site/dist/site" -c user.name=t -c user.email=t@e commit -q -m hand
h="$(worktree deepsite)"; pr feat/deepsite 26 MERGED "$h"
mkdir -p "$R/.claude/worktrees/deepsite/web/dist/site"; git -C "$R/.claude/worktrees/deepsite/web/dist/site" init -q &&
  echo hand >"$R/.claude/worktrees/deepsite/web/dist/site/hand.txt"
# The review on #1481: a repository rooted at dist/ itself, with a commit not
# pushed anywhere; a .git file (a worktree's or a submodule's) under dist/;
# a repository deeper in it.
h="$(worktree rootsite)"; pr feat/rootsite 27 MERGED "$h"
git -C "$R/.claude/worktrees/rootsite" init -q dist 2>/dev/null || git init -q "$R/.claude/worktrees/rootsite/dist"
echo hand >"$R/.claude/worktrees/rootsite/dist/hand.txt" && git -C "$R/.claude/worktrees/rootsite/dist" add hand.txt &&
  git -C "$R/.claude/worktrees/rootsite/dist" -c user.name=t -c user.email=t@e commit -q -m unpushed
h="$(worktree gitfile)"; pr feat/gitfile 28 MERGED "$h"
mkdir -p "$R/.claude/worktrees/gitfile/dist/linked"; echo "gitdir: $work/elsewhere.git" >"$R/.claude/worktrees/gitfile/dist/linked/.git"
echo hand >"$R/.claude/worktrees/gitfile/dist/linked/hand.txt"
h="$(worktree deeper)"; pr feat/deeper 29 MERGED "$h"
mkdir -p "$R/.claude/worktrees/deeper/dist/a/b/site"; git -C "$R/.claude/worktrees/deeper/dist/a/b/site" init -q &&
  echo hand >"$R/.claude/worktrees/deeper/dist/a/b/site/hand.txt"
# Round 2 on #1481: a bare repository at dist/ itself, a commit only there;
# one deeper. Neither holds a .git.
h="$(worktree bare)"; pr feat/bare 31 MERGED "$h"
git init -q --bare "$R/.claude/worktrees/bare/dist" && git -C "$R" push -q "$R/.claude/worktrees/bare/dist" main:refs/heads/only-here 2>/dev/null
h="$(worktree deepbare)"; pr feat/deepbare 32 MERGED "$h"
mkdir -p "$R/.claude/worktrees/deepbare/dist/mirror"; git init -q --bare "$R/.claude/worktrees/deepbare/dist/mirror/site.git"
# Round 3: another version control's data, and a .git spelled otherwise.
h="$(worktree hg)"; pr feat/hg 33 MERGED "$h"
mkdir -p "$R/.claude/worktrees/hg/dist/site/.hg/store"; touch "$R/.claude/worktrees/hg/dist/site/.hg/requires"; echo hand >"$R/.claude/worktrees/hg/dist/site/hand.txt"
h="$(worktree upgit)"; pr feat/upgit 34 MERGED "$h"
mkdir -p "$R/.claude/worktrees/upgit/dist/site"; echo "gitdir: $work/elsewhere.git" >"$R/.claude/worktrees/upgit/dist/site/.GIT"; echo hand >"$R/.claude/worktrees/upgit/dist/site/hand.txt"
h="$(worktree locked)"; pr feat/locked 30 MERGED "$h"
mkdir -p "$R/.claude/worktrees/locked/dist/sub"; touch "$R/.claude/worktrees/locked/dist/sub/x"; chmod 000 "$R/.claude/worktrees/locked/dist/sub"
out="$(run --ignored-ok)"; id="$(plan_of "$out")"
expect_line "a repository rooted at an ignored dist/: keep, even with --ignored-ok" "$out" "keep          worktree .claude/worktrees/rootsite (feat/rootsite)" "may hold a repository, so what is in it cannot be shown: dist/ (found .git)"
expect_line "a .git file under an ignored dist/: keep" "$out" "keep          worktree .claude/worktrees/gitfile (feat/gitfile)" "cannot be shown: dist/linked/ (found .git)"
if [ "$(id -u)" = 0 ]; then ok "an unreadable dist/ (root reads everything: not checked)"
else expect_line "a dist/ that cannot be read whole: keep" "$out" "keep          worktree .claude/worktrees/locked (feat/locked)" "could not read dist/ whole"; fi
expect_line "a bare repository at an ignored dist/: keep" "$out" "keep          worktree .claude/worktrees/bare (feat/bare)" "may hold a repository" "dist/"
expect_line "a bare repository deeper in an ignored dist/: keep" "$out" "keep          worktree .claude/worktrees/deepbare (feat/deepbare)" "may hold a repository" "dist/mirror/site.git/"
expect_line "another version control's data in an ignored dist/: keep" "$out" "keep          worktree .claude/worktrees/hg (feat/hg)" "dist/site/ (found .hg)"
expect_line "a .git spelled .GIT in an ignored dist/: keep" "$out" "keep          worktree .claude/worktrees/upgit (feat/upgit)" "dist/site/ (found .GIT)"
expect_line "a repository deeper in an ignored dist/: keep" "$out" "keep          worktree .claude/worktrees/deeper (feat/deeper)" "cannot be shown: dist/a/b/site/ (found .git)"
expect_line "a repository inside an ignored dist/: keep, even with --ignored-ok" "$out" "keep          worktree .claude/worktrees/site (feat/site)" "dist/site/"
expect_line "a repository inside a nested ignored dist/: keep" "$out" "keep          worktree .claude/worktrees/deepsite (feat/deepsite)" "web/dist/site/"
run --yes --plan "$id" >/dev/null
[ -f "$R/.claude/worktrees/site/dist/site/hand.txt" ] && [ -f "$R/.claude/worktrees/deepsite/web/dist/site/hand.txt" ] &&
  [ -d "$R/.claude/worktrees/rootsite/dist/.git" ] && [ -f "$R/.claude/worktrees/gitfile/dist/linked/hand.txt" ] &&
  [ -f "$R/.claude/worktrees/deeper/dist/a/b/site/hand.txt" ] &&
  [ -f "$R/.claude/worktrees/hg/dist/site/hand.txt" ] && [ -f "$R/.claude/worktrees/upgit/dist/site/hand.txt" ] &&
  git -C "$R/.claude/worktrees/bare/dist" rev-parse -q --verify refs/heads/only-here >/dev/null && [ -d "$R/.claude/worktrees/deepbare/dist/mirror/site.git/objects" ] &&
  ok "  their files survive --yes" || bad "a repository inside an ignored dist/ was removed"
chmod 755 "$R/.claude/worktrees/locked/dist/sub"

# An untracked dist/ that no .gitignore ignores holds the worktree back.
fresh
h="$(worktree loose)"; pr feat/loose 24 MERGED "$h"
mkdir -p "$R/.claude/worktrees/loose/dist"; touch "$R/.claude/worktrees/loose/dist/p.whl"
out="$(run)"
expect_line "an untracked dist/ that is not ignored: keep, as before" "$out" "keep          worktree .claude/worktrees/loose (feat/loose)" "dist/"

# The script never runs rm and never forces a removal.
grep -nE '(^|[^-])\brm\b|--force|\bworktree remove -f' "$script" | grep -v '^[0-9]*: *#' >/dev/null &&
  bad "the script names rm or --force: $(grep -nE '(^|[^-])\brm\b|--force' "$script" | grep -v '^[0-9]*: *#')" || ok "no rm and no --force in the script"

[ "$fails" -eq 0 ] || { echo "clean-worktrees-cases: $fails failed"; exit 1; }
echo "clean-worktrees-cases: all passed"

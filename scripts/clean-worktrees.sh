#!/usr/bin/env bash
# List the worktrees and local branches whose pull request is merged or
# closed, and remove only what a person saw listed (#1406). Run in any folder
# of the repository:
#
#   clean-worktrees.sh [--ignored-ok]      list; removes nothing, may fetch a pull request's head (objects only); ends with a plan id
#   clean-worktrees.sh --yes --plan <id>   remove what that plan listed, nothing else
#
# The list prints one line per worktree and per branch, `would remove` or
# `keep`, each with its reason, and keeps that list under the repository's git
# folder as the plan. What the list may write besides the plan: the objects of
# a pull request's last head that is not here (#1444). A head the host made
# (its "Update branch", a rebase) lives only under the pull request's ref once
# the branch is deleted, so a plain `git fetch` never brings it. When the
# comparison below cannot be made, the list fetches that ref from origin once
# for the entry (`refs/pull/<n>/head` on GitHub, `refs/merge-requests/<iid>/head`
# on GitLab) with --no-write-fetch-head, an empty --refmap (so no configured
# refspec maps it to a ref) and --no-auto-maintenance: objects only, no ref, no
# FETCH_HEAD, no working tree, no gc. A fetch that fails, or that does not
# bring the commit, keeps the entry, and its reason names the command to run. A worktree is removable only when all hold:
#   - its branch's pull request is merged, or closed: then the worktree goes
#     and the branch stays;
#   - its HEAD is that pull request's last head, or an ancestor of it;
#   - it has no modified or untracked file;
#   - no process has its working directory inside it (lsof, or /proc on
#     Linux; a process of another user that /proc hides is not seen);
#   - it holds no ignored file other than a cache, an environment or a build
#     output a command rebuilds (CACHES below, matched exactly by name; `dist`
#     is what `uv build` or a JavaScript build writes), unless --ignored-ok is
#     given after the person read the names the line shows.
# A branch no worktree has checked out is removable when its pull request is
# merged and its tip is that pull request's last head or an ancestor of it.
# Every read that fails is `keep`, with the reason: a pull request read, a
# commit that is not here and that the fetch above does not bring, a status,
# the processes. The main checkout, a
# detached worktree and a branch any worktree has checked out (a branch being
# rebased or bisected there included) are never listed. A branch two
# worktrees share stays when one of them goes.
#
# --yes --plan <id> reads everything again and removes only an entry of that
# plan whose path, branch and commit still match and which is still removable;
# anything else (a branch that moved, a worktree at another path, a pull
# request that merged after the plan) is kept and named. Removal is
# `git worktree remove` without force, then a branch ref deleted on condition
# that it still names the plan's commit. Remote branches are never touched.
#
# The pull request is read with `gh` when origin is on github.com, with `glab`
# (merge requests) when origin's host has "gitlab" in its name; any other host
# keeps everything. Exit 0 after a list or a --yes run (keeps included), 1 for
# an unknown plan or a repository that cannot be read, 2 for a usage error.
set -uo pipefail

# Caches and environments a command rebuilds: an ignored path whose name is one
# of these does not hold a worktree back (.DS_Store: Finder writes it again;
# dist: `uv build`, or a JavaScript build, writes it again, #1472). Only an
# ignored one: a tracked or untracked dist holds the worktree back as before.
CACHES=".venv venv node_modules __pycache__ .pytest_cache .mypy_cache .ruff_cache .hypothesis .tox .nox .coverage htmlcov .next dist .DS_Store"

usage() { sed -n '6,7p' "$0" | sed 's/^# *//' >&2; exit 2; }
yes=""; plan=""; ignored_ok=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --yes) yes=1 ;;
    --plan) [ "$#" -ge 2 ] || usage; plan="$2"; shift ;;
    --ignored-ok) ignored_ok=1 ;;
    -h|--help) usage ;;
    *) echo "clean-worktrees: unknown argument: $1" >&2; usage ;;
  esac
  shift
done
if [ -n "$yes" ] && [ -z "$plan" ]; then
  echo "clean-worktrees: --yes needs --plan <id>, the id the list printed: run without --yes first, and read the list" >&2; exit 2
fi
[ -z "$plan" ] || [ -n "$yes" ] || { echo "clean-worktrees: --plan goes with --yes" >&2; exit 2; }

# The git folder all worktrees share, made absolute here (an older git has no
# --path-format).
common="$(git rev-parse --git-common-dir 2>/dev/null)" && [ -n "$common" ] && common="$(cd "$common" 2>/dev/null && pwd -P)" ||
  { echo "clean-worktrees: not in a git repository" >&2; exit 1; }
porcelain="$(git worktree list --porcelain 2>&1)" || { echo "clean-worktrees: could not list the worktrees: $porcelain" >&2; exit 1; }
main="$(sed -n '1s/^worktree //p' <<<"$porcelain")"
plans="$common/plinth-clean-worktrees"
plan_file=""
if [ -n "$plan" ]; then
  case "$plan" in *[!0-9a-f]*|"") echo "clean-worktrees: not a plan id: $plan" >&2; exit 1 ;; esac
  plan_file="$plans/$plan.tsv"
  [ -f "$plan_file" ] || { echo "clean-worktrees: no plan $plan in this repository: run the list again" >&2; exit 1; }
fi

TAB="$(printf '\t')"
short() { printf '%s' "${1:0:7}"; }
shown() { case "$1" in "$main"/*) printf '%s' "${1#"$main"/}" ;; *) printf '%s' "$1" ;; esac; }

# Where the pull requests are read.
url="$(git -C "$main" remote get-url origin 2>/dev/null || true)"
host="$(sed -E 's#^[a-z+]+://##; s#^[^@/]*@##; s#[:/].*##' <<<"$url")"
reader=""; no_reader=""
case "$host" in
  "") no_reader="no origin remote, so no pull request can be read" ;;
  github.com) if command -v gh >/dev/null; then reader=gh; else no_reader="gh is not installed"; fi ;;
  *gitlab*) if command -v glab >/dev/null; then reader=glab; else no_reader="glab is not installed"; fi ;;
  *) no_reader="origin is on $host, which this script does not read" ;;
esac

# pr_read <branch>: pr_state (open, merged, closed, none or fail), pr_num,
# pr_head, pr_err. An open one wins; otherwise the highest number.
pr_read() {
  local out rows line num state head
  pr_state=fail; pr_num=""; pr_head=""; pr_err=""
  if [ -z "$reader" ]; then pr_err="$no_reader"; return; fi
  if [ "$reader" = gh ]; then
    out="$(cd "$main" && gh pr list --head "$1" --state all --limit 100 --json number,state,headRefOid \
      --jq '.[] | [.number, .state, .headRefOid] | @tsv' 2>&1)" || { pr_err="$(head -n1 <<<"$out")"; return; }
  else
    out="$(cd "$main" && glab mr list --all --source-branch="$1" -F json \
      --jq '.[] | [.iid, (.state | if . == "opened" or . == "locked" then "OPEN" else ascii_upcase end), .sha] | @tsv' 2>&1)" ||
      { pr_err="$(head -n1 <<<"$out")"; return; }
  fi
  rows="$(grep -E "^[0-9]+${TAB}(OPEN|MERGED|CLOSED)${TAB}[0-9a-f]{40}$" <<<"$out" || true)"
  if grep -qvE "^[0-9]+${TAB}(OPEN|MERGED|CLOSED)${TAB}[0-9a-f]{40}$|^$" <<<"$out"; then
    pr_err="an answer this script does not read: $(head -n1 <<<"$out")"; return
  fi
  pr_state=none
  line="$(grep -E "${TAB}OPEN${TAB}" <<<"$rows" | sort -n | tail -n1)"
  [ -n "$line" ] || line="$(sort -n <<<"$rows" | tail -n1)"
  [ -n "$line" ] || return
  IFS="$TAB" read -r num state head <<<"$line"
  pr_num="$num"; pr_head="$head"
  case "$state" in OPEN) pr_state=open ;; MERGED) pr_state=merged ;; CLOSED) pr_state=closed ;; esac
}

# pr_reason <commit>: sets why (empty when the pull request lets it go):
# merged or closed, and the commit its last head or an ancestor of it.
pr_reason() {
  why=""
  case "$pr_state" in
    fail) why="could not read the pull requests: $pr_err"; return ;;
    none) why="no pull request has this branch as its head"; return ;;
    open) why="pull request #$pr_num open"; return ;;
  esac
  local rc ref out
  git -C "$main" merge-base --is-ancestor "$1" "$pr_head" 2>/dev/null; rc=$?
  if [ "$rc" -gt 1 ]; then
    # Not comparable: fetch the pull request's own ref once, objects only.
    if [ "$reader" = gh ]; then ref="refs/pull/$pr_num/head"; else ref="refs/merge-requests/$pr_num/head"; fi
    if out="$(GIT_TERMINAL_PROMPT=0 git -C "$main" fetch -q --no-tags --no-recurse-submodules --no-auto-maintenance --no-write-fetch-head --refmap= origin "$ref" 2>&1)"; then
      git -C "$main" merge-base --is-ancestor "$1" "$pr_head" 2>/dev/null; rc=$?
      out="the fetch did not bring it"
    else
      out="fetching it failed: $(head -n1 <<<"$out")"
    fi
  fi
  case $rc in
    0) ;;
    1) why="$(short "$1") is not the pull request's last head ($(short "$pr_head")) or an ancestor of it: commits made after pull request #$pr_num" ;;
    *) why="pull request #$pr_num's last head $(short "$pr_head") is not in this repository and $out, so it cannot be compared; bring it with git fetch origin $ref (from another remote when the pull request is in another repository), then list again" ;;
  esac
}

# The processes' working directories, read once.
read_cwds() {
  cwds=""; cwd_fail=""
  if command -v lsof >/dev/null; then cwds="$(lsof -a -d cwd -F n 2>/dev/null | sed -n 's/^n//p')"
  elif [ -d /proc/self ]; then cwds="$(for p in /proc/[0-9]*; do readlink "$p/cwd" 2>/dev/null; done)"; fi
  [ -n "$cwds" ] || cwd_fail="could not read the processes' working directories (no lsof, no /proc)"
}
read_cwds

# is_cache <path>: its last name is one entry of CACHES, compared whole.
is_cache() {
  local base="${1%/}" c
  base="${base##*/}"
  for c in $CACHES; do [ "$base" = "$c" ] && return 0; done
  return 1
}
# git_inside <worktree> <folder>: the first mark of git data under the folder,
# the folder itself included, read from the disk. Git's listing cannot show
# a repository there (one rooted at the folder lists as the folder; a .git
# file is never listed; a bare one has no .git), so any mark is taken as one,
# not proved otherwise: .git, HEAD, packed-refs, a pack or a bundle, a folder
# named objects or refs, and another version control's data (.hg, .svn, .bzr,
# .jj, CVS, fossil), in any case: a case-insensitive disk resolves .GIT too
# (#1481's reviews). Exit 2 when the folder cannot be read whole.
git_inside() {
  local out
  out="$(cd "$1" 2>/dev/null && find "./$2" \( -iname .git -o -iname HEAD -o -iname packed-refs -o -iname '*.pack' \
    -o -iname '*.bundle' -o \( -type d \( -iname objects -o -iname refs \) \) \
    -o -iname .hg -o -iname .svn -o -iname .bzr -o -iname .jj -o -iname CVS -o -iname .fslckout -o -iname _FOSSIL_ -o -iname '*.fossil' \) \
    -print -quit 2>/dev/null)" || return 2
  [ -n "$out" ] || return 1
  printf '%s' "${out#./}"
}
# dist_kept <worktree> <dist folder>: sets why and succeeds when a .git under
# that dist/ keeps the worktree, or the folder cannot be read whole (#1472).
dist_kept() {
  local g rc
  g="$(git_inside "$1" "$2")"; rc=$?
  case "$rc" in
    0) why="an ignored folder that may hold a repository, so what is in it cannot be shown: $(printable "${g%/*}/") (found $(printable "${g##*/}"))"; return 0 ;;
    1) return 1 ;;
    *) why="could not read $(printable "$2") whole to see whether a repository is inside it"; return 0 ;;
  esac
}
# cache_dir <file>: the file's path up to its first folder named in CACHES
# (with the slash), or the file when its own name is one; empty otherwise.
cache_dir() {
  local rest="$1" acc="" part
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    if [ "$part" = "$rest" ]; then rest=""; is_cache "$part" && { printf '%s' "$acc$part"; return; }
    else rest="${rest#*/}"; is_cache "$part" && { printf '%s' "$acc$part/"; return; }; fi
    acc="$acc$part/"
  done
}
# Ignored names are read NUL-separated from git and kept in the plan as hex,
# one per name: a name is compared whole, as a string of hex digits, so no
# character in it (a separator, a newline, a glob) can split it or match
# another name.
hexname() { printf '%s' "$1" | od -An -v -tx1 | tr -d ' \n'; }
# printable <name>: the name for a line of the list, a tab or newline as "?".
printable() { printf '%s' "$1" | tr '\t\n' '??'; }
# plan_others <path>: the hex names the plan showed for that worktree, one a line.
plan_others() { awk -F '\t' -v p="$1" '$1 == "remove" && $2 == "worktree" && $3 == p { print $7 }' "$plan_file" | tr ',' '\n'; }
# others_allowed <path> <hex names, one a line>: --ignored-ok on a list; on
# --yes, each name is one the plan showed.
others_allowed() {
  local seen x
  if [ -z "$yes" ]; then [ -n "$ignored_ok" ]; return; fi
  seen=",$(plan_others "$1" | paste -sd ',' -),"
  while IFS= read -r x; do
    [ -n "$x" ] || continue
    case "$seen" in *",$x,"*) ;; *) return 1 ;; esac
  done <<<"$2"
  return 0
}

# rec <verdict> <kind> <path> <branch> <commit> <action> <others> <reason>:
# one line of the list, "-" for an empty field.
records=""
rec() { local f a=(); for f in "$@"; do f="${f//$'\n'/ }"; a+=("${f:--}"); done; records="$records$(IFS="$TAB"; printf '%s' "${a[*]}")
"; }

# One scratch index under the plans folder, overwritten for each worktree (so
# nothing is ever deleted); none when the folder cannot be made.
fresh_index=""
mkdir -p "$plans" 2>/dev/null && : >"$plans/compare.index" 2>/dev/null && fresh_index="$plans/compare.index"

# Worktrees: blocks of the porcelain list; the first is the main checkout.
checked_out=""
# local_checks <path> <branch> <commit>: what can be read on this machine,
# read now: the worktree is still on that branch at that commit, has no change
# (its own index or a fresh one), no process inside, and no ignored file but
# caches or ones allowed. Sets what and plan_hex; on a reason to keep, sets why
# and returns 1. --yes runs it again just before each removal.
local_checks() {
  local p="$1" b="$2" h="$3" st caches others others_hex line real f c now_b now_h dists_read
  why=""; what=""; plan_hex=""
  now_b="$(git -C "$p" symbolic-ref -q HEAD 2>/dev/null)"; now_h="$(git -C "$p" rev-parse -q --verify HEAD 2>/dev/null)"
  if [ "$now_b" != "refs/heads/$b" ] || [ "$now_h" != "$h" ]; then
    why="it is no longer $b at $(short "$h") (now ${now_b#refs/heads/}${now_b:-detached} at $(short "${now_h:-none}"))"; return 1
  fi
  st="$(git -C "$p" status --porcelain --untracked-files=all 2>&1)" || { why="could not read its status: $(head -n1 <<<"$st")"; return 1; }
  # The worktree's own index can hide an edit (--assume-unchanged,
  # --skip-worktree), and git worktree remove trusts it. So the files are also
  # compared with HEAD through an index read fresh from HEAD, which has no
  # flags: what is known to match HEAD is clean, and nothing else is.
  if [ -z "$st" ]; then
    if [ -z "$fresh_index" ]; then
      why="could not make an index to compare its files with HEAD under $plans"; return 1
    fi
    st="$(GIT_INDEX_FILE="$fresh_index" git -C "$p" read-tree HEAD 2>&1 &&
      GIT_INDEX_FILE="$fresh_index" git -C "$p" status --porcelain --untracked-files=all 2>&1)" ||
      { why="could not compare its files with HEAD: $(head -n1 <<<"$st")"; return 1; }
    [ -z "$st" ] || st="$st (an edit its index hides)"
  fi
  if [ -n "$st" ]; then
    why="modified or untracked files: $(cut -c4- <<<"$st" | head -n5 | paste -sd ',' - | sed 's/,/, /g')$([ "$(wc -l <<<"$st")" -le 5 ] || echo ', …')"; return 1
  fi
  [ -z "$cwd_fail" ] || { why="$cwd_fail"; return 1; }
  real="$(cd "$p" 2>/dev/null && pwd -P)" || { why="could not open its folder"; return 1; }
  if awk -v r="$real" '$0 == r || index($0, r "/") == 1 { f = 1 } END { exit !f }' <<<"$cwds"; then
    why="a process has its working directory inside it"; return 1
  fi
  # A listing that fails is seen here, before the loop below reads it again.
  git -C "$p" ls-files -z --others --ignored --exclude-standard --directory >/dev/null 2>&1 ||
    { why="could not list its ignored files"; return 1; }
  caches=""; others=""; others_hex=""; dists_read=""
  while IFS= read -r -d '' line; do
    [ -n "$line" ] || continue
    if is_cache "$line"; then
      # A build output is not always only what the build wrote: a repository
      # put inside an ignored dist/ (a site's branch checked out there) is
      # listed whole and would go unseen, so it keeps the worktree (#1472):
      # any mark of git data under it, dist/ itself included (git_inside).
      case "$line" in dist/|*/dist/) dist_kept "$p" "$line" && return 1 ;; esac
      caches="$caches${caches:+, }$(printable "$line")"; continue
    fi
    case "$line" in
      */)
        # A folder git lists whole: what is inside, each file's cache folder
        # when it is under one, else the file itself.
        git -C "$p" ls-files -z --others --ignored --exclude-standard -- "$line" >/dev/null 2>&1 ||
          { why="could not list the ignored files in $(printable "$line")"; return 1; }
        while IFS= read -r -d '' f; do
          [ -n "$f" ] || continue
          c="$(cache_dir "$f")"
          # Only files git lists one by one can be shown and pinned in a plan.
          # A folder it still lists whole (a repository inside it) is opaque:
          # what is in it, now or later, cannot be shown, so it keeps the
          # worktree, --ignored-ok or not.
          # A dist/ above it is no excuse (#1472): a repository in it is work.
          case "$f" in */) case "$c" in ""|dist/|*/dist/) why="an ignored folder whose files git does not list, so they cannot be shown: $(printable "$f")"; return 1 ;; esac ;; esac
          case "$c" in dist/|*/dist/) case " $dists_read " in *" $c "*) ;; *) dists_read="$dists_read $c"; dist_kept "$p" "$c" && return 1 ;; esac ;; esac
          if [ -n "$c" ]; then c="$(printable "$c")"; case ", $caches, " in *", $c, "*) ;; *) caches="$caches${caches:+, }$c" ;; esac
          else others="$others${others:+, }$(printable "$f")"; others_hex="$others_hex$(hexname "$f")
"; fi
        done < <(git -C "$p" ls-files -z --others --ignored --exclude-standard -- "$line" 2>/dev/null) ;;
      *) others="$others${others:+, }$(printable "$line")"; others_hex="$others_hex$(hexname "$line")
" ;;
    esac
  done < <(git -C "$p" ls-files -z --others --ignored --exclude-standard --directory 2>/dev/null)
  what="beside tracked files: ${caches:-nothing}"
  plan_hex="$(printf '%s' "$others_hex" | LC_ALL=C sort -u | paste -sd ',' -)"
  if [ -n "$others" ]; then
    what="beside tracked files, with it: ${caches:+$caches, }$others"
    if ! others_allowed "$p" "$others_hex"; then
      if [ -n "$yes" ]; then why="ignored files that the plan did not show: $others"
      else why="ignored files that are not caches: $others; give --ignored-ok, after reading these names, to remove them with it"; fi
      return 1
    fi
  fi
  return 0
}

assess_worktree() { # <path> <head> <branch> <locked> <prunable>
  local p="$1" h="$2" b="$3" action
  if [ -n "$5" ]; then rec keep worktree "$p" "$b" "$h" - - "its folder is missing; git worktree prune clears its record"; return; fi
  if [ -n "$4" ]; then rec keep worktree "$p" "$b" "$h" - - "it is locked"; return; fi
  pr_read "$b"; pr_reason "$h"
  [ -z "$why" ] || { rec keep worktree "$p" "$b" "$h" - - "$why"; return; }
  local_checks "$p" "$b" "$h" || { rec keep worktree "$p" "$b" "$h" - "${plan_hex:--}" "$why"; return; }
  if [ "$pr_state" = merged ] && [ "$(grep -oF -- "|$b|" <<<"$checked_out" | wc -l)" -gt 1 ]; then
    action=worktree; why="pull request #$pr_num merged; another worktree has this branch too, so the worktree goes and the branch stays; $what"
  elif [ "$pr_state" = merged ]; then action=both; why="pull request #$pr_num merged; the branch goes too; $what"
  else action=worktree; why="pull request #$pr_num closed without merging; the worktree goes, the branch stays; $what"; fi
  rec remove worktree "$p" "$b" "$h" "$action" "$plan_hex" "$why"
}

p=""; h=""; b=""; locked=""; prunable=""; first=1
# A detached worktree may be one in the middle of a rebase or a bisect: its
# branch is still its own, and that branch stays unlisted. One whose git
# folder cannot be read keeps every loose branch.
detached_unread=""
held_branches() { # <worktree path>: the branches a rebase or bisect there holds
  local gd f
  gd="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)" || return 1
  for f in rebase-merge/head-name rebase-apply/head-name BISECT_START; do
    # rebase writes refs/heads/<b>; bisect writes the short name <b> (or a commit).
    [ ! -f "$gd/$f" ] || sed -n '1{s#^refs/heads/##;p;}' "$gd/$f" || return 1
  done
}
flush() {
  local held hb
  if [ -n "$p" ]; then
    [ -z "$b" ] || checked_out="$checked_out|$b|"
    if [ -z "$b" ] && [ -z "$prunable" ]; then
      if held="$(held_branches "$p")"; then
        while IFS= read -r hb; do [ -z "$hb" ] || checked_out="$checked_out|$hb|"; done <<<"$held"
      else detached_unread="$p"; fi
    fi
    if [ -z "$first" ] && [ -n "$b" ]; then wts+=("$p$TAB$h$TAB$b$TAB${locked:--}$TAB${prunable:--}"); fi
    first=""
  fi
  p=""; h=""; b=""; locked=""; prunable=""
}
wts=()
while IFS= read -r line; do
  case "$line" in
    "worktree "*) flush; p="${line#worktree }" ;;
    "HEAD "*) h="${line#HEAD }" ;;
    "branch refs/heads/"*) b="${line#branch refs/heads/}" ;;
    locked|"locked "*) locked=1 ;;
    prunable|"prunable "*) prunable=1 ;;
  esac
done <<<"$porcelain"
flush
for w in ${wts[@]+"${wts[@]}"}; do
  IFS="$TAB" read -r wp wh wb wl wpr <<<"$w"
  [ "$wl" = - ] && wl=""; [ "$wpr" = - ] && wpr=""
  assess_worktree "$wp" "$wh" "$wb" "$wl" "$wpr"
done

# Branches no worktree has checked out.
refs="$(git -C "$main" for-each-ref --format="%(refname:lstrip=2)$TAB%(objectname)" refs/heads 2>&1)" ||
  { echo "clean-worktrees: could not read the branches: $refs" >&2; exit 1; }
while IFS="$TAB" read -r rb rh; do
  [ -n "$rb" ] || continue
  case "$checked_out" in *"|$rb|"*) continue ;; esac
  if [ -n "$detached_unread" ]; then
    rec keep branch - "$rb" "$rh" - - "could not read whether the detached worktree $(shown "$detached_unread") is rebasing or bisecting a branch"; continue
  fi
  pr_read "$rb"; pr_reason "$rh"
  if [ -n "$why" ]; then rec keep branch - "$rb" "$rh" - - "$why"
  elif [ "$pr_state" = closed ]; then rec keep branch - "$rb" "$rh" - - "pull request #$pr_num closed without merging; a branch with no worktree stays"
  else rec remove branch - "$rb" "$rh" branch - "pull request #$pr_num merged"; fi
done <<<"$refs"

# say <verdict text> <kind> <path> <branch> <commit> <reason>
say() {
  if [ "$2" = worktree ]; then printf '%-14s%s %s (%s) at %s: %s\n' "$1" worktree "$(shown "$3")" "$4" "$(short "$5")" "$6"
  else printf '%-14s%s %s at %s: %s\n' "$1" branch "$4" "$(short "$5")" "$6"; fi
}

if [ -z "$yes" ]; then
  n_remove=0
  while IFS="$TAB" read -r v k rp rb rh _ _ rw; do
    [ -n "$v" ] || continue
    [ "$rp" = - ] && rp=""
    if [ "$v" = remove ]; then n_remove=$((n_remove + 1)); say "would remove" "$k" "$rp" "$rb" "$rh" "$rw"
    else say keep "$k" "$rp" "$rb" "$rh" "$rw"; fi
  done <<<"$records"
  mkdir -p "$plans" || { echo "clean-worktrees: could not keep the plan under $plans" >&2; exit 1; }
  id="$( { printf '%s' "$records"; date +%s; echo "$$ ${RANDOM:-0}"; } | git hash-object --stdin | cut -c1-12)"
  printf '%s' "$records" >"$plans/$id.tsv" || { echo "clean-worktrees: could not keep the plan under $plans" >&2; exit 1; }
  if [ "$n_remove" -eq 0 ]; then echo "plan $id: nothing to remove"
  else echo "plan $id: $n_remove to remove. After reading the list: $(basename "$0") --yes --plan $id"; fi
  exit 0
fi

# checked_out_now <branch>: 0 when a worktree has it checked out, or a rebase
# or bisect in a detached one holds it; 1 when none does; 2 when that cannot
# be read.
checked_out_now() {
  local por line wp="" held
  por="$(git -C "$main" worktree list --porcelain 2>/dev/null)" || return 2
  grep -qxF -- "branch refs/heads/$1" <<<"$por" && return 0
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wp="${line#worktree }" ;;
      detached)
        [ -d "$wp" ] || continue
        held="$(held_branches "$wp")" || return 2
        grep -qxF -- "$1" <<<"$held" && return 0 ;;
    esac
  done <<<"$por"
  return 1
}

# --yes: act on what is removable now and matches a planned entry.
matched="|"
while IFS="$TAB" read -r v k rp rb rh ra _ rw; do
  [ "$v" = remove ] || continue
  pl="$(awk -F '\t' -v k="$k" -v b="$rb" '$1 == "remove" && $2 == k && $4 == b' "$plan_file" | head -n1)"
  [ "$rp" = - ] && shown_p="" || shown_p="$rp"
  if [ -z "$pl" ]; then say keep "$k" "$shown_p" "$rb" "$rh" "not in plan $plan, which did not list it as removable; list again to see it"; continue; fi
  matched="$matched$k:$rb|"
  IFS="$TAB" read -r _ _ pp _ ph pa _ <<<"$pl"
  if [ "$pp" != "$rp" ]; then say keep "$k" "$shown_p" "$rb" "$rh" "the worktree moved from $(shown "$pp") since plan $plan"; continue; fi
  if [ "$ph" != "$rh" ]; then say keep "$k" "$shown_p" "$rb" "$rh" "the branch moved from $(short "$ph") to $(short "$rh") since plan $plan"; continue; fi
  if [ "$pa" != "$ra" ]; then say keep "$k" "$shown_p" "$rb" "$rh" "the pull request changed since plan $plan: $rw"; continue; fi
  if [ "$k" = worktree ]; then
    # Read again now, after every pull request was read: what changed during
    # this run (a file made, a HEAD moved) keeps the worktree.
    read_cwds
    if ! local_checks "$rp" "$rb" "$rh"; then say keep "$k" "$shown_p" "$rb" "$rh" "it changed while this ran: $why"; continue; fi
    out="$(git -C "$main" worktree remove "$rp" 2>&1)" || { say keep "$k" "$shown_p" "$rb" "$rh" "git worktree remove refused: $(head -n1 <<<"$out")"; continue; }
    if [ "$ra" = worktree ]; then say removed "$k" "$shown_p" "$rb" "$rh" "the branch stays"; continue; fi
  fi
  # Read again just before the deletion: a worktree may have checked the
  # branch out at the same commit since the read above, which the commit
  # condition alone does not see.
  checked_out_now "$rb"; now=$?
  if [ "$now" -ne 1 ]; then
    [ "$k" = worktree ] && say removed "$k" "$shown_p" "$rb" "$rh" "its folder only"
    if [ "$now" -eq 0 ]; then say keep branch "" "$rb" "$rh" "a worktree has it checked out now, so it was not deleted"
    else say keep branch "" "$rb" "$rh" "could not read again whether a worktree has it checked out, so it was not deleted"; fi
    continue
  fi
  if out="$(git -C "$main" update-ref -d "refs/heads/$rb" "$rh" 2>&1)"; then
    git -C "$main" config --remove-section "branch.$rb" >/dev/null 2>&1 || true
    if [ "$k" = worktree ]; then say removed "$k" "$shown_p" "$rb" "$rh" "and its branch"
    else say removed branch "" "$rb" "$rh" "deleted at the commit the plan named"; fi
  else
    [ "$k" = worktree ] && say removed "$k" "$shown_p" "$rb" "$rh" "its folder only"
    say keep branch "" "$rb" "$rh" "it moved while this ran, so it was not deleted: $(head -n1 <<<"$out")"
  fi
done <<<"$records"
# Planned entries that are not removable now, or no longer here.
while IFS="$TAB" read -r pv pk pp pb ph _; do
  [ "$pv" = remove ] || continue
  case "$matched" in *"|$pk:$pb|"*) continue ;; esac
  now="$(awk -F '\t' -v k="$pk" -v b="$pb" '$2 == k && $4 == b { print $8 }' <<<"$records" | head -n1)"
  [ "$pp" = - ] && pp=""
  say keep "$pk" "$pp" "$pb" "$ph" "${now:-no longer here}"
done <"$plan_file"
exit 0

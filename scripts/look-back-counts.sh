#!/usr/bin/env bash
# shellcheck disable=SC2016  # $all, $f, $k and $t are jq's variables
# Numbers for a look back (#1145): what git and the host can count since the
# last issue titled "Look back …", printed before the seven questions as
# material for their answers. Read-only: `gh` reads, nothing written. Run in
# any folder of the repository:
#
#   look-back-counts.sh
#
# Each number is one INFO line, with no verdict and no total:
#   - merges by type: feat, fix, refactor, other (a revert counts as other);
#   - reverts (a title `Revert "…"` or `revert:`), and fix releases (a
#     release, not a draft, whose tag is X.Y.Z with Z above 0);
#   - the median changed lines (added and deleted) of a merged pull request;
#   - the merged pull requests whose checks were run again: a workflow run on
#     their branch, from their repository, with an attempt above 1, among the
#     newest 1000 runs made since the oldest of them was opened;
#   - the five most-changed source files, by how many merged pull requests
#     touched each: every file but tests, documentation (Markdown, reST,
#     text, docs/), the changelog, licence and notice, lock files (*.lock,
#     *.lockb, go.sum and the three package managers' lock files) and images;
#     configuration and workflow files count. A file the last look back's
#     text also names, as a whole path, carries
#     /improve-codebase-architecture;
#   - fix: merges that touched no test file (one of more than 100 files, of
#     which gh lists the first 100, is named as not judged when none of
#     those is a test; the files line says how many it counted by their
#     first 100);
#   - open issues opened by others (not the owner, a member or a
#     collaborator, and not a bot) with no comment, and the oldest one's age.
#     Every open one counts, not only those since the last look back: an old
#     question still unanswered is the one that matters.
# A line whose number is zero is not printed. A read that fails prints
# `not read (<reason>)` for the lines it feeds, never a zero. With no look
# back yet, every merge read counts, and the first line says so. Exit 0, 1 when
# the repository is not one gh reads, 2 for a usage error.
set -uo pipefail

[ "$#" -eq 0 ] || { echo "usage: look-back-counts.sh (no arguments)" >&2; exit 2; }
read_limit=300
last() { local l; l="$(tail -1 <<<"$1" | tr '\t' ' ')"; printf '%s' "${l:-no message}"; }
# named <path>: the last look back's text names the path whole, not as part
# of a longer one (src/app.py is not named by src/app.pyi or lib/src/app.py).
named() { awk -v f="$1" 'BEGIN { RS = "\001" } { s = $0; while ((i = index(s, f)) > 0) {
    b = (i > 1) ? substr(s, i - 1, 1) : ""; a = substr(s, i + length(f), 1)
    if (b !~ /[A-Za-z0-9_.\/-]/ && a !~ /[A-Za-z0-9_\/-]/ && !(a == "." && substr(s, i + length(f) + 1, 1) ~ /[A-Za-z0-9_]/)) { found = 1; exit }
    s = substr(s, i + 1) } } END { exit !found }' <<<"$body"; }
# names <list, one per line>: the first five, then how many more.
names() { awk 'NR <= 5 { s = s (s ? ", " : "") $0 } END { if (NR > 5) s = s ", and " NR - 5 " more"; print s }' <<<"$1"; }

if ! repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>&1)"; then
  echo "repository: not read ($(last "$repo")); the counts read GitHub only"; exit 1
fi

# The last look back: the newest issue, open or closed, whose title starts
# with "Look back" in any case (search finds the words anywhere).
if ! lb="$(gh issue list --repo "$repo" --state all --search 'in:title "Look back" sort:created-desc' --limit 100 \
    --json number,title,createdAt,body \
    --jq '(length) as $all | [.[] | select((.title // "") | ascii_downcase | startswith("look back"))] | max_by(.createdAt)
          | if . == null then "none\t\($all)" else "\(.number)\t\(.createdAt)", (.body // "") end' 2>&1)"; then
  echo "since: not read ($(last "$lb")); nothing counted"; exit 0
fi
head1="$(head -1 <<<"$lb")"
body=""; since=""; search=()
if [ "${head1%%$'\t'*}" = none ]; then
  if [ "${head1#*$'\t'}" -ge 100 ]; then
    echo "since: not read (100 issue titles name \"Look back\", and none starts with it); nothing counted"; exit 0
  fi
  echo "since: no look back yet; every merge read counts"
else
  since="${head1#*$'\t'}"; body="$(tail -n +2 <<<"$lb")"
  echo "since: the last look back, #${head1%%$'\t'*}, opened ${since:0:10}"
  search=(--search "merged:>=$since")
fi

# The merged pull requests: one row each, and one row per source file.
# Regular expressions for jq string literals: each backslash doubled.
src_out='\\.(md|rst|txt|lock|lockb|png|jpe?g|gif|svg|ico)$|(^|/)docs/|(^|/)(CHANGELOG|LICENSE|NOTICE)[^/]*$|(^|/)(package-lock\\.json|pnpm-lock\\.yaml|yarn\\.lock|go\\.sum)$'
test_file='(^|/)(tests?|spec|__tests__)/|(^|/)test_[^/]*$|_test\\.[^/]+$|\\.(test|spec)\\.[^/]+$'
if merged="$(gh pr list --repo "$repo" --state merged ${search[@]+"${search[@]}"} --limit "$read_limit" \
    --json number,title,mergedAt,createdAt,additions,deletions,headRefName,headRepository,headRepositoryOwner,files,changedFiles \
    --jq '.[] | select((.mergedAt // "") >= "'"$since"'")
          | ((.title // "") | ascii_downcase) as $t
          | (if ($t | test("^revert[ :(\"!]")) then "revert" elif ($t | test("^feat(\\([^)]*\\))?!?:")) then "feat"
             elif ($t | test("^fix(\\([^)]*\\))?!?:")) then "fix" elif ($t | test("^refactor(\\([^)]*\\))?!?:")) then "refactor" else "other" end) as $k
          | [.files[]?.path] as $f
          | ["pr", .number, $k, ((.additions // 0) + (.deletions // 0)), "\(.headRepositoryOwner.login // "")/\(.headRepository.name // ""):\(.headRefName // "")", .createdAt,
             (if any($f[]; test("'"$test_file"'")) then "tests" elif (.changedFiles // 0) > ($f | length) then "unknown" else "notests" end),
             (if (.changedFiles // 0) > ($f | length) then "cut" else "" end)],
            ($f | unique | .[] | select(test("'"$test_file"'|'"$src_out"'") | not) | ["file", .])
          | @tsv' 2>&1)"; then
  prs="$(awk -F '\t' '$1 == "pr"' <<<"$merged")"
  n="$(grep -c . <<<"$prs" || true)"
  cut=""; [ "$n" -lt "$read_limit" ] || cut=" (the newest $read_limit merged read, no older)"
  if [ "$n" -gt 0 ]; then
    echo "INFO merges by type: $(awk -F '\t' '{ k = ($3 == "revert") ? "other" : $3; c[k]++ }
      END { s = ""; split("feat fix refactor other", o, " "); for (i = 1; i <= 4; i++) if (c[o[i]]) s = s (s ? ", " : "") o[i] " " c[o[i]]; print s }' <<<"$prs")$cut"
    reverts="$(awk -F '\t' '$3 == "revert" { print "#" $2 }' <<<"$prs")"
    [ -z "$reverts" ] || echo "INFO reverts: $(grep -c . <<<"$reverts") ($(names "$reverts"))$cut"
    med="$(cut -f4 <<<"$prs" | sort -n | awk '{ v[NR] = $1 } END { print (NR % 2) ? v[(NR + 1) / 2] : int((v[NR / 2] + v[NR / 2 + 1]) / 2) }')"
    [ "$med" -eq 0 ] || echo "INFO median changed lines of a merged pull request: $med, over $n$cut"
    # A pull request of more than 100 files: gh gives the first 100 only, so
    # one with no test among them is not judged, and is named as such.
    nofix="$(awk -F '\t' '$3 == "fix" && $7 == "notests" { print "#" $2 }' <<<"$prs")"
    unjudged="$(awk -F '\t' '$3 == "fix" && $7 == "unknown" { print "#" $2 }' <<<"$prs")"
    unjudged_said="${unjudged:+$(names "$unjudged") not judged: more than 100 files, the first 100 read}"
    if [ -n "$nofix" ]; then
      echo "INFO fix: merges that touched no test file: $(grep -c . <<<"$nofix") ($(names "$nofix"))$cut${unjudged_said:+; $unjudged_said}"
    elif [ -n "$unjudged" ]; then
      echo "INFO fix: merges that touched no test file: $unjudged_said$cut"
    fi
    partial="$(awk -F '\t' '$8 == "cut"' <<<"$prs" | grep -c . || true)"
    top="$(awk -F '\t' '$1 == "file" { c[$2]++ } END { for (f in c) print c[f] "\t" f }' <<<"$merged" | sort -t "$(printf '\t')" -k1,1nr -k2,2 | head -5)"
    if [ -n "$top" ]; then
      line=""
      while IFS=$'\t' read -r c f; do
        item="$f ($c)"
        if [ -n "$body" ] && named "$f"; then item="$f ($c; also in the last look back: /improve-codebase-architecture)"; fi
        line="${line:+$line, }$item"
      done <<<"$top"
      [ "$partial" -eq 0 ] || line="$line; $partial pull request$([ "$partial" = 1 ] || echo s) of more than 100 files counted by their first 100"
      echo "INFO most-changed source files, by merged pull requests: $line$cut"
    fi
    # Checks run again: the runs since the oldest of these was opened, a
    # page of 100 at a time, the newest 1000 at most (GitHub lists no more
    # for a filtered read, and its total_count stops at 2500).
    oldest="$(cut -f6 <<<"$prs" | sort | head -1)"
    runs=""; runs_failed=""; runs_cut=""
    for page in 1 2 3 4 5 6 7 8 9 10; do
      if ! got="$(gh api "repos/$repo/actions/runs?per_page=100&page=$page&created=%3E%3D${oldest:0:10}" \
          --jq '.workflow_runs[] | [(.run_attempt // 1), "\(.head_repository.full_name // ""):\(.head_branch // "")"] | @tsv' 2>&1)"; then
        runs_failed="$(last "$got")"; break
      fi
      runs="$runs${got:+$got$'\n'}"
      [ "$(grep -c . <<<"$got" || true)" -eq 100 ] || break
      [ "$page" -lt 10 ] || runs_cut="; 1000 runs or more, the newest 1000 read"
    done
    if [ -n "$runs_failed" ]; then
      echo "INFO checks run again: not read ($runs_failed)"
    else
      again="$(awk -F '\t' 'NR == FNR { if ($1 > 1) b[$2] = 1; next } ($5 in b) { c++ } END { print c + 0 }' <(printf '%s\n' "$runs") <(printf '%s\n' "$prs"))"
      if [ "$again" -gt 0 ]; then
        pct=$(( (again * 100 + n / 2) / n )); [ "$pct" -gt 0 ] && pct="$pct%" || pct="under 1%"
        echo "INFO checks run again: on $again of $n merged pull requests ($pct)$cut$runs_cut"
      fi
    fi
  fi
else
  echo "INFO merged pull requests: not read ($(last "$merged")); merges by type, reverts, changed lines, checks run again, most-changed files and fix: merges without a test not counted"
fi

# Every release, a page at a time, so none past a limit goes uncounted.
if releases="$(gh api --paginate "repos/$repo/releases?per_page=100" \
    --jq '.[] | select((.draft | not) and ((.published_at // "") >= "'"$since"'") and ((.tag_name // "") | test("^v?[0-9]+\\.[0-9]+\\.[1-9][0-9]*$"))) | .tag_name' 2>&1)"; then
  [ -z "$releases" ] || echo "INFO fix releases: $(grep -c . <<<"$releases") ($(names "$releases"))"
else
  echo "INFO fix releases: not read ($(last "$releases"))"
fi

if unanswered="$(gh api --paginate "repos/$repo/issues?state=open&per_page=100" \
    --jq '.[] | select(.pull_request == null and (.user.type // "") != "Bot" and .comments == 0
          and ((.author_association // "") | IN("OWNER", "MEMBER", "COLLABORATOR") | not))
          | (now - (.created_at | fromdate)) / 86400 | floor' 2>&1)"; then
  if [ -n "$unanswered" ]; then
    old="$(sort -n <<<"$unanswered" | tail -1)"
    echo "INFO open issues opened by others with no reply: $(grep -c . <<<"$unanswered"), the oldest opened $old day$([ "$old" = 1 ] || echo s) ago"
  fi
else
  echo "INFO open issues opened by others with no reply: not read ($(last "$unanswered"))"
fi

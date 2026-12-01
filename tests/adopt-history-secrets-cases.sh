#!/usr/bin/env bash
# scripts/adopt-history-secrets.sh (#1106): the history's secrets read before the
# adopt plan, as ci / secrets will. gitleaks is mocked for each answer it can
# give; where the pinned gitleaks itself is installed, one more case runs it on
# a key in a deleted file's history (the key is assembled here, never a literal).
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || { echo "adopt-history-secrets-cases: could not make a temp folder" >&2; exit 1; }
trap 'rm -rf "$work"' EXIT
script="$root/scripts/adopt-history-secrets.sh"
want="$(sed -nE 's/^ *GITLEAKS_VERSION: "([0-9.]+)"$/\1/p' "$root/.github/workflows/python-ci.yml" | head -1)"
real="$(command -v gitleaks || true)"
mkdir -p "$work/bin"
cat > "$work/bin/gitleaks" <<'MOCK'
#!/usr/bin/env bash
echo "gitleaks $*" >> "$MOCK_LOG"
[ -z "${MOCK_ABSENT:-}" ] || exit 127
case "$1" in
  version) echo "${MOCK_VERSION:?}"; exit 0 ;;
  git) env | grep -E '^GIT_(CONFIG_(COUNT|KEY_[0-9]+|VALUE_[0-9]+)|NO_REPLACE_OBJECTS)=' | sort > "$MOCK_ENV"
       while [ $# -gt 0 ]; do [ "$1" = --report-path ] && { [ -n "${MOCK_REPORT:-}" ] && printf '%s' "$MOCK_REPORT" > "$2"; }; shift; done
       [ "${MOCK_RC:-0}" = 1 ] && echo "error: could not read the repository" >&2
       exit "${MOCK_RC:-0}" ;;
esac
MOCK
# git itself, failing only for the history's git log -p when a case asks it to.
cat > "$work/bin/git" <<MOCK
#!/usr/bin/env bash
[ -n "\${MOCK_GITLOG_FAIL:-}" ] && [[ " \$* " == *" log -p "* ]] && { echo "fatal: unable to read files to diff" >&2; exit 128; }
exec "$(command -v git)" "\$@"
MOCK
chmod +x "$work/bin/gitleaks" "$work/bin/git"
export MOCK_LOG="$work/calls" MOCK_ENV="$work/env" MOCK_VERSION="$want"

pass=0; fail=0
ok() { pass=$((pass+1)); echo "  PASS  $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; sed 's/^/        /' "$work/out"; }
run() { : > "$MOCK_LOG"; PATH="$work/bin:$PATH" "$script" "$@" > "$work/out" 2>&1; }
has() { grep -qF -- "$1" "$work/out"; }

repo="$work/project"; mkdir -p "$repo"
echo x > "$repo/app.py"
git -C "$repo" init -q && git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm init

run --root "$repo"; rc=$?
[ "$rc" = 0 ] && has "history read: no secret found by gitleaks $want in any ref's history" && grep -q '^gitleaks git ' "$MOCK_LOG" \
  && ok "the pinned gitleaks finds nothing: said, exit 0" || bad "nothing found"
grep -q -- '--redact' "$MOCK_LOG" && ok "gitleaks runs with --redact, as ci / secrets does" || bad "no --redact"
grep -q -- '--log-opts=--full-history --all --diff-filter=tuxdb --no-textconv --no-ext-diff' "$MOCK_LOG" \
  && ok "gitleaks' git log runs as its default one, with text conversion and external diffs off" || bad "log opts"
MOCK_GITLOG_FAIL=1 run --root "$repo"; has "history read: not verified: git log could not read the whole history here" && ! grep -q '^gitleaks git ' "$MOCK_LOG" \
  && ok "git log failing on the history: not verified, gitleaks not run (it would say no leaks)" || bad "git log fails"

secret_field="plant-$RANDOM-value"   # what the report's Secret, Match and Line hold: never printed
MOCK_RC=3 MOCK_REPORT="[{\"File\":\"config/old.env\",\"Commit\":\"0123456789abcdef0123456789abcdef01234567\",\"RuleID\":\"generic-api-key\",\"Secret\":\"$secret_field\",\"Match\":\"$secret_field\",\"Line\":\"$secret_field\"}]" run --root "$repo"; rc=$?
if [ "$rc" = 0 ] && has "history read: 1 secrets found by gitleaks $want in the history, named by file, commit and rule (never the value):" \
   && has "  config/old.env, commit 0123456, rule generic-api-key" && has "revoke each key at its issuer first" \
   && has "a .gitleaksignore line goes into the adopt pull request only for a key you say is revoked" && ! has "$secret_field"; then
  ok "a finding: named by file, commit and rule, never its value; revoke first; .gitleaksignore only for a revoked key"
else bad "a finding (exit $rc)"; fi

MOCK_RC=1 run --root "$repo"; has "history read: not verified: gitleaks stopped (exit 1" && ok "gitleaks failing: not verified, never 'no secret'" || bad "gitleaks error"
MOCK_RC=3 MOCK_REPORT='not json' run --root "$repo"; has "history read: not verified: gitleaks reported a leak and its report could not be read" \
  && ok "a leak with an unreadable report: not verified, never 'no secret'" || bad "unreadable report"
MOCK_VERSION=8.0.0 run --root "$repo"; has "gitleaks 8.0.0 is installed, and ci / secrets runs $want" && ! grep -q '^gitleaks git ' "$MOCK_LOG" \
  && ok "another gitleaks version: not run here, and ci / secrets named" || bad "other version"
MOCK_ABSENT=1 run --root "$repo"; has "history read: not run here: gitleaks $want is not installed; the adopt pull request's ci / secrets reads the history" \
  && ok "no gitleaks: the first pull request's ci / secrets reads the history" || bad "absent"

# A filter or textconv driver the repository configures is emptied for gitleaks' git log -p.
git -C "$repo" config filter.evil.clean "touch $work/ran"; git -C "$repo" config diff.evil.textconv "touch $work/ran"
run --root "$repo"
grep -qx 'GIT_CONFIG_KEY_[0-9]*=filter.evil.clean' "$MOCK_ENV" && grep -qx 'GIT_CONFIG_KEY_[0-9]*=diff.evil.textconv' "$MOCK_ENV" \
  && grep -qx 'GIT_CONFIG_KEY_[0-9]*=core.hooksPath' "$MOCK_ENV" && grep -qx 'GIT_CONFIG_KEY_[0-9]*=log.showSignature' "$MOCK_ENV" \
  && grep -qx 'GIT_CONFIG_KEY_[0-9]*=gpg.program' "$MOCK_ENV" && grep -qx 'GIT_NO_REPLACE_OBJECTS=1' "$MOCK_ENV" \
  && ok "the repository's filter and textconv drivers are emptied, signatures unchecked, replace refs not followed" || { cat "$MOCK_ENV" > "$work/out"; bad "drivers not emptied"; }
git -C "$repo" config --unset filter.evil.clean; git -C "$repo" config --unset diff.evil.textconv

# Plinth made it from the first commit: the answers file is in the root commit.
made="$work/made"; mkdir -p "$made"
printf '_src_path: gh:%s\n' "$(sed -nE 's/^template_repo="([^"]+)"$/\1/p' "$root/scripts/new-project.sh")" > "$made/.copier-answers.yml"
git -C "$made" init -q && git -C "$made" add -A && git -C "$made" -c user.name=t -c user.email=t@t commit -qm init
run --root "$made"; has "history read: not run: plinth made this repository" && ! grep -q '^gitleaks git ' "$MOCK_LOG" \
  && ok "a repository plinth made: the history is not read (ci / secrets has read it since the first commit)" || bad "plinth made"
# The exemption is the last gate: a history not found whole here is never exempt (#1106 review).
git clone -q --depth 1 "file://$made" "$work/made-shallow" 2>/dev/null
run --root "$work/made-shallow"; has "history read: not verified: this checkout is shallow" && ! has "plinth made this repository" \
  && ok "a shallow clone of a repository plinth made: not verified, never exempt" || bad "plinth made, shallow"
MOCK_GITLOG_FAIL=1 run --root "$made"; has "history read: not verified: git log could not read the whole history here" && ! has "plinth made this repository" \
  && ok "a repository plinth made whose git log fails here: not verified, never exempt" || bad "plinth made, git log fails"
# An orphan plinth branch checked out, the history from before it kept on another branch: read.
git -C "$made" branch -q keep && git -C "$made" checkout -q --orphan legacy && git -C "$made" rm -rqf . \
  && echo x > "$made/old.env" && git -C "$made" add -A && git -C "$made" -c user.name=t -c user.email=t@t commit -qm legacy \
  && git -C "$made" checkout -q keep
run --root "$made"; grep -q '^gitleaks git ' "$MOCK_LOG" && ! has "plinth made this repository" \
  && ok "a plinth root checked out, another branch's root without answers: the history is read" || bad "root on another ref"
git -C "$made" branch -q -D legacy
# The same answers file added later (a hand adoption): the older history is read.
cp "$made/.copier-answers.yml" "$repo/"
git -C "$repo" add -A && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm answers
run --root "$repo"; grep -q '^gitleaks git ' "$MOCK_LOG" && ok "an answers file added after the first commit: the history before it is read" || bad "answers added later"
# A depth-1 clone of that later commit holds only plinth's root: not verified, never exempt.
git clone -q --depth 1 "file://$repo" "$work/later-shallow" 2>/dev/null
run --root "$work/later-shallow"; has "history read: not verified: this checkout is shallow" && ! has "plinth made this repository" \
  && ok "a depth-1 clone after plinth's answers were added: not verified, never exempt" || bad "answers added later, shallow"
git -C "$repo" rm -q .copier-answers.yml && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm away
# Another template's answers in the root commit, plinth's written over them later (an adoption).
other="$work/other"; mkdir -p "$other"; printf '_src_path: gh:someone/other\n' > "$other/.copier-answers.yml"
git -C "$other" init -q && git -C "$other" add -A && git -C "$other" -c user.name=t -c user.email=t@t commit -qm init
cp "$made/.copier-answers.yml" "$other/" && git -C "$other" -c user.name=t -c user.email=t@t commit -qam adopt
run --root "$other"; grep -q '^gitleaks git ' "$MOCK_LOG" && ! has "plinth made this repository" \
  && ok "another template's answers in the root commit, plinth's written later: the history is read" || bad "root names another template"
printf '_src_path: gh:someone/other\n' > "$repo/.copier-answers.yml"
run --root "$repo"; grep -q '^gitleaks git ' "$MOCK_LOG" && ok "another template's repository: the history is read" || bad "other template"
rm -f "$repo/.copier-answers.yml"
# A history not all here: not verified, never "no secret", and gitleaks not run (#1106 review).
git clone -q --depth 1 "file://$repo" "$work/shallow" 2>/dev/null
run --root "$work/shallow"; has "history read: not verified: this checkout is shallow or a partial clone" && ! grep -q '^gitleaks git ' "$MOCK_LOG" \
  && ok "a shallow clone: not verified, gitleaks not run" || bad "shallow"
git -C "$repo" config uploadpack.allowFilter true
git clone -q --filter=blob:none "file://$repo" "$work/partial" 2>/dev/null
run --root "$work/partial"; has "history read: not verified: this checkout is shallow or a partial clone" && ! grep -q '^gitleaks git ' "$MOCK_LOG" \
  && ok "a partial clone: not verified, gitleaks not run" || bad "partial"
run --root "$work"; has "history read: not run: $work is not a git checkout" && ok "a folder that is no checkout: said" || bad "not a checkout"

# The pinned gitleaks itself, where installed: a key in a deleted file's history.
if [ -n "$real" ] && [ "$("$real" version 2>/dev/null)" = "$want" ]; then
  h="$work/history"; mkdir -p "$h"; git -C "$h" init -q
  key="AKIA$(LC_ALL=C tr -dc 'A-Z2-7' < /dev/urandom | head -c 16)"
  printf 'aws_access_key_id = %s\n' "$key" > "$h/creds.ini"
  git -C "$h" add -A && git -C "$h" -c user.name=t -c user.email=t@t commit -qm add
  git -C "$h" rm -q creds.ini && git -C "$h" -c user.name=t -c user.email=t@t commit -qm remove
  out="$("$script" --root "$h" 2>&1)"; printf '%s\n' "$out" > "$work/out"
  grep -qE '^  creds\.ini, commit [0-9a-f]{7}, rule ' <<<"$out" && ! grep -qF "$key" <<<"$out" \
    && ok "gitleaks $want itself: a key in a deleted file's history is named by file, commit and rule, not its value" || bad "real gitleaks"
  # A shallow clone of that history: plain gitleaks says "no leaks"; the script says not verified.
  git clone -q --depth 1 "file://$h" "$work/h-shallow" 2>/dev/null
  "$script" --root "$work/h-shallow" > "$work/out" 2>&1
  grep -qF "history read: not verified: this checkout is shallow" "$work/out" && ! grep -qF "no secret found" "$work/out" \
    && ok "gitleaks $want itself: a shallow clone of a history holding a key is not verified, never clean" || bad "real shallow"
  # A textconv driver the repository names, on a file holding a key: plain gitleaks runs it
  # (git log -p); the script does not, and still reads that file's history (#1106 review).
  printf '*.txt diff=evil\n' > "$h/.gitattributes"; echo a > "$h/notes.txt"
  git -C "$h" add -A && git -C "$h" -c user.name=t -c user.email=t@t commit -qm a
  key2="AKIA$(LC_ALL=C tr -dc 'A-Z2-7' < /dev/urandom | head -c 16)"
  printf 'aws_access_key_id = %s\n' "$key2" >> "$h/notes.txt"; git -C "$h" -c user.name=t -c user.email=t@t commit -qam b
  git -C "$h" config diff.evil.textconv "sh -c 'touch $work/ran-tc; cat \"\$1\"' -"
  (cd "$h" && "$real" git . --no-banner --redact >/dev/null 2>&1); plain=no; [ -e "$work/ran-tc" ] && plain=yes; rm -f "$work/ran-tc"
  "$script" --root "$h" > "$work/out" 2>&1
  [ "$plain" = yes ] && [ ! -e "$work/ran-tc" ] && grep -qE '^  notes\.txt, commit [0-9a-f]{7}, rule ' "$work/out" && ! grep -qF "$key2" "$work/out" \
    && ok "gitleaks $want itself: the repository's textconv runs under plain gitleaks, not under the script, and the key behind it is still found" || bad "textconv (plain gitleaks ran it: $plain)"
elif [ -n "${CI:-}" ]; then
  : > "$work/out"; bad "gitleaks $want is not installed in CI: the real scan of a deleted file's history did not run"
else
  echo "  INFO  gitleaks $want is not installed here: the real scan of a deleted file's history was not run"
fi

echo "-- $pass passed, $fail failed"
[ "$fail" = 0 ]

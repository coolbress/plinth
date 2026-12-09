# shellcheck shell=bash
# Helpers both doors use: scripts/new-project.sh (GitHub) and
# scripts/new-project-gitlab.sh (GitLab.com, #353). Sourced, never run.

# A preflight stop: the message and its fix on stderr, exit 2, nothing created.
# The misses collected before it (miss, below) come first, so one run names
# every item that is missing, not only the first (#1067).
stop() {
  local total=$((n_miss + 1))
  [ "$total" -lt 2 ] || printf '%s things to fix; nothing was created:\n' "$total" >&2
  [ "$n_miss" = 0 ] || printf '%s\n' "${misses[@]}" >&2
  printf '%s\n' "$@" >&2; exit 2
}
# miss <line>...: a missing tool, login, scope or identity, kept for one stop
# that names them all (#1067). The first line is the problem, the indented ones
# its fix, as for stop. misses_stop stops with them when there are any.
misses=(); n_miss=0
miss() { misses+=("$@"); n_miss=$((n_miss + 1)); }
misses_stop() {
  [ "$n_miss" != 0 ] || return 0
  [ "$n_miss" -lt 2 ] || printf '%s things to fix; nothing was created:\n' "$n_miss" >&2
  printf '%s\n' "${misses[@]}" >&2; exit 2
}
# git_identity: a miss when git cannot name the author or the committer of the
# first commit. The GitHub door creates the repository before it commits, so a
# machine where git cannot work out an identity would fail after the create;
# the GitLab door commits first (#1067). Read in /, where no repository's own
# configuration applies: the doors commit in a new folder, with the global one.
# An identity git makes up from the login and the host name counts as missing
# too (#1153): `git var` succeeds with it, and the first commit, public from
# the start on GitHub, would carry the machine's host name. Each of the author
# and the committer needs a name and an email that someone set: the
# environment or git's configuration at any level, read in git's order: the
# name from GIT_<ROLE>_NAME, <role>.name, user.name; the email from
# GIT_<ROLE>_EMAIL, <role>.email, user.email, then EMAIL, which git reads only
# when nothing before it is set. The first that is not empty counts.
first_set() { # <source>...: env:<VAR> or config:<key>; prints the first non-empty value
  local s val
  for s in "$@"; do
    case "$s" in
      env:*)    val="$(printenv "${s#env:}")" || val="" ;;
      config:*) val="$(git -C / config --get "${s#config:}")" || val="" ;;
    esac
    [ -z "$val" ] || { printf '%s' "$val"; return 0; }
  done
  return 1
}
git_identity() {
  local v err role name email
  for role in author committer; do
    v="$(tr '[:lower:]' '[:upper:]' <<<"$role")"
    name="$(first_set "env:GIT_${v}_NAME" "config:$role.name" config:user.name)" || name=""
    email="$(first_set "env:GIT_${v}_EMAIL" "config:$role.email" config:user.email env:EMAIL)" || email=""
    if [ -z "$name" ] || [ -z "$email" ]; then
      miss "git cannot tell who makes the first commit: no name and email are set (user.name and user.email, or GIT_AUTHOR_*/GIT_COMMITTER_*), and git would make one up from your login and this computer's name, which a public repository would show" \
        "  fix: git config --global user.name \"Your Name\"" \
        "  fix: git config --global user.email \"you@example.com\""
      return 0
    fi
  done
  for v in GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT; do
    if ! err="$(git -C / var "$v" 2>&1 >/dev/null)"; then
      miss "git cannot tell who makes the first commit ($(grep -m1 '^fatal:' <<<"$err" || echo "git var $v failed"))" \
        "  fix: git config --global user.name \"Your Name\"" \
        "  fix: git config --global user.email \"you@example.com\""
      return 0
    fi
  done
}
# name_fits <name>: stops when the repository name (the owner or namespace not
# counted) is longer than 46 characters. The template names the Python package
# after it, and from 47 lines of the rendered code pass ruff's 100, so the new
# project's own lint check is red from its first commit
# (coolbress/plinth-template#318). The door holds the limit, not the template's
# validator: `copier update` validates the recorded answer again, and would
# refuse an existing project with a longer name (coolbress/plinth-template#323).
name_limit=46
name_fits() {
  [ "${#1}" -le "$name_limit" ] || stop "the name is ${#1} characters; the limit is $name_limit: a longer name makes the new project's own lint check fail, because its Python package takes the same name and lines of the rendered code then pass the 100 characters the check allows; nothing was read or created" \
    "  fix: choose a name of $name_limit characters or fewer"
}
# answers_fit <usage> <description> <records language>: exits 2 when the
# description is not one line of at most 350 characters, or the records
# language is not a language named in English, before any tool or login is
# read. The description goes onto the repository's page (GitHub's limit is
# 350) and into README.md; the language into AGENTS.md
# (coolbress/plinth-template#331). Characters, not bytes, whatever the
# locale: under LC_ALL=C ${#desc} counts a Hangul syllable as three, and a
# 350-character Korean line was refused (#1068). A UTF-8 character is every
# byte that is not a continuation byte (0x80-0xBF).
answers_fit() {
  local usage="$1" desc="$2" lang="$3" n
  n="$(printf '%s' "$desc" | LC_ALL=C tr -d '\200-\277' | wc -c | tr -d ' ')"
  if [[ "$desc" == *$'\n'* ]] || [ "$n" -gt 350 ]; then
    printf '%s\n' "--description is one line of at most 350 characters (got $n)" "$usage" >&2; exit 2; fi
  # The template writes the value into a sentence ("written in Japanese"), so a
  # code (ja) or a name in its own script (日本語) would read wrong there.
  if [ -n "$lang" ] && ! [[ "$lang" =~ ^[A-Z][A-Za-z]*([ -][A-Za-z]+)*$ && ${#lang} -le 40 ]]; then
    printf '%s\n' "--records-language= takes a language named in English, such as Japanese or Brazilian Portuguese, not a code or a name in its own script (got: $lang)" "$usage" >&2; exit 2; fi
  return 0
}
warn() { printf 'warning: %s\n' "$1" >&2; }
# below <floor> <version>: true when version sorts before floor.
below() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" != "$1" ]; }
# choices_of <question>: the values copier.yml offers for it, one per line,
# from the text in $copier_yml, which the door sets before calling it.
# shellcheck disable=SC2154  # copier_yml is the caller's
choices_of() { sed -n "/^$1:/,/^[a-z_]/p" <<<"$copier_yml" | sed -n 's/^    [^:]*: \([A-Za-z0-9][A-Za-z0-9.-]*\)$/\1/p'; }
# read_into <var> <step> <command...>: runs the command and stores its stdout
# in <var>. When it fails, <var> is empty, read_fault says "<step> failed: " and
# the command's first stderr line, cut to 200 characters, and it returns the
# command's exit status (#629). gh's and curl's errors carry the URL and the
# HTTP status, never a token. The callers run under set -e: call it where that
# is off (`if`, `||`).
read_fault=""
read_into() {
  local var="$1" step="$2" err out rc=0 msg; shift 2
  err="$(mktemp)" || { printf -v "$var" '%s' ''; read_fault="$step failed: no temporary file for its error (mktemp)"; return 1; }
  out="$("$@" 2>"$err")" || rc=$?
  if [ "$rc" -eq 0 ]; then printf -v "$var" '%s' "$out"; read_fault=""
  else
    msg="$(head -1 "$err" | cut -c1-200)"; [ -n "$msg" ] || msg="exit $rc, nothing on stderr"
    printf -v "$var" '%s' ''; read_fault="$step failed: $msg"   # not '': bash 3.2 then leaves it unset
  fi
  rm -f "$err"; return "$rc"
}
# unread_why: the one line that says why $copier_yml yielded no choices, for
# the warning (GitHub door) or the stop (GitLab door) that follows: the step
# read_into saw fail and its error, or, when every step succeeded, that the
# text carries no choices where choices_of looks, which is a change of
# copier.yml's shape, not a network fault (#629).
# shellcheck disable=SC2154  # template_sha is the caller's
unread_why() {
  if [ -n "$read_fault" ]; then printf '%s\n' "$read_fault"
  else printf 'the read succeeded, but copier.yml at %s lists no archetype or license choices where the door looks: its shape changed, not the network\n' "$template_sha"; fi
}
# template_pinned: stop unless $template_ref names $template_sha on GitHub now,
# the commit this plinth was tested with (#519). Read with git, which both
# doors already need, through an annotated tag to its commit. A tag that is
# gone, or a github.com that does not answer, is a stop too: what would be
# rendered is then not known.
# shellcheck disable=SC2154  # template_repo, template_ref and template_sha are the caller's
template_pinned() {
  local now
  now="$(GIT_TERMINAL_PROMPT=0 git ls-remote "https://github.com/$template_repo" \
           "refs/tags/$template_ref" "refs/tags/$template_ref^{}" 2>/dev/null \
         | awk -v t="refs/tags/$template_ref" '$2 == t "^{}" { p = $1 } $2 == t { d = $1 } END { print (p != "" ? p : d) }')" || now=""
  [ -n "$now" ] || stop "could not read which commit $template_repo@$template_ref names (git ls-remote https://github.com/$template_repo)" \
    "  fix: run it again; it needs github.com"
  [ "$now" = "$template_sha" ] || stop "the template tag $template_repo@$template_ref names commit $now, not $template_sha, the one this plinth was tested with" \
    "  the tag moved after this plinth was released; nothing was created" \
    "  fix: none here; report it at https://github.com/coolbress/plinth/issues"
}

# What people get (#1474): --gives=<choice>, written into the render's
# docs/agents/product.md, the record coolbress/plinth-template#409 renders
# with every value `not recorded`. gives_text <choice> prints the value the
# record gets, or fails for a choice it does not know; `not-decided` is the
# record's own `not decided`. Not given, the record stays as rendered.
# shellcheck disable=SC2034 # read by both doors, which source this file
gives_choices="command, link, file or not-decided"
gives_text() {
  case "$1" in
    command)     echo "a command people install and run" ;;
    link)        echo "a link people open in a browser" ;;
    file)        echo "a file or a document it makes" ;;
    not-decided) echo "not decided" ;;
    *) return 1 ;;
  esac
}
# gives_write <dir> <value>: the record's one `- gives: not recorded` line
# becomes `- gives: <value>`. Fails, changing nothing, when the render has no
# record or not exactly that one line: the answer would be lost.
gives_write() {
  local f="$1/docs/agents/product.md"
  [ -f "$f" ] && [ "$(grep -cx -- '- gives: not recorded' "$f")" = 1 ] || return 1
  awk -v v="$2" '$0 == "- gives: not recorded" { print "- gives: " v; next } { print }' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
}

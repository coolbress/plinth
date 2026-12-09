#!/usr/bin/env bash
# The door: create a repository with the wall already up, or create nothing.
#
#   new-project.sh [<owner>/]<name> [--license=<spdx>|proprietary] [--archetype=<a>] [--dir=<path>]
#                  [--private|--public] [--third-party-review|--no-third-party-review]
#                  [--code-of-conduct=<contact>|--no-code-of-conduct]
#                  [--description=<one line>|--no-description]
#                  [--records-language=<language in English>]
#                  [--gives=command|link|file|not-decided]
#                  [--custom-user-model|--no-custom-user-model]   (web only)
#                  [--scheduled-run|--no-scheduled-run]   (cli only)
#                  [--calls-claude|--no-calls-claude]   (cli, dashboard, backend)
#                  [--render-worker|--no-render-worker]   (backend only)
#                  [--force-defaults] [--host=github|gitlab]
#                  [--hosting=render|railway|digitalocean|fly|vps|home]   (web)
#                  [--hosting=local|render]   (dashboard)
#   new-project.sh --preflight [<the same arguments>]
#   new-project.sh [<owner>/]<name> --check [<the same arguments>]
#   new-project.sh --readiness
#   new-project.sh --where
#
# --preflight runs steps 1 and 2 below (the tools, gh's login and its token)
# and ends with `preflight: ok`, reading nothing about an owner, a repository
# or the template; the name is optional. /plinth:new-project runs it before
# its first question, so a missing uv or a token without workflow stops the
# person before they answer anything (#771).
#
# Every choice is a flag, and a flag not given takes its default: cli, MIT,
# public, ~/<name>, no third-party reviewer, no code of conduct, no
# description. /plinth:new-project asks for the ones not given (#765, #772);
# this script asks nothing. --public, --no-third-party-review,
# --no-code-of-conduct and --no-description say the default out loud, so a
# run can give every choice. --description is also README.md's first line, and
# --records-language (default English, a language named in English such as
# Japanese) the language AGENTS.md says the project's records are written in
# (coolbress/plinth-template#331). A web project starts with its own user
# model, accounts.User (coolbress/plinth-template#332), unless
# --no-custom-user-model says otherwise (#1092): Django sets it before the
# first migrate, and changing it later is done by hand. --scheduled-run
# (cli only, #1070) also runs the command on GitHub on a schedule, while the
# person's computer is off, its results kept as each run's artifact
# (coolbress/plinth-template#363); the default runs it on the computer only.
# --calls-claude (cli, dashboard or backend, #1071) adds the Anthropic SDK,
# the one module that calls it, tests that need no key and the README on the
# key's spend limits (coolbress/plinth-template#371, #373). The key itself is
# never asked: the person makes it later and puts it in .env.
# --render-worker (backend only, #1072) runs the project all the time as a
# Render background worker, a bot or a service: bot.py, its tests with fake
# messages, render.yaml with the token as a secret, and a page each on
# connecting Discord, Slack or Telegram (coolbress/plinth-template#376-#378).
# The token is never asked: it goes into Render.
# --gives=command|link|file|not-decided (#1474) writes what people get into
# the render's docs/agents/product.md (coolbress/plinth-template#409), whose
# values are otherwise `not recorded`; not-decided writes `not decided`.
# --code-of-conduct renders the Contributor
# Covenant 3.0 naming <contact> for reports, unless the owner's `.github`
# publishes a code of conduct, which then applies instead (#772). --third-party-review renders the caller of the `third-party /
# review` check; the ruleset does not require it (#765).
#
# --host gitlab hands the run to scripts/new-project-gitlab.sh (#353).
#
# Preflight, in order, before anything exists; step 1 names every miss at
# once, each with its fix (#1067), and from step 2 the first miss stops:
#   1 tools       claude >= 2.1.274, git >= 2.37 and an identity for the first
#                 commit, uv, gh logged in (warnings: token in the environment,
#                 native Windows)
#   2 token       classic: scopes repo and workflow; delete_repo is an opt-in the
#                 fixes name apart (#1034), and without it rollback is off. Fine-grained: the admin path, because
#                 its reach over a repository that does not exist yet cannot be read.
#   3 owner       exists; your own login or an organization you belong to
#   4 visibility  the repository must not exist yet. --private: an owner on
#                 GitHub Free stops (no ruleset stands on its private repository),
#                 and so does a classic token that could read your plan with
#                 read:user and lacks it; a plan no scope would show is said, and
#                 the ruleset call decides
# Then: render the box (copier, one tested tag; a refused answer stops here,
# before anything exists on GitHub), create, push main (the baseline,
# before the wall, and the proof the token can push), confirm main is the
# default branch the ruleset will target, labels, ruleset, secret scanning,
# Dependabot, private vulnerability reporting (public only), Actions allowlist
# (each archetype's release actions named), squash only, CodeQL (once GitHub has detected
# the languages, and waited for until its first analysis of main is done), and
# the first pull request, whose workflow must start. Then the baseline's CI
# run, red because it ran before the wall, has its failed jobs re-run (#401).
# Last, whether the gh credential the agent inherits has administration on the
# new repository.
# A private repository gets the same ruleset and check names; its code_scanning
# rule and CodeQL only where GitHub Code Security reads enabled on it, push
# protection only where GitHub Secret Protection does, and the end names each
# part left out (#350). Neither product is turned on here: each is billed.
#
# fail-closed: after the repository is created, a fatal exit before setup
# completes attempts a best-effort deletion -- the trap fires on `created=1`
# alone and does not inspect the wall, so a failure after the ruleset is applied
# deletes too. The local clone stays; a failed deletion prints the URL loudly.
# Two steps are not fatal and warn instead: a label that cannot be created, and
# a CodeQL default setup slow to configure or to pick the first pull request up
# (the door pushes one empty commit itself, which is analysed; then it warns).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The box, at the one tag this version of plinth is tested with and the
# commit that tag named then (checked before anything is created, #519), and
# the workflow file it ships (the first pull request's run is looked up by it).
# Then the renderer, at one version with every dependency at one version:
# copier runs as you, with your git configuration in reach, and an unpinned
# resolution would let any package published later run there. Both come from
# tools/copier, their one source (#1220): its uv.lock goes to uv as
# constraints (scripts/lib/copier-pin.sh), and Dependabot raises it. Raising
# the tag with its commit is the only edit here.
template_repo="coolbress/plinth-template"
template_ref="v1.57.0"
template_sha="bc3cfb2257d57a78d0aa4630e0457cd4ae930495"
template_ci=".github/workflows/ci.yml"
# shellcheck source=scripts/lib/copier-pin.sh
. "$here/lib/copier-pin.sh"
copier_version="$(copier_pin_version "$here/..")"
claude_floor="2.1.274"
# Installing the plugin needs git 2.37 (tests/install-smoke.sh, #171), which
# reads this line; the door itself needs 2.28 (init -b, switch). One floor, the
# higher, so the door and the install never disagree (#771).
git_floor="2.37"
tutorial="https://github.com/coolbress/plinth/blob/main/docs/tutorials/getting-started.md"

# --host: github (this script) or gitlab (scripts/new-project-gitlab.sh, #353).
# Taken out before the rest is parsed, so a GitHub run without it reads its
# arguments exactly as before. The GitLab door gets the pins above from here,
# so the template tag and copier's version have one source.
#
# --readiness reads, before the host is asked, whether each host's CLI is
# installed and logged in, and as whom: one line per host, `ok` or `missing`,
# and exit 0. It writes nothing: `gh auth status`, `glab auth status` and a GET
# of each one's user (#1067). The chosen host's whole check is --preflight.
#
# --check runs every check a run makes before it renders (the tools, the
# token, the owner, the name taken or not, the folder, the plan for --private,
# the template's own refusals of the name for the archetype), then prints
# `check: ok` and creates nothing. /plinth:new-project runs it on each name
# it suggests, and on a typed one, before showing it, and on the visibility
# when private is chosen (#1067). Taken out here with --host, so a command
# printed from the arguments never carries it.
#
# --where reads the folder it is run in, from local state only (no network, no
# gh or glab), and prints one `folder:` line, plus `toplevel: <path>` inside a
# repository, then exit 0 (#1121). /plinth:new-project runs it before its first
# question, to offer the right path when the folder already holds a project:
#   empty                      nothing but the ignore list (.DS_Store, .claude, …)
#   home                       the home folder itself
#   files                      something else, and not a repository
#   git-no-remote              a repository with no remote
#   git-remote <host> <path>   origin (else the first remote) on github.com or gitlab.com
#   git-remote-other <host>    origin on another host
#   plinth-made <path> <commit>  rendered from plinth's template (the guide's
#                              test, scripts/lib/copier-answers.sh); <path> is
#                              `none` with no remote on either host
# A subfolder of a repository reads as the repository, named by `toplevel:`;
# a repository at the home folder itself (dotfiles) is not counted.
# Then `plinth: this session runs X; Y is installed: …` when Claude Code has a
# newer plinth installed than the copy running (#1370); otherwise nothing.
host=github; rest=(); host_next=0; check=0; readiness=0; where=0
for a in "$@"; do
  if [ "$host_next" = 1 ]; then host="$a"; host_next=0; continue; fi
  case "$a" in --host) host_next=1 ;; --host=*) host="${a#*=}" ;; --check) check=1 ;; --readiness) readiness=1 ;;
    --where) where=1 ;; *) rest+=("$a") ;; esac
done
if [ "$where" = 1 ]; then
  # shellcheck source=scripts/lib/copier-answers.sh
  . "$here/lib/copier-answers.sh"
  # A repository rooted at the home folder (dotfiles kept in git) is not a
  # project: the folders under it read by their own contents, home as home.
  home_p="$(cd "${HOME:-/nonexistent}" 2>/dev/null && pwd -P)" || home_p=""
  if top="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ] \
     && [ "$(cd "$top" && pwd -P)" != "$home_p" ]; then
    remote="$(git -C "$top" remote | grep -x origin || git -C "$top" remote | head -n 1)"
    url=""; [ -z "$remote" ] || url="$(git -C "$top" remote get-url "$remote" 2>/dev/null)" || url=""
    # https://host/path(.git), ssh://user@host[:port]/path, user@host:path
    rhost=""; rpath=""
    case "$url" in
      *://*) rest_url="${url#*://}"; rest_url="${rest_url#*@}"; rhost="${rest_url%%/*}"; rhost="${rhost%%:*}"; rpath="${rest_url#*/}" ;;
      *@*:*) rest_url="${url#*@}"; rhost="${rest_url%%:*}"; rpath="${rest_url#*:}" ;;
    esac
    rhost="$(tr '[:upper:]' '[:lower:]' <<<"$rhost")"; rpath="${rpath%/}"; rpath="${rpath%.git}"
    if made_by_plinth "$top/.copier-answers.yml" "$template_repo"; then
      case "$rhost" in github.com|gitlab.com) ;; *) rpath=none ;; esac
      echo "folder: plinth-made ${rpath:-none} $(copier_answer "$top/.copier-answers.yml" _commit)"
    elif [ -z "$url" ]; then echo "folder: git-no-remote"
    elif [ "$rhost" = github.com ] || [ "$rhost" = gitlab.com ]; then echo "folder: git-remote $rhost $rpath"
    else echo "folder: git-remote-other ${rhost:-unknown}"; fi
    echo "toplevel: $top"
  elif [ -n "$home_p" ] && [ "$(pwd -P)" = "$home_p" ]; then echo "folder: home"
  else
    state=empty
    for f in * .[!.]* ..?*; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      case "$f" in .DS_Store|.localized|Thumbs.db|desktop.ini|.claude|.vscode|.idea) ;; *) state=files; break ;; esac
    done
    echo "folder: $state"
  fi
  # A session started before an update runs the older plinth's files, and
  # with them the older template pin (#1370). Claude Code records what it
  # installed in plugins/installed_plugins.json under its config folder:
  # plugins."plinth@plinth"[].version, one entry per scope, a project or
  # local one with its projectPath. A project or local entry for this folder
  # is the one compared, being the narrower scope; else the user entry. A
  # newer one than this copy's plugin.json is one line. A file
  # that cannot be read, or a version that is not dotted digits, prints
  # nothing: a failed read is not a warning.
  python3 -I - "${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}/plugins/installed_plugins.json" \
    "$here/../.claude-plugin/plugin.json" "$(pwd -P)" <<'PY' 2>/dev/null || true
import json, os, sys
def ver(s):
    parts = str(s).split(".")
    return tuple(int(p) for p in parts) if all(p.isdigit() for p in parts) else None
installed_file, plugin_file, here = sys.argv[1:4]
running = json.load(open(plugin_file))["version"]
near, user = [], []
for e in json.load(open(installed_file))["plugins"].get("plinth@plinth", []):
    pp = e.get("projectPath")
    if not pp:
        user.append(e)
    elif (here + "/").startswith(os.path.realpath(pp).rstrip("/") + "/"):
        near.append(e)
best = None
for e in near or user:
    v = ver(e.get("version"))
    if v and (best is None or v > best[0]):
        best = (v, e["version"])
r = ver(running)
if r and best and best[0] > r:
    print("plinth: this session runs %s; %s is installed: restart Claude Code (or /reload-plugins) to use it" % (running, best[1]))
PY
  exit 0
fi
if [ "$readiness" = 1 ]; then
  if ! command -v gh >/dev/null; then echo "github: missing, gh (GitHub CLI) is not installed"
  elif ! gh auth status >/dev/null 2>&1; then echo "github: missing, gh is not logged in"
  else echo "github: ok, gh logged in as $(gh api user --jq .login 2>/dev/null || echo '(login not readable)')"; fi
  if ! command -v glab >/dev/null; then echo "gitlab: missing, glab (GitLab CLI) is not installed"
  elif ! glab auth status --hostname gitlab.com >/dev/null 2>&1; then echo "gitlab: missing, glab is not logged in to gitlab.com"
  else
    gl_login="$(glab api --hostname gitlab.com user 2>/dev/null | sed -n 's/.*"username": *"\([^"]*\)".*/\1/p')" || gl_login=""
    echo "gitlab: ok, glab logged in to gitlab.com as ${gl_login:-(login not readable)}"
  fi
  exit 0
fi
[ "$host_next" = 0 ] || { echo "--host needs a value: github or gitlab" >&2; exit 2; }
case "$host" in
  github) set -- ${rest[@]+"${rest[@]}"} ;;
  gitlab) [ "$check" = 0 ] || rest+=(--check)
          PLINTH_DOOR_TEMPLATE_REPO="$template_repo" PLINTH_DOOR_TEMPLATE_REF="$template_ref" \
            PLINTH_DOOR_TEMPLATE_SHA="$template_sha" \
            PLINTH_DOOR_COPIER_VERSION="$copier_version" \
            PLINTH_DOOR_CLAUDE_FLOOR="$claude_floor" PLINTH_DOOR_GIT_FLOOR="$git_floor" \
            exec "$here/new-project-gitlab.sh" ${rest[@]+"${rest[@]}"} ;;
  *)      echo "--host is github or gitlab (got: $host)" >&2; exit 2 ;;
esac

usage="usage: new-project.sh [<owner>/]<name> [--license=<spdx>] [--archetype=<a>] [--dir=<path>] [--private|--public] [--third-party-review|--no-third-party-review] [--code-of-conduct=<contact>|--no-code-of-conduct] [--description=<one line>|--no-description] [--records-language=<language>] [--gives=command|link|file|not-decided] [--custom-user-model|--no-custom-user-model] [--scheduled-run|--no-scheduled-run] [--calls-claude|--no-calls-claude] [--render-worker|--no-render-worker] [--force-defaults] [--host=github|gitlab] [--hosting=<place>] [--preflight] [--check] [--readiness] [--where]"
preflight=0; target=""; lic=mit; arch=cli; dir=""; private=0; force_defaults=0; place=""; review=0; review_said=""; said_public=0
coc=0; coc_contact=""; coc_said=""; desc=""; desc_said=""; lang=""; cum=""; cum_said=""; sched=0; sched_said=""; claude=0; claude_said=""; worker=0; worker_said=""; unset gives
for a in "$@"; do case "$a" in
  --code-of-conduct=*)  coc=1; coc_contact="${a#*=}"; coc_said="$coc_said+" ;;
  --code-of-conduct)    echo "--code-of-conduct needs the address reports go to: --code-of-conduct=<email or web page>"$'\n'"$usage" >&2; exit 2 ;;
  --no-code-of-conduct) coc=0; coc_said="$coc_said-" ;;
  --description=*)      desc="${a#*=}"; desc_said="$desc_said+" ;;
  --no-description)     desc=""; desc_said="$desc_said-" ;;
  --records-language=*) lang="${a#*=}" ;;
  --gives=*)            gives="${a#*=}" ;;
  --custom-user-model)    cum=1; cum_said="$cum_said+" ;;
  --no-custom-user-model) cum=0; cum_said="$cum_said-" ;;
  --scheduled-run)        sched=1; sched_said="$sched_said+" ;;
  --no-scheduled-run)     sched=0; sched_said="$sched_said-" ;;
  --calls-claude)         claude=1; claude_said="$claude_said+" ;;
  --no-calls-claude)      claude=0; claude_said="$claude_said-" ;;
  --render-worker)        worker=1; worker_said="$worker_said+" ;;
  --no-render-worker)     worker=0; worker_said="$worker_said-" ;;
  --private)     private=1 ;;
  --public)      said_public=1 ;;
  --third-party-review)    review=1; review_said="$review_said+" ;;
  --no-third-party-review) review=0; review_said="$review_said-" ;;
  --force-defaults) force_defaults=1 ;;
  --preflight)   preflight=1 ;;
  --license=*)   lic="${a#*=}" ;;
  --archetype=*) arch="${a#*=}" ;;
  --dir=*)       dir="${a#*=}" ;;
  --hosting=*)   place="${a#*=}" ;;
  -*)            echo "unknown option: $a"$'\n'"$usage" >&2; exit 2 ;;
  *)             [ -z "$target" ] || { echo "one name only: $target, $a"$'\n'"$usage" >&2; exit 2; }; target="$a" ;;
esac; done
[ -n "$target" ] || [ "$preflight" = 1 ] || { echo "$usage" >&2; exit 2; }
[ "$private$said_public" != 11 ] || { echo "--private and --public: choose one"$'\n'"$usage" >&2; exit 2; }
case "$review_said" in *+*-*|*-*+*) echo "--third-party-review and --no-third-party-review: choose one"$'\n'"$usage" >&2; exit 2 ;; esac
case "$coc_said" in *+*-*|*-*+*) echo "--code-of-conduct and --no-code-of-conduct: choose one"$'\n'"$usage" >&2; exit 2 ;; esac
case "$desc_said" in *+*-*|*-*+*) echo "--description and --no-description: choose one"$'\n'"$usage" >&2; exit 2 ;; esac
case "$cum_said" in *+*-*|*-*+*) echo "--custom-user-model and --no-custom-user-model: choose one"$'\n'"$usage" >&2; exit 2 ;; esac
[ -z "$cum" ] || [ "$arch" = web ] || { echo "--custom-user-model and --no-custom-user-model are for --archetype=web only"$'\n'"$usage" >&2; exit 2; }
case "$sched_said" in *+*-*|*-*+*) echo "--scheduled-run and --no-scheduled-run: choose one"$'\n'"$usage" >&2; exit 2 ;; esac
[ -z "$sched_said" ] || [ "$arch" = cli ] || { echo "--scheduled-run and --no-scheduled-run are for --archetype=cli only"$'\n'"$usage" >&2; exit 2; }
case "$claude_said" in *+*-*|*-*+*) echo "--calls-claude and --no-calls-claude: choose one"$'\n'"$usage" >&2; exit 2 ;; esac
case "$arch" in cli|dashboard|backend) ;; *) [ -z "$claude_said" ] || { echo "--calls-claude and --no-calls-claude are for --archetype=cli, dashboard or backend only"$'\n'"$usage" >&2; exit 2; } ;; esac
case "$worker_said" in *+*-*|*-*+*) echo "--render-worker and --no-render-worker: choose one"$'\n'"$usage" >&2; exit 2 ;; esac
[ -z "$worker_said" ] || [ "$arch" = backend ] || { echo "--render-worker and --no-render-worker are for --archetype=backend only"$'\n'"$usage" >&2; exit 2; }
# Not given, a web project gets its own user model (#1092).
[ -n "$cum" ] || { [ "$arch" != web ] || cum=1; }
# The contact is written into CODE_OF_CONDUCT.md: one line, so it is not
# refused after the repository exists. The description and the records
# language are checked by answers_fit, below.
if [ "$coc" = 1 ] && { [ -z "${coc_contact//[[:space:]]/}" ] || [[ "$coc_contact" == *$'\n'* ]]; }; then
  echo "--code-of-conduct= needs one line: the email address or web page reports go to"$'\n'"$usage" >&2; exit 2; fi
# stop, warn, below, choices_of, read_into, unread_why and answers_fit, shared with the GitLab door.
# shellcheck source=scripts/lib/door.sh
. "$here/lib/door.sh"
answers_fit "$usage" "$desc" "$lang"
# What people get (#1474): one of the four, or not given.
gives_value=""
if [ -n "${gives+x}" ] && [ -n "$gives" ]; then
  gives_value="$(gives_text "$gives")" || { echo "--gives is $gives_choices (got: $gives)"$'\n'"$usage" >&2; exit 2; }
elif [ -n "${gives+x}" ]; then echo "--gives needs a value: $gives_choices"$'\n'"$usage" >&2; exit 2; fi
# sq: an argument as one shell word, for every command printed to be pasted.
# shellcheck source=scripts/lib/shell-word.sh
. "$here/lib/shell-word.sh"
# The same request as a public one, for the stops that offer it. Each argument
# quoted as the admin-token command's are, so a description with Hangul, a
# space or a quote is printed as typed (#1065).
public_cmd="/plinth:new-project"
for a in "$@"; do [ "$a" = --private ] || public_cmd="$public_cmd $(sq "$a")"; done
# The name's length, before any tool or login is read (#1053).
[ -z "$target" ] || name_fits "${target#*/}"

# ── 1 tools ──────────────────────────────────────────────────────────────
# Each miss is kept, not a stop, so one run names every item missing (#1067);
# the login is read only where gh is installed, and step 2 only where it is
# logged in.
command -v git >/dev/null || miss "git is not installed" "  fix: macOS: xcode-select --install; Debian/Ubuntu: sudo apt install git"
if command -v git >/dev/null; then
  git_v="$(git --version | awk '{print $3}')"
  below "$git_floor" "$git_v" && miss "git $git_v is too old ($git_floor or newer: installing the plugin needs it)" "  fix: upgrade git (macOS: brew install git)"
  git_identity
fi
command -v uv  >/dev/null || miss "uv is not installed (it renders the template)" "  fix: curl -LsSf https://astral.sh/uv/install.sh | sh" \
  "  in Claude Code, type it after ! (! curl ...), then restart Claude Code (or open a new shell) so it finds uv"
command -v gh  >/dev/null || miss "gh (GitHub CLI) is not installed" "  fix: https://cli.github.com, then gh auth login"
command -v python3 >/dev/null || miss "python3 is not installed (it shapes the ruleset for the archetype)" "  fix: macOS: xcode-select --install; Debian/Ubuntu: sudo apt install python3"
command -v claude >/dev/null || miss "claude (Claude Code) is not installed" "  fix: curl -fsSL https://claude.ai/install.sh | bash"
if command -v claude >/dev/null; then
  claude_v="$(claude --version 2>/dev/null | awk '{print $1}')" || claude_v=""
  below "$claude_floor" "${claude_v:-0}" && miss "claude ${claude_v:-?} is below the supported floor $claude_floor" "  fix: claude update"
fi
if command -v gh >/dev/null; then
  gh auth status >/dev/null 2>&1 || { miss "gh is not logged in" "  fix: gh auth login   (browser login; the token stays in the keychain)"; misses_stop; }
else
  misses_stop
fi
# How long each wait below may take: GitHub detecting the languages, CodeQL
# default setup's first analysis of main, and the first pull request being
# picked up by CI and CodeQL (three waits, so three times this at worst). 300 s
# covers the second, a CodeQL run for Python and Actions on a fresh runner;
# the other two usually end within a minute. Tests shorten it; a typo must
# stop here, not after the repository exists.
first_pr_wait="${PLINTH_FIRST_PR_WAIT:-300}"
[ -n "$copier_version" ] || stop "tools/copier/pyproject.toml names no copier==<version>: the plinth install is incomplete" "  fix: claude plugin update plinth@plinth"
case "$first_pr_wait" in ''|*[!0-9]*) stop "PLINTH_FIRST_PR_WAIT must be a whole number of seconds (got: $first_pr_wait)" "  fix: unset PLINTH_FIRST_PR_WAIT" ;; esac
# Read as base 10: bash arithmetic takes a leading zero as octal, so 08 would
# abort with "value too great for base" after the repository exists (#539).
first_pr_wait=$((10#$first_pr_wait))
# The Assisted-by line the first pull request ends with when an agent runs this
# (the skill sets it to its own <agent>:<model>, as CONTRIBUTING.md asks), read
# as the GitLab path reads it.
assisted_by="${PLINTH_ASSISTED_BY:-}"
[ -z "$assisted_by" ] || [[ "$assisted_by" =~ ^[A-Za-z0-9._-]+:[A-Za-z0-9._-]+$ ]] \
  || stop "PLINTH_ASSISTED_BY must be <agent>:<model>, e.g. Claude:claude-opus-5-5 (got: $assisted_by)" "  fix: unset it, or set it in that form"

if [ "${PLINTH_TOKEN_SOURCE:-}" != prompt ]; then
  for v in GH_TOKEN GITHUB_TOKEN; do
    [ -n "${!v:-}" ] && warn "$v is set in the environment; the agent can read it. Prefer gh auth login (keychain)."
  done
fi
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) warn "native Windows is not tested; use WSL2" ;; esac

# ── 2 token ──────────────────────────────────────────────────────────────
login="$(gh api user --jq .login)"
case "$target" in
  */*) owner="${target%%/*}"; name="${target#*/}" ;;
  *)   owner="$login"; name="$target" ;;
esac
# A preflight with no name yet: the token's checks below name <name> in its place.
[ -n "$target" ] || name="<name>"
[ -z "$target" ] || [[ "$owner" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ && "$name" =~ ^[A-Za-z0-9._][A-Za-z0-9._-]*$ ]] \
  || stop "'$target' is not <name> or <owner>/<name> (letters, digits, . _ -; a bare name goes under $login)"
repo="$owner/$name"
url="https://github.com/$repo"
dir="${dir:-$HOME/$name}"

# A classic token answers with X-OAuth-Scopes; a fine-grained or app token has no such header.
# The sed reads to the end: one that quit at the blank line closed the pipe on a
# tr still writing the body, and pipefail failed the read (Ubuntu 26.04, #788).
headers="$(gh api -i user 2>&1 | tr -d '\r' | sed '/^$/,$d')" || stop "cannot read api.github.com/user as $login:" "$headers"
scopes="$(awk 'tolower($1)=="x-oauth-scopes:"{sub(/^[^:]*: ?/,""); print; exit}' <<<"$headers")"
has_scope() { grep -qE "(^|,) *$1 *(,|$)" <<<"$scopes"; }
# gh reads these before the login it stores: with one set, a login or refresh
# changes nothing this script sees, so the fix says to unset it first.
env_first=""; env_where=""
if [ "${PLINTH_TOKEN_SOURCE:-}" != prompt ]; then
  env_vars=""
  for v in GH_TOKEN GITHUB_TOKEN; do [ -z "${!v:-}" ] || env_vars="$env_vars $v"; done
  [ -z "$env_vars" ] || env_first="first: unset$env_vars where the door runs (Claude Code: in the shell that started it, then restart it); gh uses it before any login"
  # Usually exported from a shell startup file, so an unset alone comes back; after
  # the clean-up the login below and the door run inside Claude Code (#285).
  [ -z "$env_vars" ] || env_where="it usually comes from a shell startup file (~/.zshrc, ~/.bashrc, or ~/.zshenv, which every zsh reads, Claude Code's own shell included): remove it there, or the next shell has it again; after that and a restart, the login and the door run inside Claude Code, no terminal switch"
fi
rollback="on"
if grep -qi '^x-oauth-scopes:' <<<"$headers"; then
  missing=""
  for s in repo workflow; do has_scope "$s" || missing="$missing$s,"; done
  [ -z "$missing" ] || stop "gh's token lacks the scope(s) ${missing%,} (it has: ${scopes:-none})" \
    ${env_first:+"  $env_first"} \
    ${env_where:+"  $env_where"} \
    ${env_first:+"  then, if gh holds no login of its own: gh auth login -s repo,workflow instead of the refresh below"} \
    "  fix: gh auth refresh -h github.com -s repo,workflow" \
    "  optional, apart: gh auth refresh -h github.com -s delete_repo lets a failed run delete the repository it created, and lets the login delete any repository it administers; without it a failed run leaves the repository and prints where to delete it" \
    "  it runs here, in Claude Code too, typed after ! (! gh auth refresh ...): it prints a one-time code and a URL, and a browser finishes it; nothing secret is typed" \
    "  a personal access token instead: https://github.com/settings/tokens with the same scopes"
  has_scope delete_repo || rollback="off (no delete_repo scope; on failure the repository stays: delete it at $url/settings)"
elif [ "${PLINTH_TOKEN_SOURCE:-}" = prompt ]; then
  rollback="best effort (fine-grained token: needs Administration: write on $owner's repositories)"
elif [ "$preflight" = 1 ]; then
  # The admin-token path below prints the whole command, which needs the
  # answers the questions give; before them, the browser login is the fix.
  stop "gh is using a fine-grained token; whether it reaches a repository that does not exist yet cannot be read" \
    ${env_first:+"  $env_first"} \
    ${env_where:+"  $env_where"} \
    "  fix: gh auth login -s repo,workflow   (browser login; delete_repo is an opt-in, added apart: it lets a failed run delete what it created)" \
    "  it runs here, in Claude Code too, typed after ! (! gh auth login ...): it prints a one-time code and a URL, and a browser finishes it; nothing secret is typed" \
    "  to keep the fine-grained token instead: run the door with every choice given; it stops here and prints the command for a separate terminal window"
else
  # A fine-grained admin token, pre-filled for this owner (GitHub's token-template
  # parameters); the repository selection has no parameter, so it is named.
  # `members` only for an organization, whose membership step 3 reads. `actions`
  # lets it re-run the baseline's failed jobs once the wall stands (#429).
  kind_now="$(gh api "users/$owner" --jq .type 2>/dev/null)" || kind_now=""
  token_link="https://github.com/settings/personal-access-tokens/new?name=plinth+new-project&target_name=$owner&expires_in=7&administration=write&contents=write&workflows=write&pull_requests=write&actions=write"
  [ "$kind_now" = Organization ] && token_link="$token_link&members=read"
  # A lookup that failed is not "a personal account": an organization's token would
  # then lack Members and fail step 3, so the stop names it (#286 review).
  kind_note=""
  [ -n "$kind_now" ] || kind_note="the type of $owner could not be read: if it is an organization, also set Organization permissions Members: read"
  # The command is pasted into another shell: each argument quoted, so a
  # description or contact with a space or a quote reads back as one, and the
  # Assisted-by the skill set carried, so the run there keeps it (#923).
  # sq (scripts/lib/shell-word.sh) single-quotes, where printf %q would
  # print Hangul as escaped bytes on macOS's bash 3.2.
  admin_args=""
  for a in "$@"; do admin_args="$admin_args${admin_args:+ }$(sq "$a")"; done
  admin_env=""
  [ -z "$assisted_by" ] || admin_env="PLINTH_ASSISTED_BY=$assisted_by "
  stop "gh is using a fine-grained token; whether it reaches a repository that does not exist yet cannot be read" \
    "  fix, either of two. The browser login is shorter, but its token is scoped repo across the account rather than" \
    "  to selected repositories; the admin-token path keeps the fine-grained token's narrow reach." \
    "  1. log gh in through a browser with the scopes the door reads, then run the door again where you ran it:" \
    ${env_first:+"     $env_first"} \
    ${env_where:+"     $env_where"} \
    "       gh auth login -s repo,workflow" \
    "     it runs in Claude Code too, typed after ! (! gh auth login ...): it prints a one-time code and a URL, and a browser finishes it; nothing secret is typed" \
    "  2. run the door with an admin token, typed at a prompt (never on the command line)," \
    "     in a separate terminal window (not through ! in Claude Code: that has no terminal to prompt at):" \
    "    P=$(sq "$here")" \
    "    $admin_env\"\$P/with-admin-token.sh\" \"\$P/new-project.sh\" \\" \
    "      $admin_args" \
    "     the token, fine-grained, pre-filled for $owner (7 days; its${kind_note:+ repository} permissions already set):" \
    "       $token_link" \
    ${kind_note:+"     $kind_note"} \
    "     the one choice left there: Repository access \"All repositories\" (a repository that does not exist yet is not selectable)" \
    "     or classic: scopes repo and workflow, and delete_repo if a failed run should delete what it created (https://github.com/settings/tokens)"
fi

misses_stop
if [ "$preflight" = 1 ]; then
  echo "preflight: ok (tools; gh logged in as $login, scopes: ${scopes:-none}; rollback: ${rollback%% (*})"
  exit 0
fi

# ── 3 owner ──────────────────────────────────────────────────────────────
kind="$(gh api "users/$owner" --jq .type 2>/dev/null)" \
  || stop "owner '$owner' does not exist on GitHub (users/$owner)"
if [ "$kind" = Organization ]; then
  role="$(gh api "orgs/$owner/memberships/$login" --jq .role 2>/dev/null)" \
    || stop "you ($login) are not a member of the organization '$owner', or the token cannot read memberships (classic: read:org; fine-grained: Organization permissions Members: read)" \
      "  fix: ask an owner of $owner for membership, or create it under $login"
else
  [ "$owner" = "$login" ] \
    || stop "'$owner' is a user account other than yours ($login)" "  fix: create it as $login/$name, or under an organization you belong to"
  role=owner
fi

# ── 4 visibility ─────────────────────────────────────────────────────────
if gh api "repos/$repo" --jq .html_url >/dev/null 2>&1; then
  stop "$url already exists; the door creates new repositories only" "  fix: /plinth:floor-check $repo reads what it has"
fi
# A private repository carries a ruleset on GitHub Pro, Team and Enterprise
# only (GitHub Docs, "About rulesets", read 2026-09-30; #320). An owner whose
# plan reads `free` stops here. The plan is often not readable: `GET /user`
# carries it for a classic token with read:user or user (GitHub Docs, REST
# "Get the authenticated user", read 2026-10-01), which gh's default login
# does not ask for; a fine-grained token's answer has no `plan` at all
# (measured 2026-10-01); an organization's is shown to its owners. Where one
# scope would show it, the stop names that scope: a Free account is then
# stopped here, not created and deleted. Where nothing would, unread is not
# free and not paid: it is said, the door goes on, and the ruleset call is the
# judge, with the rollback behind it. That GitHub refuses a ruleset on a Free
# account's private repository is its documented availability, not a refusal
# measured here. The judgment needs the rollback, so without delete_repo it
# stops here instead.
visibility=public; plan=""; needs=""
if [ "$private" = 1 ]; then
  visibility=private
  if [ "$kind" = Organization ]; then
    plan_of="orgs/$owner"; needs="GitHub Team or Enterprise"; refresh_scopes="delete_repo"
    plan_why="an organization's plan is shown to its owners (a classic token: with admin:org)"
  else
    plan_of="user"; needs="GitHub Pro"; refresh_scopes="read:user,delete_repo"
    plan_why="a classic token reads it with the read:user scope; a fine-grained token's answer carries none"
  fi
  plan="$(gh api "$plan_of" --jq '.plan.name // empty' 2>/dev/null)" || plan=""
  case "$plan" in
    free) stop "$owner is on GitHub Free, and a ruleset on a private repository needs $needs: no required check could be enforced on $repo" \
            "  public instead, with the whole wall: $public_cmd" ;;
    "") if [ "$kind" != Organization ] && grep -qi '^x-oauth-scopes:' <<<"$headers" && ! has_scope read:user && ! has_scope user; then
          stop "the plan of $owner could not be read: gh's token lacks the read:user scope, and a ruleset on a private repository needs $needs" \
            ${env_first:+"  $env_first"} \
            "  fix: gh auth refresh -h github.com -s read:user   (a token typed at a prompt: one with read:user beside its other scopes)" \
            "  public instead, with the whole wall: $public_cmd"
        fi
        case "$rollback" in off*)
          stop "the plan of $owner could not be read, and this token cannot delete what it creates (no delete_repo scope): if the plan is GitHub Free, $repo would be left private with no wall" \
            "  a ruleset on a private repository needs $needs; $plan_why" \
            ${env_first:+"  $env_first"} \
            "  fix: gh auth refresh -h github.com -s $refresh_scopes" \
            "  public instead, with the whole wall: $public_cmd" ;;
        esac
        echo "plan: not verified for $owner ($plan_why). A ruleset on a private repository needs $needs: if GitHub refuses the ruleset, the repository is deleted again" ;;
  esac
fi
# An empty directory is where the user wants the project (`mkdir ~/x; cd ~/x;
# claude`, then the door), not a collision; anything in it is (#125). A listing
# that fails (a file, an unreadable directory) is not an empty one.
[ ! -e "$dir" ] || { entries="$(ls -A "$dir" 2>/dev/null)" && [ -z "$entries" ]; } \
  || stop "$dir already exists and is not an empty directory" "  fix: --dir=<another path>   (the door creates ~/<name> itself; an empty directory is fine)"
if git -C "$(dirname "$dir")" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  stop "$dir would be a repository inside the repository $(git -C "$(dirname "$dir")" rev-parse --show-toplevel)" "  fix: --dir=<a path outside it>"
fi
# The license is checked before creating, so a typo does not create and delete.
# Proprietary grants nothing and is no license GitHub lists (#995): the door
# names it itself, and the template's own list below decides whether it renders.
if [ "$(tr '[:upper:]' '[:lower:]' <<<"$lic")" = proprietary ]; then spdx=Proprietary
else
  spdx="$(gh api "/licenses/$lic" --jq .spdx_id 2>/dev/null)" \
    || stop "unknown license: $lic (mit, apache-2.0, gpl-3.0, proprietary, ... : https://api.github.com/licenses)"
fi
# The archetype and license vocabularies live in the template's copier.yml; a
# copy here would drift. Both are read from it, because copier refuses a value
# outside its own choices (measured: `Invalid choice for 'license': 'GPL-3.0'
# is not in ['MIT', 'Apache-2.0']`), and a stop here names the choices.
# Unreadable is not a stop: copier is the judge, and it renders before the
# repository is created, so a refusal creates nothing (#964).
# The tag must still name the commit this plinth was tested with (#519);
# the render below fetches that commit, not the tag, so a tag moved after
# this check changes nothing. copier records the tag all the same
# (`_commit: vX.Y.Z`, measured with copier 9.18.2).
template_pinned
# Two steps, each read through read_into so the warning below can name the
# one that failed and its error (#629): the contents API answers base64, and
# an answer without a content string (a directory, a file over 1 MB) is a gh
# api failure here, not a copier.yml with no choices.
copier_yml=""; encoded=""
if read_into encoded 'gh api' gh api "repos/$template_repo/contents/copier.yml?ref=$template_sha" \
     --jq 'if (.content|type) == "string" and .content != "" then .content else error("the answer carries no content") end'; then
  read_into copier_yml 'base64 -d' base64 -d <<<"$encoded" || :
fi
arch_choices="$(choices_of archetype)"; lic_choices="$(choices_of license)"
if [ -n "$arch_choices" ] && [ -n "$lic_choices" ]; then
  grep -qxF "$arch" <<<"$arch_choices" || stop "unknown archetype: $arch" "  the template accepts: $(tr '\n' ' ' <<<"$arch_choices")"
  grep -qxF "$spdx" <<<"$lic_choices" || stop "the template does not carry the license $spdx" "  it accepts: $(tr '\n' ' ' <<<"$lic_choices")"
else
  warn "could not read the template's archetype and license lists; copier decides (a refusal creates nothing)"
  printf '  %s\n' "$(unread_why)" >&2
fi
# The template's own refusals of the name for this archetype, read from the
# same copier.yml (#1067): copier would refuse them at the render, after every
# question; here they stop a --check, so a refused name is never suggested.
if [ -z "$copier_yml" ] && [ "$check" = 1 ]; then
  stop "could not read the template's copier.yml, so the name '$name' is not checked; nothing was created" "  $(unread_why)" "  fix: run it again"
fi
if [ -n "$copier_yml" ]; then
  if ! refused="$(python3 "$here/template-names.py" "$name" "$arch" <<<"$copier_yml")"; then
    case "$refused" in
      "copier.yml's validators"*)
        # A --check that cannot read the rules has not checked the name:
        # it says so and fails, so the skill never offers an unchecked name.
        [ "$check" != 1 ] || stop "could not read the template's name rules, so the name '$name' is not checked: $refused; nothing was created" "  fix: run it again; copier still refuses a bad name at the render, before anything is created"
        warn "could not read the template's name rules: $refused; copier decides (a refusal creates nothing)" ;;
      *) stop "the template refuses the name '$name' for the $arch archetype: $refused; nothing was created" "  fix: choose another name" ;;
    esac
  fi
fi
# With --calls-claude the template also refuses two package names (#1071):
# `claude`, whose own test would be the shipped tests/test_claude.py, and
# `anthropic`, which would hide the SDK's package. The rules above do not
# know the answer, so a --check says it here.
if [ "$claude" = 1 ]; then
  case "$(printf '%s' "$name" | tr '. -' '___' | tr '[:upper:]' '[:lower:]')" in
    claude|anthropic) stop "the template refuses the name '$name' with --calls-claude: its package would collide with the shipped tests/test_claude.py or the Anthropic SDK's own package; nothing was created" "  fix: choose another name, for example '$name-app'" ;;
  esac
fi
# So with --render-worker for `bot` (#1072), whose own test would be the
# shipped tests/test_bot.py.
if [ "$worker" = 1 ]; then
  case "$(printf '%s' "$name" | tr '. -' '___' | tr '[:upper:]' '[:lower:]')" in
    bot) stop "the template refuses the name '$name' with --render-worker: its own test would collide with the shipped tests/test_bot.py; nothing was created" "  fix: choose another name, for example '$name-app'" ;;
  esac
fi
# Where a web app runs (#677): `render`, or a place plinth lists and does not
# deploy to or check, passed as copier's `hosting` and `hosting_elsewhere`.
# A template without those questions renders for Render whatever it is given:
# v1.26.0 took `--data hosting=elsewhere --data hosting_elsewhere=home`, exited
# 0, rendered render.yaml and the Render README byte for byte, and recorded
# neither (measured with copier 9.18.2). So the answers go only to a template
# whose copier.yml asks them, and another place on any other template stops
# here, before anything exists, instead of rendering Render under its name.
hosting_data=(); place_name=Render
if [ "$arch" = web ]; then
  place="${place:-render}"
  if [ "$place" = render ]; then
    [ -z "$(choices_of hosting)" ] || hosting_data=(--data hosting=render)
  else
    places="$(choices_of hosting_elsewhere)"
    if [ -z "$places" ]; then
      [ -n "$arch_choices" ] || stop "could not read whether the template asks where a web app runs, so --hosting=$place cannot be passed safely; nothing was created" \
        "  $(unread_why)" "  fix: run it again, or drop --hosting to use Render"
      stop "the template this plinth renders ($template_repo@$template_ref) does not ask where a web app runs, so it would set the app up for Render anyway; nothing was created" \
        "  fix: drop --hosting to use Render, or wait for a plinth release whose template asks it"
    fi
    grep -qxF "$place" <<<"$places" || stop "unknown place for --hosting: $place" "  the template accepts: render $(tr '\n' ' ' <<<"$places")"
    hosting_data=(--data hosting=elsewhere --data "hosting_elsewhere=$place")
    # The choice's own label in copier.yml, the name its README section uses.
    place_name="$(sed -n "/^hosting_elsewhere:/,/^[a-z_]/p" <<<"$copier_yml" | sed -n "s/^    \(.*\): $place\$/\1/p")"
    place_name="${place_name:-$place}"
  fi
elif [ "$arch" = dashboard ]; then
  # Where a dashboard runs (#1069): on the person's computer (`local`, the
  # template's default for it) or on Render, GitHub only. The template that
  # knows `dashboard` asks it; the archetype check above stops any other.
  place="${place:-local}"
  case "$place" in
    local) place_name="this computer" ;;
    render) place_name=Render ;;
    *) stop "unknown place for --hosting with --archetype=dashboard: $place" "  the template accepts: local render" ;;
  esac
  hosting_data=(--data "hosting=$place")
elif [ -n "$place" ]; then
  stop "--hosting is for --archetype=web or dashboard only (got --archetype=$arch); nothing was created" "  fix: drop --hosting"
fi
# The third-party reviewer (#765): the template renders its caller when asked
# `third_party_review`. copier takes a --data answer to a question the
# template does not ask and renders without it (as with `hosting` above), so
# the answer goes only to a template whose copier.yml asks it, and any other
# stops here, before anything exists. The ruleset below is the same either
# way: the check reports and is not required.
review_data=(); review_howto="https://github.com/coolbress/plinth/blob/main/docs/how-to/configure-the-third-party-reviewer.md"
if [ "$review" = 1 ]; then
  if ! grep -q '^third_party_review:' <<<"$copier_yml"; then
    [ -n "$arch_choices" ] || stop "could not read whether the template can render the third-party reviewer, so --third-party-review cannot be passed safely; nothing was created" \
      "  $(unread_why)" "  fix: run it again, or drop --third-party-review and add it later: $review_howto"
    stop "the template this plinth renders ($template_repo@$template_ref) cannot render the third-party reviewer; nothing was created" \
      "  fix: drop --third-party-review and add it later: $review_howto"
  fi
  review_data=(--data third_party_review=true)
fi
# The description, the records language (coolbress/plinth-template#331), a
# web project's own user model (coolbress/plinth-template#332, #1092) and a
# cli's scheduled run (coolbress/plinth-template#363, #1070) and a call to
# Claude (coolbress/plinth-template#371, #1071) and a backend's Render worker
# (coolbress/plinth-template#376, #1072), each to a template that asks it, as the reviewer above. A template that does not ask
# would render without the answer, so one given stops here instead; an answer
# that is the default (none, English, no) changes nothing and goes nowhere.
answer_data=()
for q in description records_language custom_user_model scheduled_run calls_claude render_worker; do
  case "$q" in
    description)       v="$desc"; flag="--description"; [ -n "$v" ] || continue ;;
    records_language)  v="$lang"; flag="--records-language"; [ -n "$v" ] || continue ;;
    custom_user_model) [ "$cum" = 1 ] || continue; v=true; flag="--custom-user-model" ;;
    scheduled_run)     [ "$sched" = 1 ] || continue; v=true; flag="--scheduled-run" ;;
    calls_claude)      [ "$claude" = 1 ] || continue; v=true; flag="--calls-claude" ;;
    render_worker)     [ "$worker" = 1 ] || continue; v=true; flag="--render-worker" ;;
  esac
  if ! grep -q "^$q:" <<<"$copier_yml"; then
    [ "$q" != records_language ] || [ "$v" != English ] || continue
    # Unread, the description, the default user model, a scheduled run, a
    # call to Claude and a Render worker are passed anyway: copier ignores an
    # answer it does not ask, and the render's answers file is read for the
    # last four below,
    # before the repository exists.
    [ -n "$arch_choices" ] || [ "$q" = records_language ] || { answer_data+=(--data "$q=$v"); continue; }
    [ "$q" != description ] || continue  # not asked, it still goes onto the repository's page, as before
    [ -n "$arch_choices" ] || stop "could not read whether the template asks $q, so $flag cannot be passed safely; nothing was created" \
      "  $(unread_why)" "  fix: run it again"
    stop "the template this plinth renders ($template_repo@$template_ref) does not ask $q, so $flag would be dropped; nothing was created" \
      "  fix: drop $flag, or wait for a plinth release whose template asks it"
  fi
  answer_data+=(--data "$q=$v")
done
# A --check stops here: every validation before the ruleset has run (the
# name, the archetype and license, where a web app runs, the reviewer), and
# nothing below has been created yet.
if [ "$check" = 1 ]; then
  echo "check: ok ($repo, $visibility, $arch, folder $dir; nothing was created)"
  exit 0
fi

# The ruleset for this archetype. ruleset.json is the wall every archetype
# reports to; a service archetype's ci.yml also carries the `image` check, and
# scripts/floor-check.py, which owns that name and the archetype set, adds it
# here and expects it of the wall in CI (#127). Shaped before anything exists.
ruleset_body="$(python3 "$here/floor-check.py" --print-ruleset --ruleset "$here/../ruleset.json" --archetype "$arch")" \
  || stop "could not shape the ruleset for the archetype $arch (scripts/floor-check.py --print-ruleset)"
# The same wall without its code_scanning rule, for a private repository where
# CodeQL cannot run. Which of the two is posted is known only once the
# repository exists; both are shaped here, before it does.
ruleset_noscan=""
if [ "$private" = 1 ]; then
  ruleset_noscan="$(python3 "$here/floor-check.py" --print-ruleset --without-code-scanning --ruleset "$here/../ruleset.json" --archetype "$arch")" \
    || stop "could not shape the ruleset without code scanning for the archetype $arch (scripts/floor-check.py --print-ruleset --without-code-scanning)"
fi

# The owner's shared community-health files. GitHub applies `<owner>/.github`'s
# copy to a repository that carries none of its own, so writing ours would
# replace the owner's convention without saying so. Asked here, before anything
# exists: a lookup that fails is not an answer, and the fix is to retry or to
# choose, not to guess. `--force-defaults` skips the question and renders ours.
# The decisions are in scripts/lib/shared-github.sh; what they decide on is
# fetched here, so they can be tested on fixtures (tests/shared-github-cases.sh).
# shellcheck source=scripts/lib/shared-github.sh
. "$here/lib/shared-github.sh"
# shellcheck source=scripts/lib/rulesets.sh
. "$here/lib/rulesets.sh"
gh_read() { # <gh api args>... -> ok:<output> | err:<output>, both streams: a failure carries gh's own words
  local out
  if out="$(gh api "$@" 2>&1)"; then printf 'ok:%s' "$out"; else printf 'err:%s' "$out"; fi
}
# Three ways to end up rendering our own copies: the caller asked for them, the
# owner publishes no `.github`, or that repository is private and therefore
# never inherited from. Only a lookup that *failed* stops the run.
has_pr=no; has_forms=no; has_coc=no; has_sec=no
if [ "$force_defaults" = 0 ]; then
  vis="$(shared_repo_public "$(gh_read "repos/$owner/.github" --jq .visibility)")"
  case "$vis" in
    unknown*) stop "cannot read whether $owner/.github is public" \
               "  the API said: $(why_unknown "$vis")" \
               "  a failed lookup is not an answer: only a public .github repository is inherited from" \
               "  fix: run it again, or pass --force-defaults to render the template's own copies" ;;
    yes)
      # GitHub reads a community-health file from the root, `.github/` or
      # `docs/`. Checking only the root would miss an owner who used either of
      # the other two and write over the template this exists to protect.
      # `--silent`: only whether it exists matters, and a failure's words are on stderr.
      pr_answers=()
      for pr_path in PULL_REQUEST_TEMPLATE.md pull_request_template.md .github/PULL_REQUEST_TEMPLATE.md \
                     .github/pull_request_template.md docs/PULL_REQUEST_TEMPLATE.md docs/pull_request_template.md; do
        pr_answers+=("$pr_path" "$(gh_read "repos/$owner/.github/contents/$pr_path" --silent)")
      done
      has_pr="$(shared_of "${pr_answers[@]}")"
      # A directory is not a template, and neither is a filename: the repository
      # would end up with no form anywhere and fail the floor check the box installs.
      # The listing once, then every name in it: which of them count is decided there.
      form_answers=("$(gh_read "repos/$owner/.github/contents/.github/ISSUE_TEMPLATE" --jq '.[].name')")
      case "${form_answers[0]}" in ok:*)
        while read -r form; do
          [ -n "$form" ] && form_answers+=("$form" "$(gh_read "repos/$owner/.github/contents/.github/ISSUE_TEMPLATE/$form" --jq .content)")
        done <<<"${form_answers[0]#ok:}" ;;
      esac
      has_forms="$(shared_forms "${form_answers[@]}")"
      # Computed first, because a `case` nested inside a command substitution is
      # hard to read and was written wrong once. `bash -n` on this machine's
      # bash 3.2 did not report that error; CI's bash 5 may well have. Do not
      # read that as a hole in the check -- read it as a reason not to nest.
      case "$has_pr" in unknown*) bad_lookup="$has_pr" ;; *) bad_lookup="$has_forms" ;; esac
      case "$has_pr$has_forms" in *unknown*)
        stop "cannot read whether $owner/.github publishes shared templates" \
          "  the API said: $(why_unknown "$bad_lookup")" \
          "  a failed lookup is not an answer: writing ours could replace yours, and skipping ours could leave none" \
          "  fix: run it again, or pass --force-defaults to render the template's own copies" ;;
      esac
      # A shared folder holding only a config is not forms, and rendering ours
      # replaces it: GitHub swaps the folder whole. Say so rather than let the
      # owner's contact links and blank-issue setting disappear quietly.
      [ "$has_forms" = config-only ] &&
        warn "$owner/.github publishes an issue-template config but no form; the box renders its own forms and config, and yours will not apply to $repo"
      # The code of conduct and the security policy (#772), read by the
      # script the skill runs before it asks about a code of conduct, so the
      # two cannot disagree.
      owner_files="$("$here/owner-files.sh" "$owner" 2>&1)"
      has_coc="$(sed -n 's/^code_of_conduct: //p' <<<"$owner_files")"
      has_sec="$(sed -n 's/^security_policy: //p' <<<"$owner_files")"
      for got in "${has_coc:-unknown: no answer ($owner_files)}" "${has_sec:-unknown: no answer ($owner_files)}"; do
        case "$got" in yes|no) ;; *)
          stop "cannot read whether $owner/.github publishes a code of conduct or a security policy" \
            "  the API said: $(why_unknown "$got")" \
            "  a failed lookup is not an answer: writing ours could replace yours, and skipping ours could leave none" \
            "  fix: run it again, or pass --force-defaults to render the template's own copies" ;;
        esac
      done
      ;;
  esac
fi
# The owner's code of conduct and security policy go to a template that asks
# about them; another renders its own SECURITY.md, as before, and no code of
# conduct. A code of conduct asked for goes to a template that can render it,
# and any other stops here, before anything exists, as the reviewer does
# above. The owner's code of conduct wins over one asked for (#772).
asks() { grep -q "^$1:" <<<"$copier_yml"; }
owner_files_data=()
asks owner_has_security_policy && owner_files_data+=(--data "owner_has_security_policy=$([ "$has_sec" = yes ] && echo true || echo false)")
asks owner_has_code_of_conduct && owner_files_data+=(--data "owner_has_code_of_conduct=$([ "$has_coc" = yes ] && echo true || echo false)")
if [ "$coc" = 1 ] && [ "$has_coc" = yes ]; then
  coc=0
  warn "$owner/.github publishes a code of conduct, which applies to $repo; the box renders none, so --code-of-conduct is not used"
elif [ "$coc" = 1 ]; then
  if ! asks code_of_conduct; then
    [ -n "$arch_choices" ] || stop "could not read whether the template can render a code of conduct, so --code-of-conduct cannot be passed safely; nothing was created" \
      "  $(unread_why)" "  fix: run it again, or drop --code-of-conduct"
    stop "the template this plinth renders ($template_repo@$template_ref) cannot render a code of conduct; nothing was created" \
      "  fix: drop --code-of-conduct, or add CODE_OF_CONDUCT.md to the repository yourself after it is made"
  fi
  owner_files_data+=(--data code_of_conduct=true --data "code_of_conduct_contact=$coc_contact")
fi
own_note=""; own() { own_note="${own_note:+$own_note,} $1"; }
[ "$has_pr" = yes ] && own "pull-request template"
[ "$has_forms" = yes ] && own "issue forms"
[ "$has_coc" = yes ] && own "code of conduct"
[ "$has_sec" = yes ] && asks owner_has_security_policy && own "security policy"
[ -n "$own_note" ] && echo "$owner/.github already publishes:${own_note}; the box will not write over them"

wall_words="ruleset + CodeQL"
[ "$private" = 0 ] || wall_words="ruleset, with CodeQL and push protection only where the repository has GitHub Code Security and Secret Protection enabled (plan: ${plan:-not verified})"
# The archetypes that release from a `v*` tag (every one but `web`, which
# deploys on green, and `dashboard`, which runs where it is started or
# deploys on green, #1069) get the tag ruleset below (#772).
case "$arch" in web|dashboard) tag_ruleset=0 ;; *) tag_ruleset=1; wall_words="$wall_words + v* tags kept" ;; esac
arch_words="$arch"
case "$arch" in web|dashboard) arch_words="$arch on $place_name" ;; esac
case "$arch:${place:-render}" in *:render|dashboard:local) ;; *) arch_words="$arch_words, which plinth does not deploy to or check" ;; esac
[ "$review" = 0 ] || arch_words="$arch_words, third-party review reporting and not required"
[ "$coc" = 0 ] || arch_words="$arch_words, a code of conduct with reports to $coc_contact"
[ "$cum" != 1 ] || arch_words="$arch_words, its own user model (accounts.User)"
[ "$sched" != 1 ] || arch_words="$arch_words, run on GitHub on a schedule"
[ "$claude" != 1 ] || arch_words="$arch_words, calls Claude (the API key later, never in this chat)"
[ "$worker" != 1 ] || arch_words="$arch_words, runs as a Render background worker (the token later, never in this chat)"
[ -z "$lang" ] || [ "$lang" = English ] || arch_words="$arch_words, records in $lang"
echo "create $repo ($visibility, $spdx, $arch_words, as $role) from $template_repo@$template_ref in $dir; wall: $wall_words; then the first pull request. rollback: $rollback"

# ── create ───────────────────────────────────────────────────────────────
created=0; rendered=0
cleanup() {
  # Stopped once the render began and before the repository exists: what it
  # wrote on disk is all there is, and the next run refuses a directory that
  # is not empty, so it is named (#964). The directory was empty or absent
  # before the render, so anything in it now is this run's.
  if [ "$created" != 1 ] && [ "$rendered" = 1 ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    echo "the render stays at $dir: remove it before running again, or pass --dir=<another path>" >&2
  fi
  [ "$created" = 1 ] || return 0
  # scripts/e2e.sh reads the start of this line, and of `done:` below, as the
  # proof that this run created the repository; keep both as they are.
  echo "the wall did not go up; deleting $url (the local copy $dir stays)" >&2
  if gh repo delete "$repo" --yes >/dev/null 2>&1; then
    echo "deleted $url" >&2
  else
    printf '!! ROLLBACK FAILED: %s EXISTS WITHOUT A WALL\n!! delete it now: %s/settings (bottom of the page), or: gh repo delete %s --yes\n' \
      "$url" "$url" "$repo" >&2
  fi
}
trap cleanup EXIT

# Render, before the repository is created (#964). Name, owner, license and
# package directory are settled here: the owner renders pyproject's author and
# URLs, the license renders LICENSE, and copier.yml's validator refuses a name
# that makes no Python package before writing a file. The door's own name
# check above is GitHub's alphabet only; the template stays the one judge of a
# name, and its refusal stops before anything exists on GitHub, as on GitLab.
# Copier at its pinned version with each dependency at its pinned version,
# without the token, and before the repository exists on disk: nothing it
# writes may be a hook or a config line that a git command below, run with the
# token, would execute. Rendering into a plain directory
# and removing whatever `.git` it left, then initialising, leaves it nothing
# but content (Codex review on #118).
rendered=1
if ! copier_pinned "$here/.." env -u GH_TOKEN -u GITHUB_TOKEN uvx --quiet --from "copier==$copier_version" \
  copier copy --defaults --quiet \
  --data "project_name=$name" --data "owner=$owner" --data "license=$spdx" --data "archetype=$arch" \
  --data "owner_has_pr_template=$([ "$has_pr" = yes ] && echo true || echo false)" \
  --data "owner_has_issue_forms=$([ "$has_forms" = yes ] && echo true || echo false)" \
  --data "visibility=$([ "$private" = 1 ] && echo private || echo public)" \
  ${answer_data[@]+"${answer_data[@]}"} ${hosting_data[@]+"${hosting_data[@]}"} ${review_data[@]+"${review_data[@]}"} \
  ${owner_files_data[@]+"${owner_files_data[@]}"} \
  --vcs-ref "$template_sha" "gh:$template_repo" "$dir" < /dev/null; then
  echo "copier stopped (its words above: a refused answer, or a fetch that failed); nothing was created on GitHub" >&2
  exit 1
fi
rm -rf "$dir/.git"
# Asked for the reviewer, the render must have recorded it; otherwise the
# repository would go up without the check the person chose.
if [ "$review" = 1 ] && ! grep -qx 'third_party_review: true' "$dir/.copier-answers.yml" 2>/dev/null; then
  echo "the template did not record third_party_review: true in $dir/.copier-answers.yml, so the third-party reviewer was not rendered" >&2
  exit 1
fi
# A web project's user model is set before the first migrate or by hand, so
# one asked for must be in the render before the repository exists.
if [ "$cum" = 1 ] && ! grep -qx 'custom_user_model: true' "$dir/.copier-answers.yml" 2>/dev/null; then
  echo "the template did not record custom_user_model: true in $dir/.copier-answers.yml, so the project would start with Django's auth.User" >&2
  exit 1
fi
# A scheduled run asked for must be in the render too: without it the command
# would run only while the person's computer is on.
if [ "$sched" = 1 ] && ! grep -qx 'scheduled_run: true' "$dir/.copier-answers.yml" 2>/dev/null; then
  echo "the template did not record scheduled_run: true in $dir/.copier-answers.yml, so the command would not run on GitHub on a schedule" >&2
  exit 1
fi
# So must a call to Claude: without it the project gets no SDK, no guard that
# keeps its tests off the real API, and no README on the key's spend limits.
if [ "$claude" = 1 ] && ! grep -qx 'calls_claude: true' "$dir/.copier-answers.yml" 2>/dev/null; then
  echo "the template did not record calls_claude: true in $dir/.copier-answers.yml, so the project would not get the Anthropic SDK or the tests that keep it off the real API" >&2
  exit 1
fi
# And a Render worker: without it there is nothing for Render to run.
if [ "$worker" = 1 ] && ! grep -qx 'render_worker: true' "$dir/.copier-answers.yml" 2>/dev/null; then
  echo "the template did not record render_worker: true in $dir/.copier-answers.yml, so the project would have no worker and no render.yaml for Render to run" >&2
  exit 1
fi
if [ "$coc" = 1 ] && ! [ -s "$dir/CODE_OF_CONDUCT.md" ]; then
  echo "the template did not render CODE_OF_CONDUCT.md although a code of conduct was asked for" >&2
  exit 1
fi
# What people get goes into the record before the first commit (#1474).
if [ -n "$gives_value" ] && ! gives_write "$dir" "$gives_value"; then
  echo "the template did not render docs/agents/product.md with one \`- gives: not recorded\` line, so --gives=$gives could not be written; nothing was created on GitHub" >&2
  exit 1
fi
# Create only now: everything above is local, so a refusal there leaves
# nothing on GitHub to roll back (#964). A failed create is not rolled back
# either: its answer may be lost with the repository made, so it is named.
desc_args=(); [ -z "$desc" ] || desc_args=(--description "$desc")
if ! gh repo create "$repo" "--$visibility" ${desc_args[@]+"${desc_args[@]}"} >/dev/null; then
  echo "the create call failed (gh's words above); if GitHub created it anyway, it is at $url" >&2
  exit 1
fi
created=1
# init -b main: an empty clone would follow init.defaultBranch, and a `master`
# there leaves the ruleset (~DEFAULT_BRANCH = main) guarding an empty branch.
git init -q -b main "$dir"
git -C "$dir" remote add origin "$url.git"
git -C "$dir" add -A
git -C "$dir" commit -q -m "chore: render $template_repo@$template_ref ($arch, $spdx)"

# The baseline goes straight to main, before the wall: after it nothing does.
# It is also the proof that the token can push (a pasted token with a trailing
# space passes the API, whose headers are trimmed, and fails git's HTTP Basic).
# A throwaway `__push-probe` branch used to carry that proof and went first;
# GitHub adopts the first branch pushed to an empty repository as the default,
# then refuses to delete it, and the wall went up on the probe while main was
# left open (#105). main goes first, and nothing is pushed before it.
# The hint follows git's words: a GitHub server error is not the token, and
# the fix is to run the door again (#271, a 500 in a release's e2e run).
if ! err="$(git -C "$dir" push -q -u origin main 2>&1)"; then
  token_hint='the token has the repo scope (or Contents: write), and no whitespace came along with a paste'
  server_hint='GitHub failed on its side: run the door again'
  case "$err" in
    *"Internal Server Error"*|*"Bad Gateway"*|*"Service Unavailable"*|*"Gateway Timeout"*|*"HTTP 5"[0-9][0-9]*|*"error: 5"[0-9][0-9]*)
      hint="  not the token: $server_hint" ;;
    *"Authentication failed"*|*"Invalid username or"*|*"Permission to "*" denied"*|*"could not read Username"*|*"HTTP 40"[13]*|*"error: 40"[13]*)
      hint="  check: $token_hint" ;;
    *) hint="$(printf '  possibly: %s\n  possibly: %s' "$token_hint" "$server_hint")" ;;
  esac
  printf 'cannot push to %s:\n%s\n%s\n' "$url" "$err" "$hint" >&2
  exit 1
fi
base_sha="$(git -C "$dir" rev-parse HEAD)"
# Read the default branch back rather than assume the push set it: the ruleset
# below targets ~DEFAULT_BRANCH, so applying it while anything else is default
# leaves main unprotected -- the one thing the door promises.
#
# stdout only. `2>&1` here would fold anything gh writes to stderr into the
# value being compared, and the comparison decides whether a just-created
# repository is deleted; the reason is re-read on the failure path alone.
read_default() { gh api "repos/$repo" --jq .default_branch 2>/dev/null; }
default_branch="$(read_default)" || {
  printf 'could not read the default branch of %s:\n%s\n' "$url" "$(gh api "repos/$repo" 2>&1 >/dev/null)" >&2
  exit 1; }
# Not main: point it at main rather than roll back. main exists -- it was just
# pushed -- so this is one call, and deleting a repository whose only fault is
# which branch HEAD names is worse than the fault. Only a repair that does not
# take rolls back, which is what #105 asks for: the wall goes up on main or the
# repository does not survive.
if [ "$default_branch" != main ]; then
  warn "the default branch of $url was $default_branch, not main; pointing it at main before the wall goes up"
  gh api "repos/$repo" -X PATCH -f default_branch=main >/dev/null 2>&1 || true
  default_branch="$(read_default)" || default_branch="unreadable"
  [ "$default_branch" = main ] ||
    { printf 'the default branch of %s is %s, not main, and could not be changed; the ruleset guards ~DEFAULT_BRANCH, so the wall would go up on the wrong branch\n' "$url" "$default_branch" >&2; exit 1; }
fi

# Labels. The list is `labels.txt` beside this script, shared with
# scripts/floor-check.py so the two cannot drift (#84); the door creates them
# and the checker reports what a repository is missing.
#
# --force: a new repository already carries GitHub's default set, and `wontfix`
# is in both lists. Without it that collision warns on every single run.
# A label that still fails is named and left: labels are a convenience, not a
# wall stone, and rolling a repository back over one would delete a good wall.
grep -vE '^[[:space:]]*(#|$)' "$here/../labels.txt" | while IFS='|' read -r lbl color desc; do
  gh label create "$lbl" --repo "$repo" --color "$color" --description "$desc" --force >/dev/null 2>&1 ||
    warn "could not create the label $lbl; create it by hand:
  gh label create $lbl --repo $repo --color $color"
done

# ── the wall ─────────────────────────────────────────────────────────────
# A public repository has CodeQL and push protection free. A private one has
# them only with GitHub Code Security and GitHub Secret Protection, which Team
# and Enterprise can buy and GitHub Pro cannot (GitHub Docs, read 2026-09-30;
# #320). Read from the new repository rather than tried: enabling either one
# is a purchase under metered billing, and that is the person's to make. So
# `enabled` is the only answer that raises the part; `disabled` leaves it out
# and names the product; anything else (no key, a failed read, a token that
# does not see the block) is not verified, and leaves it out too. A
# code_scanning rule on a repository CodeQL never analyses would block every
# merge, which is why an unread answer is never taken as present. What a
# private repository answers on each plan is not measured yet (#352): a public
# repository's block carries no code_security key at all, so a missing key is
# read as no status, not as a product that is missing.
# The earlier GitHub Advanced Security licence includes code scanning, so its
# status counts beside code_security's. One line: tests/new-project-failpath.sh
# reads the expression out of this file and runs it on GitHub's shapes.
sec_jq='.security_and_analysis // {} | [([.code_security.status, .advanced_security.status] | if index("enabled") then "enabled" elif index("disabled") then "disabled" else "unread" end), (.secret_scanning.status // "unread")] | join(" ")'
scan=on; push_protection=on; gaps=""
if [ "$private" = 1 ]; then
  sec="$(gh api "repos/$repo" --jq "$sec_jq" 2>/dev/null)" || sec=""
  read -r code_security secret_protection _ <<<"$sec" || true
  # `disabled` is a product that is off, which is not a product that cannot be
  # had: where the owner has the licence, a person can turn it on. Said with
  # its cost, since the door does not make that choice for them. The menu is
  # GitHub.com's name ("Security and quality" in the sidebar, then "Advanced
  # Security"; GitHub Docs, "Managing security and analysis settings for your
  # repository", read 2026-10-02); "Code security" is GitHub Enterprise Server's.
  turn_on="On Team or Enterprise it can be turned on in the repository's Settings → Advanced Security, and may be billed."
  in_place_scan="In its place: ci / lint's security rules."
  in_place_push="In its place: ci / secrets, which finds a secret after the push, when it has to be revoked."
  # Dependency review needs Code Security on a private repository too: GitHub
  # refuses it there, and `ci / deps` reports that as not checked (#395).
  in_place_deps="In its place: Dependabot alerts, after the merge."
  case "${code_security:-}" in
    enabled)  ;;
    disabled) scan=off;    gaps="${gaps}Not raised: code scanning. GitHub Code Security is not enabled on $repo (a paid product for Team and Enterprise), so CodeQL is not set up and the ruleset has no code_scanning rule. $turn_on $in_place_scan"$'\n'
              gaps="${gaps}Not raised: dependency review. Without GitHub Code Security, GitHub refuses it on a private repository, so ci / deps reports each pull request's dependencies as not checked. $turn_on $in_place_deps"$'\n' ;;
    *)        scan=unread; gaps="${gaps}Not verified: code scanning. GitHub gave no status for GitHub Code Security on $repo, so CodeQL is not set up and the code_scanning rule is left out. $in_place_scan"$'\n'
              gaps="${gaps}Not verified: dependency review. Without GitHub Code Security, GitHub refuses it on a private repository; where it does, ci / deps reports each pull request's dependencies as not checked. $in_place_deps"$'\n' ;;
  esac
  case "${secret_protection:-}" in
    enabled)  ;;
    disabled) push_protection=off;    gaps="${gaps}Not raised: push protection. GitHub Secret Protection is not enabled on $repo (a paid product for Team and Enterprise), so a push that carries a secret is not refused. $turn_on $in_place_push"$'\n' ;;
    *)        push_protection=unread; gaps="${gaps}Not verified: push protection. GitHub gave no status for GitHub Secret Protection on $repo, so push protection was not turned on. $in_place_push"$'\n' ;;
  esac
  [ "$scan" = on ] || ruleset_body="$ruleset_noscan"
fi
if ! err="$(gh api "repos/$repo/rulesets" -X POST --input - <<<"$ruleset_body" 2>&1 >/dev/null)"; then
  printf 'could not apply the ruleset:\n%s\n' "$err" >&2
  # The judge the unread plan was left to (step 4): the likeliest refusal.
  [ "$private" = 0 ] || [ -n "$plan" ] ||
    printf '  the plan of %s was not verified: a ruleset on a private repository needs %s. public instead, with the whole wall: %s\n' "$owner" "$needs" "$public_cmd" >&2
  exit 1
fi
# The second ruleset (#568): updates to the default branch restricted, and
# the repository's admin role exempt from that (the one actor allowed). An
# agent working under an account of its own, with write access, cannot merge;
# the person who administers the repository merges as before. Beside the
# first ruleset, never inside it: a bypass actor reaches every rule of its
# ruleset. A POST, so not retried either; its failure rolls back the same way,
# and so does one that reads back otherwise: a missing exemption would leave
# the person unable to merge, a wider one would not reserve the merge.
if ! merge_id="$(gh api "repos/$repo/rulesets" -X POST --input "$here/../ruleset-merge.json" --jq .id 2>&1)"; then
  printf 'could not apply the merge ruleset (ruleset-merge.json):\n%s\n' "$merge_id" >&2
  exit 1
fi
if ! merge_got="$(ruleset_reads_as "$repo" "$merge_id" "$here/../ruleset-merge.json")"; then
  printf 'the merge ruleset (%s) reads back as %s, not as ruleset-merge.json\n' "$merge_id" "${merge_got:-nothing}" >&2
  exit 1
fi
# The tag ruleset (#772), for the archetypes that release from a `v*` tag:
# a `cli` or `library` publishes to PyPI, a `backend` its image, a `data-ml`
# its model to a GitHub Release. Without it a
# writer can move or delete a released tag, and the release it names changes
# or vanishes. Deletion and every update are blocked, with no bypass; making a
# tag is not, or no release could be cut. Rolled back like the rulesets above.
if [ "$tag_ruleset" = 1 ]; then
  if ! tag_id="$(gh api "repos/$repo/rulesets" -X POST --input "$here/../ruleset-tags.json" --jq .id 2>&1)"; then
    printf 'could not apply the tag ruleset (ruleset-tags.json):\n%s\n' "$tag_id" >&2
    exit 1
  fi
  if ! tag_got="$(ruleset_reads_as "$repo" "$tag_id" "$here/../ruleset-tags.json")"; then
    printf 'the tag ruleset (%s) reads back as %s, not as ruleset-tags.json\n' "$tag_id" "${tag_got:-nothing}" >&2
    exit 1
  fi
fi
# The calls from here to the merge settings set values, so sending one again
# changes nothing. GitHub answers them 502, 503 or 504 now and then (#356):
# on 2026-09-30 the Actions allowlist call answered 502 on three tries in a
# row in e2e, and 7 of 11 calls to it in two probes, with no pattern in which
# ones. Such an answer is tried again, four times, after 5, 10, 20 and 40
# seconds. Any other failure, or one that persists, stops as before and the
# trap deletes the repository; either way the message names the call.
setup_retries=4
setup_call() { # <what> <gh api arguments...>
  local what="$1" err tries=1; shift
  while :; do
    err="$(gh api "$@" 2>&1 >/dev/null)" && return 0
    case "$err" in
      *"HTTP 502"*|*"HTTP 503"*|*"HTTP 504"*)
        if [ "$tries" -le "$setup_retries" ]; then
          printf '  %s: GitHub answered %s; trying again (%d of %d)\n' "$what" "$(grep -oE 'HTTP 50[234]' <<<"$err" | head -1)" "$tries" "$setup_retries" >&2
          sleep $((5 << (tries - 1))); tries=$((tries + 1)); continue
        fi ;;
    esac
    printf 'could not set %s (gh api %s):\n%s\n' "$what" "$*" "$err" >&2
    exit 1
  done
}
[ "$push_protection" != on ] ||
  setup_call "secret scanning and push protection" "repos/$repo" -X PATCH \
    -f 'security_and_analysis[secret_scanning][status]=enabled' \
    -f 'security_and_analysis[secret_scanning_push_protection][status]=enabled'
setup_call "Dependabot alerts" -X PUT "repos/$repo/vulnerability-alerts"
setup_call "Dependabot security updates" -X PUT "repos/$repo/automated-security-fixes"
# Private vulnerability reporting: SECURITY.md sends a reporter to Security →
# Report a vulnerability, which is off until turned on (#747). A private
# repository is not offered it (GET and PUT answered 404 on a personal
# account's private repository, 2026-10-31), and its SECURITY.md names
# another route, so the call is made on a public one only.
[ "$private" = 1 ] ||
  setup_call "private vulnerability reporting" -X PUT "repos/$repo/private-vulnerability-reporting"
# Actions: SHA pins required, and only GitHub-owned actions plus plinth's own
# reusable workflow may run. Without `coolbress/plinth/*` the first CI run dies
# with startup_failure, no check name ever reports, and the repository is locked.
# The release workflow of each archetype calls actions of its own, named here
# one by one (any ref: the pin is the workflow's, required above): without
# them the first `v*` tag ends in startup_failure, with no job (#747).
# tests/release-allowlist.sh checks this list against the template's workflows.
release_actions=()
case "$arch" in
  cli|library) release_actions=('pypa/gh-action-pypi-publish@*') ;;
  backend)     release_actions=('docker/setup-buildx-action@*' 'docker/build-push-action@*') ;;
esac
allow_args=(-f 'patterns_allowed[]=coolbress/plinth/*')
for a in ${release_actions[@]+"${release_actions[@]}"}; do allow_args+=(-f "patterns_allowed[]=$a"); done
setup_call "the Actions permissions" -X PUT "repos/$repo/actions/permissions" -F enabled=true -f allowed_actions=selected -F sha_pinning_required=true
setup_call "the Actions allowlist" -X PUT "repos/$repo/actions/permissions/selected-actions" \
  -F github_owned_allowed=true -F verified_allowed=false "${allow_args[@]}"
# The token each workflow gets when it names no permissions reads only, and
# no workflow can approve a pull request (#772): set, not left to GitHub's
# default, which an owner's or organization's settings can change. Every
# workflow the template renders names its own permissions.
setup_call "the Actions workflow permissions" -X PUT "repos/$repo/actions/permissions/workflow" \
  -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false
# Merge settings agree with the ruleset, or there is no merge button at all.
# The squash commit is the pull request: its title (checked by ci / pr-title)
# and its description, not a list of the branch's commits (#72).
setup_call "the merge settings" "repos/$repo" -X PATCH -F allow_merge_commit=false -F allow_rebase_merge=false -F delete_branch_on_merge=true \
  -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY

# CodeQL: the ruleset requires its results through a code_scanning rule, so
# nothing merges until CodeQL has analysed the pull request, and default setup
# analyses only the languages it was enabled for. Enabled twenty seconds after
# the first push, it reported `languages: ["actions"]`: GitHub's language
# detection had not run yet, so the Python under src/ was never scanned while
# the wall said CodeQL enforced (the U1 project, 2026-09-09, #120
# finding I; the consumer fixed it by hand with the languages spelled out). So
# the detection is waited for, and the list is spelled out: the box is Python
# in every archetype, and its workflows are Actions. Detection that never lists
# Python is a warning, not a stop: the wall stands either way, and the fix is
# the one command below. A private repository without Code Security has no
# CodeQL to enable: this and the waits for it below are passed over (#350).
if [ "$scan" = on ]; then
  deadline=$((SECONDS + first_pr_wait))
  while ! gh api "repos/$repo/languages" --jq 'keys[]' 2>/dev/null | grep -qx Python; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      warn "GitHub has not detected Python in $url after $first_pr_wait s; enabling CodeQL default setup with actions and python anyway"
      break
    fi
    sleep 5
  done
  codeql_fix="gh api -X PATCH repos/$repo/code-scanning/default-setup -f 'languages[]=actions' -f 'languages[]=python'"
  gh api -X PATCH "repos/$repo/code-scanning/default-setup" -f state=configured -f query_suite=default \
    -f 'languages[]=actions' -f 'languages[]=python' >/dev/null ||
    # Refused with the list (only measured after detection): enabled bare, which
    # analyses what GitHub has detected so far, and the fix is named.
    { warn "CodeQL default setup refused the language list; enabling it without one. Once it is configured, run: $codeql_fix"
      gh api -X PATCH "repos/$repo/code-scanning/default-setup" -f state=configured -f query_suite=default >/dev/null; }
  codeql_enabled="$(date -u +%H:%M:%SZ)"
fi

# ── the first pull request ───────────────────────────────────────────────
# One README section, the one the tutorial names. Its workflow must start: a run that
# ends in startup_failure (allowlist, workflow file) reports no check name,
# so the wall would never open. That is a wall failure, and it rolls back.
# CodeQL must pick the pull request up as well: without an analysis the
# code_scanning rule never opens, and a pull request opened before default
# setup has finished configuring is never analysed; its head stays blocked
# until another is pushed. Measured three times: a local e2e test repository
# (2026-09-09, #62; the door had seen the `dynamic/github-code-scanning/codeql`
# workflow listed, the signal used until then, and the pull request opened at
# 05:28:13Z got no analysis), e2e run 34324833382's test repository (2026-09-09, on the
# runner, the same), and the U1 project (2026-09-09, #120: opened
# 08:31:55Z, default setup `configured` at 08:32:21Z, blocked until an empty
# commit pushed after that cleared the rule). The signal here is the one that
# comes after all of those: default setup reports `configured` with its
# `updated_at` set (that happens as its first run on main, the one enabling
# it queues, completes), that run is listed completed, its analyses of main
# are listed by the code-scanning API, and then a minute has passed. Measured
# on three repositories (#117): e2e run 34499093907's test repository (2026-09-10,
# run completed 16:02:54Z, pull request pushed 16:02:56Z: not analysed, merged
# only after the driver's re-push); e2e run 34502351744's test repository
# (2026-09-10, completed 16:32:28Z, pushed 16:36:18Z: analysed 11 s later);
# e2e run 34546889124's test repository (2026-09-11, analyses listed 00:33:15Z and
# 00:33:27Z, run completed 00:33:48Z, updated_at 00:33:49Z, pushed 00:34:54Z:
# analysed 9 s later, merged with no re-push); e2e run 34548699421's test repository
# (2026-09-11, the minute removed on purpose: completed 00:59:36Z, pushed
# 00:59:40Z, not analysed; the door's own re-push below at 01:01:16Z was
# analysed 8 s later). So the run completing is the event, and 2 s or 4 s
# after it is too soon while 66 s is enough; the analyses are
# listed before the run completes and are not a signal on their own. Main's
# commit never carries a `CodeQL` check run, and the dynamic workflow is
# `active` the second it is enabled: neither is a signal. The languages are
# read back on the same call. Missing the signal only costs the wait: the
# re-push below covers that case. The times are printed as each is first
# seen, so a live run is its own record.
# ponytail: the minute is a margin, measured to hold at 66 s and to fail at
# 4 s; the boundary between is not measured.
# A signal is printed when it changes, not on every poll; the first pull request's loop uses this too.
mark() { # <name> <value> [label]: kept in seen_<name> and printed whenever the value changes; null and empty are not values
  local var="seen_$1"
  [ -n "$2" ] && [ "$2" != null ] && [ "${!var}" != "$2" ] && { printf -v "$var" '%s' "$2"; echo "  $(date -u +%H:%M:%SZ) ${3:-$1}: $2"; }
  return 0
}
deadline=$((SECONDS + first_pr_wait)); setup=""; main_run=""
for v in updated run analysis; do printf -v "seen_$v" '%s' ''; done
api_first() { # <path> <jq>: the first line, or nothing on any failure (a 404 body is not a value)
  local out; out="$(gh api "$1" --jq "$2" 2>/dev/null)" || return 0; head -1 <<<"$out"
}
while [ "$scan" = on ]; do
  setup="$(gh api "repos/$repo/code-scanning/default-setup" \
    --jq '"\(.state) \(.languages // [] | join(",") | if . == "" then "-" else . end) \(.updated_at)"' 2>/dev/null || true)"
  main_run="$(gh api -X GET "repos/$repo/actions/runs" -f branch=main -F per_page=20 \
    --jq '.workflow_runs[] | select(.path == "dynamic/github-code-scanning/codeql" and .status == "completed") | .updated_at' 2>/dev/null | head -1 || true)"
  [ "${setup%% *}" = configured ] && mark updated "$(awk '{print $3}' <<<"$setup")"
  mark run "$main_run"
  mark analysis "$(api_first "repos/$repo/code-scanning/analyses?ref=refs/heads/main&per_page=1" '.[] | "\(.created_at) \(.category)"')"
  [ "${setup%% *}" = configured ] && [ -n "$seen_updated" ] && [ -n "$main_run" ] && [ -n "$seen_analysis" ] && break
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "warning: CodeQL default setup has not completed its first analysis of main after $first_pr_wait s (state: ${setup%% *}, first run on main: ${main_run:-none}, analysis of main listed: ${seen_analysis:-none}); pushing the first pull request anyway" >&2
    break
  fi
  sleep 5
done
[ -z "$main_run" ] || sleep 60
if [ "$scan" = on ]; then
  read -r setup_state codeql_langs _ <<<"$setup"
  echo "CodeQL default setup: enabled $codeql_enabled, ${setup_state:-unreadable} with languages [${codeql_langs:-}], first run on main completed ${main_run:-never}, analysis of main listed ${seen_analysis:-never}, first pull request pushed $(date -u +%H:%M:%SZ)"
  [ -n "$codeql_langs" ] && ! grep -qw python <<<"$codeql_langs" &&
    warn "CodeQL default setup analyses [$codeql_langs] and not the Python under src/. fix: $codeql_fix"
fi
branch="docs/first-pr"
git -C "$dir" switch -q -c "$branch"
# What the door used to print only at the end goes into the repository too:
# the terminal that ran the door is not the one the next session reads (#126;
# in #120 the next session spent fourteen minutes rediscovering the first two
# lines, and nothing said what to do with Dependabot's pull request, opened
# sixteen seconds after this one). Three sentences, in the first pull
# request's body and in README.md, where a person reads before the first
# session. The token line is unconditional here: the reader may not be the
# person who ran the door.
# Without CodeQL (a private repository with no Code Security) the sentences
# about it would send the reader after a check that never comes: they are left
# out, and what the wall lacks there is said in their place (#350).
recovery="git commit --allow-empty -m 'ci: trigger code scanning' && git push"
day_recovery=""; day_dependabot=""; day_update="the required checks run"; day_private=""; day_names="the token line"
if [ "$scan" = on ]; then
  day_recovery="- If the merge stays blocked on CodeQL, push once more: \`$recovery\`."$'\n'
  day_dependabot=" CodeQL does not analyse a head Dependabot pushed; \`ci / deps\` and the tests run on it, and \`main\` is analysed after the merge. Its first one usually lands while the door waits for CodeQL, so the door's own pull request is #2."
  day_update="the required checks and CodeQL run"
  day_names="the recovery push, the token line"
fi
private_note="CI runs on the plan's Actions minutes"
[ "$private" = 0 ] || day_private=$'\n'"- This repository is private: $private_note."
[ -z "$gaps" ] || day_private="$day_private"$'\n'"$(printf '%s' "$gaps" | sed 's/^/- /')"
first_day="${day_recovery}- If your everyday gh token is fine-grained with selected repositories, add \`$name\` to it: https://github.com/settings/personal-access-tokens
- Dependabot opens pull requests from the first minute: merge one when every required check is green, or close it.$day_dependabot After \"Update branch\" the merge stays blocked for a minute or two while $day_update on the new head, and a merge tried then is refused with \"the base branch policy prohibits the merge\": wait for the state to read clean rather than adding an approval, which a person's own branch update did not need.$day_private"
printf '\n## First day\n\n%s\n\nMade with [plinth](https://github.com/coolbress/plinth).\n' "$first_day" >> "$dir/README.md"
git -C "$dir" commit -q -am "docs: first pull request through the wall"
git -C "$dir" push -q -u origin "$branch"
head_sha="$(git -C "$dir" rev-parse HEAD)"
# The body follows the shape the new repository actually ends up with, rather
# than one sentence: the door would otherwise honour the convention it just
# installed for every pull request except the one it writes itself. Each field
# says only what is true as it opens, and the door is not a person (#856).
# Where the owner publishes their own template the fields are dropped, because
# theirs is the convention and this is not the place to impose ours.
if [ "$has_pr" = yes ]; then
  # Your template's own fields are not filled in here, and cannot be: the box
  # does not know what your headings ask for. It says so instead of pretending,
  # and this pull request exists to be merged in a minute, not to be a record.
  first_pr_body="Opened by /plinth:new-project to prove the wall: every required check must be green before the merge button enables. It adds a First day section to README.md and nothing else.

Not verified: the checks, which had not run when this was written. That is what this pull request is for. A red check: open its Details and read the last lines of the log. Tutorial: $tutorial

$first_day

This body does not follow $owner/.github's pull-request template, which this repository inherits: the box cannot answer fields it has not read. Rewrite it with \`gh pr edit $repo --body-file -\` if you want the record to match, or merge it as it is."
else
  read_back="the merge ruleset reads back as the file the door posts"
  [ "$tag_ruleset" = 0 ] || read_back="the merge ruleset and the tag ruleset read back as the files the door posts"
  first_pr_body="## What and why

Opened by /plinth:new-project to prove the wall. Every required check must be green before the merge button enables, so merging this is the proof that the wall stands and can be opened. It adds a First day section to README.md and changes nothing else.

## What I checked myself

Not a person's check: this is only what /plinth:new-project read as it opened this pull request.

- The default branch reads back as \`main\`.
- GitHub accepted each ruleset, and $read_back.

## How it was verified

Nothing yet: at the moment this is written the checks have not run on this pull request. That is what this pull request is for. A red check: open its Details and read the last lines of the log. Tutorial: $tutorial

Not verified: this repository's own checks, which had not run on this pull request when this was written.

Review: none (no review had run when this pull request opened)

## First day

$first_day"
fi
first_pr_body="$first_pr_body${assisted_by:+

Assisted-by: $assisted_by}"
pr_url="$(cd "$dir" && gh pr create --repo "$repo" --head "$branch" --title "docs: first pull request through the wall" \
  --body "$first_pr_body")"
# `seen` counts consecutive sightings and resets; `ever_seen` records that the
# run existed at all. Two questions, two variables: "is it stable" wants the
# streak, "did it ever appear" wants the flag, and answering the second with the
# first deletes a repository whose run was listed on the very poll that gave up
# (#108).
# CodeQL missing from the head after a while is answered here, once, with the
# recovery that was printed for the user to type until now: an empty commit
# pushed. A push made after default setup has settled is analysed every time
# it was tried (four recovery pushes, then this one on
# e2e run 34548699421's test repository, 2026-09-11: pushed 01:01:16Z, analysed 8 s
# later, #62 #120 #117); the first push is the one it can miss, and the user
# should not have to know that. Ninety seconds: CodeQL appeared on a head
# within 11 s of its push when it did at all.
# One read of $SECONDS for both: two reads can straddle a tick, which put the
# re-push a second after the deadline and let a short wait end without it (#315).
now=$SECONDS
deadline=$((now + first_pr_wait)); seen=0; ever_seen=0; codeql=0; repush=""; seen_head_codeql=""
[ "$scan" = on ] || codeql=1   # where CodeQL is not set up there is none to wait for
repush_at=$((now + (first_pr_wait < 90 ? first_pr_wait : 90))); repushed=0
while :; do
  runs="$(gh api -X GET "repos/$repo/actions/runs" -f "branch=$branch" -F per_page=20 \
    --jq '.workflow_runs[] | "\(.path) \(.status) \(.conclusion)"' 2>/dev/null || true)"
  if grep -q ' startup_failure$' <<<"$runs"; then
    { echo "the first pull request's workflow failed at startup (no check name will ever report):"
      sed 's/^/  /' <<<"$runs"; echo "  usual causes: the Actions allowlist, or an error in the workflow file"; } >&2
    exit 1
  fi
  # Accept once the run is past startup (queued for a runner, running, or done
  # without startup_failure), seen on two polls in a row.
  if grep -qE "^$template_ci (queued|in_progress|completed) " <<<"$runs"; then seen=$((seen + 1)); ever_seen=1; else seen=0; fi
  # CodeQL's runs do not list under the branch; its check runs on the head do.
  if [ "$codeql" = 0 ]; then
    names="$(gh api "repos/$repo/commits/$head_sha/check-runs" --jq '.check_runs[].name' 2>/dev/null || true)"
    mark head_codeql "$(grep -E '^(CodeQL|Analyze \()' <<<"$names" | tr '\n' ' ')" "CodeQL on the pull request head"
    [ -n "$seen_head_codeql" ] && codeql=1
  fi
  [ "$seen" -ge 2 ] && [ "$codeql" = 1 ] && break
  if [ "$codeql" = 0 ] && [ "$repushed" = 0 ] && [ "$SECONDS" -ge "$repush_at" ]; then
    echo "  $(date -u +%H:%M:%SZ) CodeQL has not picked up the first pull request; pushing an empty commit once"
    git -C "$dir" commit -q --allow-empty -m 'ci: trigger code scanning' && git -C "$dir" push -q
    head_sha="$(git -C "$dir" rev-parse HEAD)"; repushed=1
    sleep 5; continue   # the new head is read at least once before the deadline can end the wait
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    # No CI run at all is a misconfiguration (allowlist, workflow file): a wall
    # failure. A run that appeared but was never seen twice running is not --
    # it exists, so its checks will report, and deleting the repository over a
    # streak that did not close is the wrong direction to be wrong in.
    [ "$ever_seen" = 1 ] || { echo "no run of $template_ci appeared within $first_pr_wait s for $branch; its checks would never report" >&2; exit 1; }
    [ "$seen" -ge 2 ] || echo "warning: a run of $template_ci appeared but was not listed on two polls in a row within $first_pr_wait s; the wall stands and its checks will report" >&2
    # No CodeQL run is timing on GitHub's side: the wall stands, and the next
    # push is analysed within a minute. Say so instead of deleting the repository.
    # Guarded on `codeql`, not implied by reaching here: a short streak now
    # arrives at this line too, and CodeQL may well have been found already.
    if [ "$codeql" = 0 ]; then
      echo "warning: CodeQL has not picked up the first pull request within $first_pr_wait s, $([ "$repushed" = 1 ] && echo "one empty commit pushed" || echo "no re-push yet") (check runs on its head: $(tr '\n' ' ' <<<"$names")); the merge stays blocked until it does" >&2
      repush="    if it stays blocked, push once more: cd $dir && $recovery"
    fi
    break
  fi
  sleep 5
done

created=0; trap - EXIT
# The baseline's push started CI before there was a wall to check, so its
# ci / floor-check failed ("no rules govern main", labels missing), and that
# red X stayed on main's first commit, the first thing the repository's page
# shows (#401, measured 2026-10-05). The wall stands now: the failed jobs are
# run again, so the commit's latest status is the wall as it is. After the
# rollback is off, because the repository is already right: a run not found, a
# re-run refused or not green costs a line in the summary, never the repository.
# One wait budget for the run to finish, and one for the re-run; each start is
# printed, as the waits above are. Only a run that ended `failure` is re-run:
# that is the floor-check before the wall. Any other end is named, not re-run.
# A green end is named too: every summary says how the baseline ended (#428).
baseline_run() { # sets b_row to "<id> <status> <conclusion> <attempt> <page>" of the baseline's CI run (empty if not listed), b_err to gh's words on a failed read
  b_err=""
  b_row="$(gh api -X GET "repos/$repo/actions/runs" -f branch=main -f event=push -f "head_sha=$base_sha" -F per_page=20 \
    --jq "first(.workflow_runs[] | select(.path == \"$template_ci\")) | \"\(.id) \(.status) \(.conclusion) \(.run_attempt) \(.html_url)\"" 2>&1)" \
    || { b_err="$(tr '\n' ' ' <<<"$b_row" | sed 's/ *$//')"; b_row=""; }
  return 0
}
wait_baseline() { # <attempt>: until that attempt or a later one is completed (0) or the wait ends (1); b_* hold the last answer
  local end=$((SECONDS + first_pr_wait))
  while :; do
    baseline_run
    b_id=""; b_status=""; b_conclusion=""; b_attempt=0; b_url=""
    [ -z "$b_row" ] || read -r b_id b_status b_conclusion b_attempt b_url <<<"$b_row"
    [ "$b_status" = completed ] && [ "$b_attempt" -ge "$1" ] 2>/dev/null && return 0
    [ "$SECONDS" -ge "$end" ] && return 1
    sleep 5
  done
}
baseline_line=""; failed_before="its CI run failed before the wall was up"
echo "  $(date -u +%H:%M:%SZ) main's first CI run: waiting for it to finish (up to $first_pr_wait s)"
if ! wait_baseline 1; then
  if [ -n "$b_id" ]; then
    baseline_line="its CI run was still $b_status after $first_pr_wait s, so nothing was re-run; if it ends red, re-run its failed jobs: gh run rerun $b_id --failed --repo $repo   $b_url"
  elif [ -n "$b_err" ]; then
    baseline_line="its CI run could not be read ($b_err), so nothing was re-run; if it shows a red check, re-run its failed jobs: gh run list --repo $repo --branch main"
  else
    baseline_line="its CI run ($template_ci) was not found within $first_pr_wait s, so nothing was re-run; if it shows a red check, re-run its failed jobs: gh run list --repo $repo --branch main"
  fi
else
  case "$b_conclusion" in
    success|skipped|neutral) baseline_line="its CI run ended $b_conclusion, so nothing was re-run: $b_url" ;;
    failure)
      run_id="$b_id"; run_url="$b_url"
      echo "  $(date -u +%H:%M:%SZ) main's first CI run failed before the wall was up; re-running its failed jobs (up to $first_pr_wait s): $run_url"
      if ! err="$(gh api -X POST "repos/$repo/actions/runs/$run_id/rerun-failed-jobs" 2>&1 >/dev/null)"; then
        baseline_line="$failed_before, and its failed jobs could not be re-run ($(tr '\n' ' ' <<<"$err" | sed 's/ *$//')); re-run them: gh run rerun $run_id --failed --repo $repo   $run_url"
      elif ! wait_baseline 2; then
        if [ "$b_attempt" -ge 2 ] 2>/dev/null; then
          baseline_line="$failed_before; the re-run of its failed jobs was still $b_status after $first_pr_wait s: $run_url"
        else
          baseline_line="$failed_before; the re-run of its failed jobs was asked for and not listed within $first_pr_wait s: $run_url"
        fi
      elif [ "$b_conclusion" != success ]; then
        baseline_line="$failed_before, and the re-run of its failed jobs ended $b_conclusion: $run_url"
      else
        baseline_line="$failed_before; its failed jobs were re-run and passed: $run_url"
      fi ;;
    *) baseline_line="its CI run ended $b_conclusion, not a failed check, so nothing was re-run: $b_url" ;;
  esac
fi
# The wall holds only against a credential without administration: with it, an
# agent can edit or delete the ruleset (#300). Asked of the new repository once
# setup is done, and after the rollback is off, so an unreadable answer costs a
# line, not the repository. Through with-admin-token.sh the typed token ran the
# setup and goes with this process; the agent inherits gh's own login, so that
# is the one asked.
# How the reach is read, and why not from `permissions.admin` alone, is in
# scripts/lib/admin-reach.sh, which /plinth:guide reads too (#922).
guide="https://github.com/coolbress/plinth/blob/main/docs/how-to/give-the-agent-a-token.md"
if [ "${PLINTH_TOKEN_SOURCE:-}" = prompt ]; then
  who="gh's own login (not the token typed for this run)"
  as_agent() { env -u GH_TOKEN -u GITHUB_TOKEN gh "$@"; }
  agent_headers="$(as_agent api -i user 2>/dev/null | tr -d '\r' | sed '/^$/,$d')" || agent_headers=""
else
  who="the gh credential this ran with"
  as_agent() { gh "$@"; }
  agent_headers="$headers"
fi
# shellcheck source=scripts/lib/admin-reach.sh
. "$here/lib/admin-reach.sh"
reach="$(admin_reach as_agent "$repo" "$kind" "$agent_headers")"
case "$reach" in
  admin) admin_line="  administration: $who has it on $repo, so an agent using it can edit or delete the ruleset. After the first merge, give the agent a token without it: $guide" ;;
  none)  admin_line="  administration: $who has none on $repo, so an agent using it cannot edit the ruleset" ;;
  read)  admin_line="  administration: not verified for $who: it reads Administration on $repo, and whether it can also write it (edit the ruleset) cannot be read. The agent's token should have Administration at No access: $guide" ;;
  *)     admin_line="  administration: not verified for $who (its reach on $repo could not be read). The agent's token should have Administration at No access: $guide" ;;
esac
# A private repository: said once, then each part of the public wall it does
# not carry, with the reason and what stands in its place.
# A place plinth lists and does not build: said in the closing lines (#677).
place_line=""
# A dashboard (#1069): on this computer, nothing goes online; on Render, the
# page has no login, which the person was told before choosing it.
case "$arch:${place:-render}" in
  dashboard:local) place_line="  where it runs: this computer only; README.md under \"Run it on your computer\" has the command, and nothing is put online" ;;
  dashboard:render) place_line="  where it runs: Render, about US\$7 a month once set up as README.md under \"Where it runs\" says; the page has no login, so anyone with its address can read it" ;;
  backend:*) [ "$worker" != 1 ] || place_line="  where it runs: a Render background worker, about US\$7 a month once set up as README.md under \"Runs as a Render background worker\" says, and only while that worker runs. Connect a platform's client first (docs/how-to/), then create the Blueprint; the bot token goes into Render, never into this chat or a commit" ;;
  cli:*) [ "$sched" != 1 ] || place_line="  where it runs: on GitHub every day at 06:17 UTC and by hand (Actions > Scheduled run > Run workflow), even while this computer is off; each run's results are a download under Artifacts on its page, kept 90 days by default. README.md under \"Runs on a schedule\" says what GitHub does not promise" ;;
  *:render) ;;
  *) place_line="  where it runs: $place_name. plinth did not deploy the app there and has not checked that place; the steps, and what they leave to you, are in README.md under \"Where it runs\"" ;;
esac
# The key is never asked here: where it comes from and where it goes (#1071).
# A Render worker reads it from Render's Environment (#1072).
key_place=.env; [ "$worker" != 1 ] || key_place="Render's Environment for the worker (.env to try it here)"
[ "$claude" != 1 ] || place_line="${place_line:+$place_line
}  calls Claude: before the first real call, make the API key in a workspace of its own and set its spend limit and the organization's (README.md under \"Calls Claude\"); put it in $key_place, never in this chat or a commit. The tests need no key"
private_lines=""
[ "$private" = 0 ] || private_lines="  private: $private_note"$'\n'
[ -z "$gaps" ] || private_lines="$private_lines$(printf '%s' "$gaps" | sed -e 's/^Not raised/  not raised/' -e 's/^Not verified/  not verified/')"$'\n'
cat <<EOF
done: $url ($visibility, $spdx, $arch, $template_repo@$template_ref)
${private_lines}${place_line:+$place_line
}  local: $dir
  first pull request: $pr_url
    wait for every check to turn green, then merge (squash). A red check: open its Details and read the last lines of the log. Tutorial: $tutorial
${repush:+$repush
}${baseline_line:+  first commit on main: $baseline_line
}  $day_names and what to do with Dependabot's pull requests are in the pull request's body and in README.md under "First day"
$admin_line
  next: cd $dir && claude, then type /plinth:guide for the command after this merge, and /plinth:guide map for the whole way on one screen
EOF
[ "${PLINTH_TOKEN_SOURCE:-}" != prompt ] || \
  echo "  if your everyday gh token is fine-grained with selected repositories, add $name to it: https://github.com/settings/personal-access-tokens"
# What the new project starts with off, one line each, from the one list
# (docs/reference/off-by-default.md, #763), minus what the rendered project
# already has. The repository is made by now, so a list that cannot be read
# is named, not a failure.
# A step the person has to take right away (`now:`, the reviewer chosen at
# creation turned on for this repository, #765) comes first, on its own.
if off="$("$here/off-by-default.sh" --new "$arch" "$dir" 2>&1)"; then
  if grep -q '^now: ' <<<"$off"; then
    echo "  to do now:"
    sed -n 's/^now: /    /p' <<<"$off"
  fi
  if grep -q '^off: ' <<<"$off"; then
    echo "  starts off; each one when you need it:"
    sed -n 's/^off: /    /p' <<<"$off"
  fi
else
  echo "  starts off: not read ($(head -1 <<<"$off")); the list is docs/reference/off-by-default.md"
fi

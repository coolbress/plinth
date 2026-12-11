# shellcheck shell=bash
# The one git of the scripts that write an adoption's branch (adopt-apply.sh, adopt-merge-apply.sh),
# sourced. g() runs no program the repository could name: no system config, and no hook, fsmonitor,
# filter (every driver any config names is emptied, as adopt-preview.sh's gitq does, #1278), pager,
# editor, signer, replace object, or automatic gc or maintenance (#1403 review rounds 3 to 5 and 10).
# Reading the config to empty the filters runs no program. The caller sets $root and say().
# shellcheck disable=SC2154 # $root is the caller's
g() {
  local args=() f
  while IFS= read -r f; do
    [ -n "$f" ] && args+=(-c "filter.$f.clean=" -c "filter.$f.smudge=" -c "filter.$f.process=" -c "filter.$f.required=false")
  done < <(GIT_CONFIG_NOSYSTEM=1 git -C "$root" config --name-only --get-regexp '^filter\.' 2>/dev/null | sed -E 's/^filter\.(.*)\.[^.]+$/\1/' | sort -u)
  GIT_CONFIG_NOSYSTEM=1 GIT_NO_LAZY_FETCH=1 GIT_NO_REPLACE_OBJECTS=1 GIT_PAGER=cat GIT_EDITOR=: GIT_SEQUENCE_EDITOR=: GIT_TERMINAL_PROMPT=0 \
    git -C "$root" -c core.fsmonitor=false -c core.hooksPath=/dev/null -c core.pager=cat -c core.editor=: \
    -c commit.gpgSign=false -c tag.gpgSign=false -c gc.auto=0 -c maintenance.auto=false ${args[@]+"${args[@]}"} "$@"
}

# The repository's own config is read as a list of keys allowed, not of keys refused (#1403
# review rounds 1, 3, 4, 5 and 10 were each one more key that changed the git it runs). Any
# local key outside the list, and any replace ref, stops it before writing, named. The list is
# what `git init` and `git clone` write and the identity: none of it names a program these
# scripts' git calls run (no fetch or push is run here; remote.* is read by those alone).
# Returns 1, having said why, when the checkout is not one to write in.
adopt_git_checked() { # <script name>
  local keys named=() k replaced
  keys="$(g config --local --name-only --list)" || { say "the checkout's config could not be read; nothing written"; return 1; }
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    case "$(tr '[:upper:]' '[:lower:]' <<<"$k")" in
      core.repositoryformatversion|core.filemode|core.bare|core.logallrefupdates|core.ignorecase|core.precomposeunicode) ;;
      remote.*|branch.*|user.*) ;;
      *) named+=("$k") ;;
    esac
  done <<<"$keys"
  [ "${#named[@]}" = 0 ] || { say "the checkout's config has keys outside the few $1 knows are harmless (${named[*]}): set them aside, or apply by hand; nothing written"; return 1; }
  replaced="$(g for-each-ref --format='%(refname)' refs/replace/)" || { say "the checkout's refs could not be read; nothing written"; return 1; }
  [ -z "$replaced" ] || { say "the checkout has replace refs ($(tr '\n' ' ' <<<"$replaced" | sed 's/ $//')): they change what git reads; set them aside, or apply by hand; nothing written"; return 1; }
}

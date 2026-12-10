"""floor-check: This machine: Claude Code's settings, plugins and credentials.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import ipaddress
import json
import os
import posixpath
import re
import shlex
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

from . import core, experimental, registry, render, web

# ── this machine ──────────────────────────────────────────────────────────


def check_sandbox() -> None:
    """The sandbox is a setting of the machine, not of the repository, so CI
    never asks for it; the skill does. Only `sandbox.enabled: true` is a
    signal: `/sandbox` on Claude Code 2.1.278 writes that key nowhere read
    here (#222), so its absence says nothing about on or off and is not
    verified rather than a WARN. What the lines under it say was measured on
    macOS only; they say so."""
    conf = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
    on = None
    read_ = []
    for name in ("settings.json", "settings.local.json"):
        try:
            d = json.loads(render.read(conf / name))
            if d.get("sandbox", {}).get("enabled") is True:
                on = on or conf / name
            read_.append((conf / name, d))
        except (OSError, ValueError, AttributeError):
            pass
    # A fact either way, never a PASS: on is not "good" here, since on macOS it
    # stops gh and the door, so the measured lines follow both.
    if on:
        registry.emit("FC-G01", "info", "on", {"path": on})
    else:
        registry.emit("FC-G01", "unknown", "unset", {"conf": conf}, reason=registry.HERE)
    for key in ("off", "gh", "uvx", "other"):
        registry.emit("FC-G01", "info", key)
    if on:   # the user's settings: Claude Code reads a settings.local.json there only for a session in that folder
        sandbox_details([(p, d) for p, d in read_ if p.name == "settings.json"])


KEY_DIRS = ("~/.ssh", "~/.aws", "~/.config/gcloud", "~/.azure")


def sandbox_details(files: list[tuple[Path, dict]]) -> None:
    """#1107, only when sandbox.enabled true was read: whether
    sandbox.allowUnsandboxedCommands is false (and whether sandbox.excludedCommands
    names commands that run outside it anyway), and whether reading the folders
    where SSH and cloud keys are kept is denied inside the sandbox, in the
    user's settings.json. Paths are read from their text alone, as Claude
    Code's sandboxing page, its settings reference (Sandbox path prefixes)
    and sandbox-runtime document them: `~/` is home, `/` and `//` are
    absolute, `./` or no prefix is under the settings' own folder (~/.claude
    for user settings); a Read(...) deny rule takes `~/`, an absolute `//`
    and a single `/` under the settings' folder, and one relative to the
    project is not counted. Of an allow and a deny that overlap, the
    narrower path applies, and the same path in both is re-opened. A
    wildcard (`*`, `?`, `[`) deny is not counted; a path holding a wildcard
    or a `$` is judged by its literal part before that character; a path
    the filesystem resolves elsewhere than its text (a symbolic link on the
    way) and a name in other letter case leave the folder not verified.
    Nothing under a path is listed: a link inside an allowed folder
    re-opens nothing the deny names (sandbox-runtime). sandbox.filesystem.disabled true turns every denial off, and
    sandbox.failIfUnavailable not true lets commands run unsandboxed when the
    sandbox cannot start: both said. INFO lines, never a WARN: managed, project and --settings settings
    are not read here."""
    sealed = next((p for p, d in files if isinstance(d.get("sandbox"), dict)
                   and d["sandbox"].get("allowUnsandboxedCommands") is False), None)
    if sealed:
        registry.emit("FC-G01", "info", "sealed", {"path": sealed})
    else:
        registry.emit("FC-G01", "info", "escape")
    # Claude Code's settings reference: with allowUnsandboxedCommands false, a command still runs
    # outside the sandbox when it matches an excludedCommands entry.
    for p, d in files:
        sb = d.get("sandbox")
        ex = sb.get("excludedCommands") if isinstance(sb, dict) else None
        if isinstance(ex, list) and any(isinstance(c, str) and c.strip() for c in ex):
            registry.emit("FC-G01", "info", "excluded", {"path": p})
    home = str(Path.home())
    # #1107's last criterion (the third review finding on #1441), as the sandbox's documentation
    # reads (the docstring above): no folder is listed and nothing is asked of the sandbox.
    special = re.compile(r"[*?\[$]")   # sandbox-runtime's wildcards; `$` is not expanded; braces are plain

    def sp(x: str) -> list[str]:   # an absolute path's segments; normpath keeps a leading //
        x = "/" + x.lstrip("/")
        return x.rstrip("/").split("/") if x != "/" else [""]

    def place(p: object, rule: bool, base: Path) -> tuple[bool, str] | None:
        """(True, the absolute path) for a path with no wildcard or `$`; (False, the literal
        folder before the first one, "" when that cannot be told) for a pattern; None for a
        Read(...) rule relative to the project, which is not counted."""
        if not isinstance(p, str):
            return None
        try:
            p.encode("utf-8")
        except UnicodeEncodeError:   # a lone surrogate: os calls refuse it, as they refuse a NUL
            return (False, "")
        if "\0" in p or p != p.strip():   # whitespace around it: trimmed or not, the text does not say
            return (False, "")
        m = special.search(p)
        if m and (m.start() == 0 or ".." in p[m.start():].split("/")):
            return (False, "")   # a leading `$`, or `..` after the wildcard: anywhere
        if p == "~" or p.startswith("~/"):
            p = home + p[1:]
        elif p.startswith("//"):
            p = p[1:]
        elif p.startswith("/"):
            if rule:
                p = str(base) + p   # a single / in a Read(...) rule is under the settings' own folder
        elif rule:
            return None
        else:
            p = str(base) + "/" + p   # `./` or no prefix: under the settings' own folder
        p = p.rstrip("/") or "/"
        if p.endswith("/**"):   # a trailing /** covers the same folder (the settings reference)
            p = p[:-3] or "/"
        m = special.search(p)
        if m is None:
            return (True, p)
        return (False, p[:m.start()].rsplit("/", 1)[0] or "/")

    rh = os.path.realpath(home)

    def onfs(p: str) -> list[str]:
        """Where the filesystem resolves `p`, with the real home spelled as $HOME is."""
        r = os.path.realpath(p)
        if rh != "/" and (r == rh or r.startswith(rh + "/")):
            r = home + r[len(rh):]
        return sp(r)

    def rel(a: list[str], k: list[str]) -> str:
        if a == k:
            return "equal"
        if a[:len(k)] == k:
            return "inside"
        return "above" if k[:len(a)] == a else ""

    def ways(p: str, k: str) -> set[str]:
        """How `p` stands to the key folder `k`: by its text, by the filesystem, and with letter
        case ignored. One value when all three agree."""
        a, kk = sp(posixpath.normpath(p)), sp(k)
        return {rel(a, kk), rel(onfs(p), onfs(k)),
                rel([x.casefold() for x in a], [x.casefold() for x in kk])}

    def strs(v: object) -> list:
        return v if isinstance(v, list) else []

    allows: list[tuple[bool, str]] = []
    denies: list[tuple[bool, str]] = []
    for p, d in files:
        sb, perms = d.get("sandbox"), d.get("permissions")
        fs = sb.get("filesystem") if isinstance(sb, dict) else None
        fs = fs if isinstance(fs, dict) else {}
        deny = perms.get("deny") if isinstance(perms, dict) else None
        denies += [x for x in (place(q, False, p.parent) for q in strs(fs.get("denyRead"))) if x]
        denies += [x for x in (place(r[5:-1], True, p.parent) for r in strs(deny)
                               if isinstance(r, str) and r.startswith("Read(") and r.endswith(")")) if x]
        allows += [x for x in (place(q, False, p.parent) for q in strs(fs.get("allowRead"))) if x]
    fs_off = next((p for p, d in files if isinstance(d.get("sandbox"), dict)
                   and isinstance(d["sandbox"].get("filesystem"), dict)
                   and d["sandbox"]["filesystem"].get("disabled") is True), None)
    hard = next((p for p, d in files if isinstance(d.get("sandbox"), dict)
                 and d["sandbox"].get("failIfUnavailable") is True), None)
    if hard:
        registry.emit("FC-G01", "info", "hard", {"path": hard})
    else:
        registry.emit("FC-G01", "info", "fallback")
    if fs_off:
        registry.emit("FC-G01", "info", "fs_off", {"path": fs_off})
        return

    states: list[str] = []
    for key in KEY_DIRS:
        k = home + key[1:]
        narrowest = None   # the length of the narrowest exact deny over k
        maybe_denied = maybe_open = opened = False
        for placed, a in denies:
            w = ways(a, k) if a else {"above"}   # a pattern's literal part, or anywhere
            if placed and len(w) == 1 and w <= {"equal", "above"}:
                narrowest = max(narrowest or 0, len(sp(posixpath.normpath(a))))
            elif w & {"equal", "above"}:   # a wildcard deny, or one the text and the filesystem disagree on
                maybe_denied = True
        for placed, a in allows:
            if not placed:   # judged by its literal part: in, on or above the key folder
                maybe_open |= not a or bool(ways(a, k) & {"equal", "above", "inside"})
                continue
            w, n = ways(a, k), len(sp(posixpath.normpath(a)))
            reopens = {"inside"} | ({"equal", "above"} if narrowest is not None and n >= narrowest else set())
            if len(w) == 1 and w <= reopens:
                opened = True
            elif w & reopens:
                maybe_open = True
        if opened or not (narrowest is not None or maybe_denied):
            states.append("open")
        elif narrowest is not None and not maybe_open:
            states.append("denied")
        else:
            states.append("unsure")
    registry.emit("FC-G01", "info", "keys" if "open" in states else "keys_unsure" if "unsure" in states else "keys_ok")


SHA = re.compile(r"[0-9a-f]{40}")


def check_plugins() -> None:
    """Each plugin installed from the plinth marketplace against the commit
    its entry pins (#743). `claude plugin update plinth@plinth` and
    `claude plugin install plinth@plinth` leave a dependency at its old commit
    while reading the entry's new skill list, so a skill the old commit keeps
    elsewhere reports "Path not found" until the dependency is updated by name
    (measured for #714). Read from Claude Code's own files under the config
    directory: installed_plugins.json (version 2) for what is installed and
    known_marketplaces.json for where the marketplace's copy is, whose
    marketplace.json holds the pins `claude plugin update <name>@plinth` moves
    to. A behind plugin is a WARN with that command; this never runs it.
    Anything not read or not comparable is a SKIP, never "at its pin": a
    plugin from another marketplace, an entry or install without a full
    commit, a file in a shape not known here. plinth itself has no pinned
    commit (its entry is the marketplace), so its installed version is
    compared with the marketplace copy's plugin.json."""
    conf = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
    plugins_dir = conf / "plugins"
    try:
        installed = json.loads(render.read(plugins_dir / "installed_plugins.json"))
    except (OSError, ValueError) as e:
        registry.emit("FC-G02", "unknown", "unread", {"path": plugins_dir / "installed_plugins.json", "err": type(e).__name__},
             reason="the installed plugins not read")
        return
    if not isinstance(installed, dict) or installed.get("version") != 2 or not isinstance(installed.get("plugins"), dict):
        registry.emit("FC-G02", "unknown", "shape", {"path": plugins_dir / "installed_plugins.json"},
             reason="the installed plugins not in a shape read here")
        return
    try:
        loc = Path(json.loads(render.read(plugins_dir / "known_marketplaces.json"))["plinth"]["installLocation"])
        market = json.loads(render.read(loc / ".claude-plugin" / "marketplace.json"))
        if market.get("name") != "plinth":
            raise ValueError("not the plinth marketplace")
        entries = {e["name"]: e for e in market["plugins"]}
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        registry.emit("FC-G02", "unknown", "market", {"path": plugins_dir / "known_marketplaces.json", "err": type(e).__name__},
             reason="the marketplace's pins not read")
        return

    # The Retired entries table of the marketplace copy's
    # docs/reference/dependency-entries.md (#1229), for the release a removed
    # entry left in and what replaced it. Best effort: unread, the WARN names
    # neither.
    retired: dict[str, tuple[str, str]] = {}
    try:
        for line in render.read(loc / "docs" / "reference" / "dependency-entries.md").splitlines():
            m = re.match(r"^\| `([^`]+)` \| entry removed \| (v[0-9.]+) \| ([^|]*?) \|", line)
            if m:
                rep = re.fullmatch(r"`([^`]+)`", m.group(3).strip())
                retired[m.group(1)] = (m.group(2), rep.group(1) if rep else "")
    except OSError:
        pass

    def pinned(name: str) -> tuple[str | None, str]:
        """What the entry pins and how an install is compared with it: a full
        commit, or plinth's version; (None, why) when it pins neither."""
        e = entries.get(name)
        if not isinstance(e, dict):
            return None, "the plinth marketplace has no entry for it"
        if e.get("source") == "./":
            try:
                v = json.loads(render.read(loc / ".claude-plugin" / "plugin.json")).get("version")
            except (OSError, ValueError, AttributeError):
                v = None
            return (v, "version") if isinstance(v, str) and v else (None, "the marketplace copy's plugin.json version not read")
        sha = e.get("source", {}).get("sha") if isinstance(e.get("source"), dict) else None
        return (sha, "commit") if isinstance(sha, str) and SHA.fullmatch(sha) else (None, "its entry pins no full commit")

    current: list[str] = []
    other: list[str] = []
    for pid, installs in sorted(installed["plugins"].items()):
        name, _, mkt = pid.rpartition("@")
        if mkt != "plinth" or not name:
            other.append(pid)
            continue
        if name not in entries and isinstance(installs, list) and installs:
            # An entry the marketplace no longer lists (#1229): Claude Code
            # keeps the install and reports it "not found in marketplace";
            # with forceRemoveDeletedPlugins it uninstalls it at the next
            # session start, and this names the command for one not yet.
            left, replaced = retired.get(name, ("", ""))
            for rec in installs:
                rec = rec if isinstance(rec, dict) else {}
                where = rec.get("scope") or "unknown scope"
                if rec.get("projectPath"):
                    where += f" in {rec['projectPath']}"
                scope = rec.get("scope")
                fix = f"claude plugin uninstall {pid}" + (f" --scope {scope}" if scope in ("user", "project", "local") else "")
                if scope in ("project", "local"):
                    path = rec.get("projectPath")
                    fix = f"cd {shlex.quote(path)} && {fix}" if isinstance(path, str) and path else \
                        f"{fix}, run from the project folder it was installed for"
                key = "replaced" if left and replaced else "retired" if left else "gone"
                registry.emit("FC-G12", "warn", key, {"pid": pid, "where": where, "left": left, "replaced": replaced, "fix": fix})
            continue
        want, how = pinned(name)
        if not isinstance(installs, list) or not installs:
            registry.emit("FC-G02", "unknown", "norecord", {"pid": pid}, reason="no install record")
            continue
        for rec in installs:
            rec = rec if isinstance(rec, dict) else {}
            where = rec.get("scope") or "unknown scope"
            if rec.get("projectPath"):
                where += f" in {rec['projectPath']}"
            have = rec.get("gitCommitSha") if how == "commit" else rec.get("version")
            if want is None:
                registry.emit("FC-G02", "unknown", "nopin", {"pid": pid, "where": where, "how": how},
                     reason="the entry pins nothing comparable")
            elif not isinstance(have, str) or (how == "commit" and not SHA.fullmatch(have)):
                registry.emit("FC-G02", "unknown", "noinstall", {"pid": pid, "where": where, "how": how},
                     reason="the install records nothing comparable")
            elif have != want:
                shown = (lambda s: s[:12]) if how == "commit" else (lambda s: s)
                # The install's own scope, always named: without --scope,
                # `update` took user before Claude Code 2.1.281 and the most
                # specific scope of the current folder after it (third-party
                # review on #744). A project or local one runs from its folder.
                fix = f"claude plugin update {pid}"
                scope = rec.get("scope")
                if scope == "user":
                    fix += " --scope user"
                elif scope in ("project", "local"):
                    fix += f" --scope {scope}"
                    path = rec.get("projectPath")
                    fix = f"cd {shlex.quote(path)} && {fix}" if isinstance(path, str) and path else \
                        f"{fix}, run from the project folder it was installed for"
                registry.emit("FC-G02", "warn", "bad", {"pid": pid, "where": where, "how": how, "have": shown(have),
                                               "want": shown(want), "fix": fix})
            else:
                current.append(f"{pid} ({where})")
    if current:
        registry.emit("FC-G02", "info", "current", {"names": ", ".join(current)})
    if other:
        # Outside what this item compares, not a read that failed (#1002).
        registry.emit("FC-G02", "info", "other", {"names": ", ".join(other)})


# gh's own git helper, whatever path it was installed under, and nothing else:
# a `!` helper that also calls gh may answer with its own token first. A path
# with a space comes single-quoted from `gh auth setup-git` (gh 2.101.0).
# Without `!`, git runs `git credential-gh ...`, another program; an absolute
# path without `!` does run gh, but is reported as another helper all the same.
# An unquoted path takes no shell character: `!/x;/usr/bin/gh ...` runs /x first.
# Only spaces and tabs separate the words: a newline starts another command.
GH_HELPER = re.compile(r"!('[^']*/gh(\.exe)?'|([\w./~+@%:,-]*/)?gh(\.exe)?)[ \t]+auth[ \t]+git-credential")


# glab's credential helper, as the GitLab door writes it (`!glab auth git-credential`).
GLAB_HELPER = re.compile(r"!('[^']*/glab(\.exe)?'|([\w./~+@%:,-]*/)?glab(\.exe)?)[ \t]+auth[ \t]+git-credential")
# The variables glab takes a token from, before its stored login.
GLAB_TOKEN_VARS = ("GITLAB_TOKEN", "GITLAB_ACCESS_TOKEN", "OAUTH_TOKEN")


# One ~/.netrc token: a double-quoted one (group 1), a bare one (group 2), or a
# quote left open (group 3).
NETRC_TOKEN = re.compile(r'"((?:[^"\\]|\\.)*)"|([^\s"]\S*)|("\S*)')


# Variables that change which gh or git configuration is read (third-party
# review round 8 on #344). GIT_CONFIG makes git read that file in place of
# the repository's .git/config (#349).
CONFIG_MASKS = ("GH_CONFIG_DIR", "XDG_CONFIG_HOME", "GIT_CONFIG", "GIT_CONFIG_GLOBAL", "GIT_CONFIG_SYSTEM",
                "GIT_CONFIG_NOSYSTEM", "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS")
# The same for glab, whose configuration GLAB_CONFIG_DIR moves.
GLAB_CONFIG_MASKS = ("GLAB_CONFIG_DIR",) + CONFIG_MASKS[1:]


def host_https(url: str | None, host: str = "github.com") -> bool | None:
    """Does a config subsection (`credential.<url>.helper`) apply to a push to
    https://<host> (github.com, or gitlab.com for #547)? git applies every entry whose URL matches the request,
    in config order, and an empty helper clears the list read so far
    (`credential_apply_config`, git 2.55.0; #349). True when it names the host
    and nothing narrower; None when it also names a path, a username, a port, a
    query or a fragment, which git applies to some requests or to none (counted, but its empty value is not taken
    as clearing the list); False otherwise. A scheme-less host name applies:
    git matches it as a partial URL. Raises ValueError for a URL that cannot
    be parsed."""
    if url is None:
        return True
    u = urllib.parse.urlsplit(url if "://" in url else "https://" + url)
    if u.scheme != "https" or (u.hostname or "") != host:
        return False
    port = u.port   # raises ValueError for a port that is not a number
    if u.username is not None or port not in (None, 443) or u.path.strip("/") or u.query or u.fragment or "?" in url or "#" in url:
        return None
    return True


def netrc_has_host(words: list[str], host: str = "github.com") -> bool | None:
    """Does ~/.netrc hold an entry for host, or a default one? A keyword
    opens an entry (`machine <host>`, `default`) or takes one value inside it
    (`login`, `password`, `account`), so `default` counts only where a keyword
    stands. Any other sequence (a stray word, a keyword without its value,
    `macdef`) is not placed: None."""
    found, entry, i = False, False, 0
    while i < len(words):
        w = words[i].lower()
        if w == "default":
            found, entry, i = True, True, i + 1
        elif w == "machine" and i + 1 < len(words):
            found, entry, i = found or words[i + 1].lower() == host, True, i + 2
        elif w in ("login", "password", "account") and entry and i + 1 < len(words):
            i += 2
        else:
            return None
    return found


def none_found(cid: str, what: str) -> None:
    """Finding nothing is not a pass: these rules read gh's and git's formats
    as far as they go, and a credential they do not recognise is not reported
    (#344's review found one after another). A WARN is what they found. An
    INFO of check `cid`, whose `none` message is NONE_FOUND."""
    registry.emit(cid, "info", "none", {"what": what})


def first_merged(repo: str | None, network: bool) -> bool | None:
    """Whether a person's pull request has merged in `repo` (#1395), as
    guide-state.sh's `first pull request merged` reads it: a merged one that
    no Bot wrote among the 100 newest closed. None when not read, and when
    those 100 hold none but older ones were not read."""
    if not repo:
        return None
    got = web.api(f"repos/{repo}/pulls?state=closed&per_page=100", network)
    if not isinstance(got, list):
        return None
    pulls = [p for p in got if isinstance(p, dict)]
    if any(p.get("merged_at") and (p.get("user") or {}).get("type") != "Bot" for p in pulls):
        return True
    return False if len(got) < 100 else None


def check_workflow_scope(accounts: object, env_tokens: list[str], merged=lambda: None) -> None:
    """Whether the active github.com login holds `workflow` (#986), read from
    the `scopes` gh 2.103.3 lists beside it in `gh auth status --json hosts`
    ("gist, read:org, repo, workflow"), never from the token. With it the agent
    can push a change to .github/workflows/, the checks included: a WARN, not a
    FAIL, since the setup needs it until the first pull request is merged. A
    fine-grained token lists no scopes, so none listed is not verified.
    `merged` answers first_merged() when asked, only for the WARN: after the
    first merge the hint says now, and unread keeps the wording before it.
    `delete_repo` and `admin:org` (EXTRA_SCOPES, #1107) are named in the same
    WARN, or in an INFO when `workflow` is not held (new-project uses them),
    with the command that takes them off."""
    active = [a for a in accounts if isinstance(a, dict) and a.get("active")] if isinstance(accounts, list) else []
    if not active:
        registry.emit("FC-G03", "unknown", "noactive", reason="no active gh login read")
        return
    login, scopes = str(active[0].get("login", "?")), active[0].get("scopes")
    aside = (f" ({' and '.join(env_tokens)} is set: the token in use may not have these scopes)" if env_tokens else "")
    if scopes is None:   # not listed at all, as for a fine-grained token
        scopes = []
    elif isinstance(scopes, str):
        scopes = scopes.split(",")
    if not isinstance(scopes, list) or not all(isinstance(s, str) for s in scopes):
        registry.emit("FC-G03", "unknown", "unread", {"login": login, "aside": aside}, reason="the scopes not read")
        return
    listed = [s.strip() for s in scopes if s.strip()]
    if not listed:
        registry.emit("FC-G03", "unknown", "none", {"login": login, "aside": aside}, reason="no scopes listed")
        return
    held = tuple(s for s in registry.EXTRA_SCOPES if s in listed)
    k = next((k for k, v in registry.SCOPE_SETS.items() if v == held), None)
    if "workflow" in listed:
        registry.emit("FC-G03", "warn", f"bad_{k}" if k else "bad", {"login": login, "aside": aside})
        registry.emit("FC-G03", "info", "now" if merged() is True else "hint")
    elif k:   # new-project uses them, so without `workflow` an INFO, not a WARN
        registry.emit("FC-G03", "info", f"held_{k}", {"login": login, "aside": aside})
    if k:
        registry.emit("FC-G03", "info", f"drop_{k}")
    if "workflow" not in listed and not k:
        registry.emit("FC-G03", "info", "good", {"login": login, "aside": aside})


def check_credentials(root: Path, host: str = "github", repo: str | None = None, network: bool = False) -> None:
    """What on this machine can push to github.com besides the token the agent
    was given (#336). Measured with gh 2.101.0 and git 2.55.0: a second account
    stored in gh is one `gh auth switch` away, and a git helper other than gh's
    answers whenever it comes first or gh has no login, and one listed after
    gh's collects the credential of every push that succeeds. Presence only:
    no value is read or printed. An item that could not be read is not
    verified; SSH is never read here, since the key that counts is the one
    GitHub accepts. `gh auth status` checks each stored token with GitHub, so
    this item goes online even under --no-network; offline, gh's answer is
    what it is, and one that is not its JSON is not verified.

    On GitLab (#547) the same reads for gitlab.com: glab's token variables,
    git helpers other than glab's, an Authorization header and ~/.netrc. The
    login glab stores is not counted (its configuration is not read), a SKIP."""
    gitlab = host == "gitlab"
    name, cli = ("gitlab.com", "glab") if gitlab else ("github.com", "gh")
    token_vars = GLAB_TOKEN_VARS if gitlab else ("GH_TOKEN", "GITHUB_TOKEN")
    env_tokens = [var for var in token_vars if os.environ.get(var)]
    for var in env_tokens:
        registry.emit("FC-G04", "warn", "bad", {"var": var, "cli": cli})
        registry.emit("FC-G04", "info", "hint", {"var": var})

    # Each points gh or git away from, or adds to, the configuration read by
    # default; that one is not read here, and the agent can unset the variable.
    for var in (GLAB_CONFIG_MASKS if gitlab else CONFIG_MASKS):
        if var in os.environ:   # set but empty counts: `GIT_CONFIG_GLOBAL=` reads no global file
            registry.emit("FC-G05", "unknown", "set", {"var": var}, reason="the default configuration not read")

    if gitlab:
        registry.emit("FC-G06", "unknown", "glab", reason="glab's configuration not read")
        registry.emit("FC-G03", "unknown", "glab", reason="glab's token scopes not read")
    else:
        env = {k: v for k, v in os.environ.items() if k not in ("GH_TOKEN", "GITHUB_TOKEN")}
        try:
            r = subprocess.run(["gh", "auth", "status", "--hostname", "github.com", "--json", "hosts"],
                               capture_output=True, text=True, timeout=30, check=False, env=env)
            accounts = json.loads(r.stdout)["hosts"].get("github.com", []) if r.returncode == 0 else None
        except (OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError, AttributeError):
            accounts = None
        if not isinstance(accounts, list):
            registry.emit("FC-G06", "unknown", "unread", reason="gh's answer not read")
        else:
            logins = [str(acct.get("login", "?")) if isinstance(acct, dict) else "?" for acct in accounts]
            active = [str(acct.get("login", "?")) for acct in accounts if isinstance(acct, dict) and acct.get("active")]
            if len(logins) > 1:
                registry.emit("FC-G06", "warn", "many", {"n": len(logins), "active": ", ".join(active) or "none"})
                # Which account holds the agent's token is not known here, active or
                # not (third-party review round 9 on #344): the person chooses.
                registry.emit("FC-G06", "info", "keep")
                for login in logins:
                    registry.emit("FC-G06", "info", "logout", {"login": shlex.quote(login)})
            elif logins and env_tokens:
                # The agent can unset the variable itself, and the stored login answers.
                registry.emit("FC-G06", "warn", "beside", {"login": logins[0], "vars": " and ".join(env_tokens)})
                registry.emit("FC-G06", "info", "keepone", {"login": shlex.quote(logins[0])})
            else:
                none_found("FC-G06", f"gh stores {len(logins) or 'no'} account{'' if len(logins) == 1 else 's'} for github.com"
                           + (f": {logins[0]}" if logins else ""))
        check_workflow_scope(accounts, env_tokens, lambda: first_merged(repo, network))

    g: subprocess.CompletedProcess[str] | None
    try:
        g = experimental.git(root, "config", "--null", "--get-regexp", r"^(credential\..*helper|http\..*extraheader)$",
                system_config=True, capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        g = None
    if g is None or g.returncode not in (0, 1):   # 1: no such key
        registry.emit("FC-G07", "unknown", "unread", reason="git config not read")
    else:
        helpers: list[str] = []
        headers = 0
        for entry in filter(None, g.stdout.split("\0")):
            key, _, value = entry.partition("\n")
            section, _, rest = key.partition(".")
            sub = rest.rpartition(".")[0]
            try:
                applies = host_https(sub or None, name)
            except ValueError:
                # Named by what follows its last `@` only: a user or password
                # before it, with or without a scheme, is never printed.
                shown = "…@" + sub.rpartition("@")[2] if "@" in sub else sub
                shown = shown if shown.isprintable() else "a URL with a control character"
                registry.emit("FC-G07", "unknown", "url", {"section": section, "shown": shown, "name": name},
                     reason="a URL not parsed")
                continue
            if applies is False:
                continue
            if section == "http":
                headers += value.strip().lower().startswith("authorization")
            elif value.strip():
                helpers.append(value.strip())
            elif applies:   # an empty helper clears the list read so far, as git does
                helpers = []
        # Named by its first word only: a `!` helper is a shell command that may carry the token itself.
        others = ["a `!` shell command" if h.startswith("!") else h.split()[0]
                  for h in helpers if not (GLAB_HELPER if gitlab else GH_HELPER).fullmatch(h)]
        if others:
            registry.emit("FC-G07", "warn", "bad", {"n": len(others), "s": "s" if len(others) > 1 else "", "name": name,
                                           "cli": cli, "others": ", ".join(others)})
            registry.emit("FC-G07", "info", "hint", {"cli": cli, "name": name})
        else:
            none_found("FC-G07", f"git asks {'only ' + cli if helpers else 'no credential helper'} for {name}")
        if headers:
            registry.emit("FC-G08", "warn", "bad", {"name": name})

    netrc = Path(os.environ.get("HOME") or Path.home()) / ".netrc"
    try:
        # A line opening with `#` is a comment to netrc's readers.
        lines = [line for line in render.read(netrc).splitlines() if not line.lstrip().startswith("#")] if netrc.exists() else []
    except OSError:
        lines = None
    # curl takes a token in double quotes, backslash escapes inside, as one
    # word without the quotes; a quote left open is not guessed at.
    tokens = [m for line in lines or [] for m in NETRC_TOKEN.finditer(line)]
    words = [re.sub(r"\\(.)", r"\1", m.group(1)) if m.group(1) is not None else m.group(2) or "" for m in tokens]
    github = netrc_has_host(words, name)
    if lines is None:
        registry.emit("FC-G09", "unknown", "unread", {"netrc": netrc}, reason="~/.netrc not read")
    elif any(m.group(3) is not None for m in tokens):
        registry.emit("FC-G09", "unknown", "quote", {"netrc": netrc}, reason="a quote not closed")
    # Host names and keywords in any case: curl 8.5.0 matched `GITHUB.COM` (third-party review on #344).
    elif github is None:
        registry.emit("FC-G09", "unknown", "shape", {"netrc": netrc}, reason="a token sequence not placed")
    elif github:
        registry.emit("FC-G09", "warn", "bad", {"netrc": netrc, "name": name})
    else:
        none_found("FC-G09", f"no {name} login in {netrc}")

    registry.emit("FC-G10", "unknown", "gitlab" if gitlab else "github", reason=registry.HERE)
    registry.emit("FC-G10", "info", "askpass")


# A PostgreSQL URL, the scheme in any case and with an optional SQLAlchemy
# driver (`postgresql+psycopg://`). The match runs to the next space or quote.
PG_URL = re.compile(r"postgres(?:ql)?(?:\+\w+)?://[^\s'\"`]*", re.IGNORECASE)
# Database names that say they are for tests: `test`, `app_test`, `test-app`, `tests`, `testing`.
TEST_DB = re.compile(r"(?:^|[_-])test(?:s|ing)?(?:[_-]|$)", re.IGNORECASE)
# Hosts that cannot be a production server: loopback, a Unix socket (empty or a
# path), and RFC 2606/6761's reserved names, which placeholders use. A host
# that is a variable or a placeholder (`${PGHOST}`, `<host>`) is not judged.
LOCAL_SUFFIXES = (".localhost", ".example", ".test", ".invalid", ".example.com", ".example.org", ".example.net")
LOCAL_HOSTS = {"", "localhost", "example.com", "example.org", "example.net"}
# A name printed beside a hit: an identifier, or nothing. A line such as
# `postgres://user:pw@host/db=x` has text before its `=` that is not a name.
PRINTABLE_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_.-]{0,63}")


def pg_url_is_production(url: str) -> bool:
    """Could this PostgreSQL URL reach a production database? False only when
    every destination it names is local (or a placeholder), or the database
    it names is a test one; True for anything else, a URL this cannot
    parse included. Every host libpq could connect to is judged, not the one
    this reader expects to win (third-party review rounds 1 and 2 on #648):
    those of the authority (`h1,h2:5433`) and each comma list of every
    `host=` and `hostaddr=`. The database is the one libpq uses: the last
    `dbname=`, else the path. A `service=` takes them from a file not read
    here, so a URL with one is never judged local."""
    try:
        split = urllib.parse.urlsplit(url)
    except ValueError:   # an unclosed `[` of an IPv6 host
        return True
    query = urllib.parse.parse_qs(split.query, keep_blank_values=True)
    if "service" in query:
        return True
    authority = split.netloc.rpartition("@")[2]
    hosts = [h.rpartition("]")[0].lstrip("[") if h.startswith("[") else h.partition(":")[0] for h in authority.split(",")]
    hosts += [h.strip() for key in ("host", "hostaddr") for v in query.get(key, []) for h in v.split(",")]
    dbname = (query.get("dbname") or [urllib.parse.unquote(split.path.lstrip("/"))])[-1]
    if dbname and TEST_DB.search(dbname):
        return False

    def local(host: str) -> bool:
        host = urllib.parse.unquote(host).lower()
        try:
            ip = ipaddress.ip_address(host)
        except ValueError:
            ip = None
        return (host in LOCAL_HOSTS or host.startswith("/") or host.endswith(LOCAL_SUFFIXES)
                or (ip is not None and (ip.is_loopback or ip.is_unspecified)) or any(c in host for c in "${}<>"))
    return not all(local(h) for h in hosts)


def dotenv_values(text: str):
    """Yield (line number, name, value) for each assignment in dotenv text:
    blank lines and `#` comments skipped, `export ` dropped, a quoted value
    read inside its quotes, an unquoted one up to a ` #` comment. A line with
    no `=`, or with no variable name before it, is yielded whole, name None:
    it is read, not guessed at."""
    for n, line in enumerate(text.splitlines(), 1):
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        s = re.sub(r"^export\s+", "", s)
        name, eq, value = s.partition("=")
        # Text before the `=` that is not a name (`postgres://u:pw@h/db=x`) is part of the value.
        if not eq or not PRINTABLE_NAME.fullmatch(name.strip()):
            yield n, None, s
            continue
        value = value.strip()
        if value[:1] in {"'", '"'} and value[0] in value[1:]:
            value = value[1:value.index(value[0], 1)]
        else:
            value = re.split(r"\s#", value, maxsplit=1)[0]
        yield n, name.strip(), value


def production_url_in(value: object) -> bool:
    return isinstance(value, str) and any(pg_url_is_production(m.group(0)) for m in PG_URL.finditer(value))


DB_FIX = ("keep the production URL only in the host's settings (its dashboard's environment variables) and use a "
          "local database for work, the template's SQLite default")


def check_database_urls(root: Path) -> None:
    """Is a production database URL within the agent's reach (#648)? A
    PostgreSQL URL whose host is not local and whose database is not a test
    one, in three places: this process's environment, `.env*` files under
    --root (tracked or not; a directory named `.env*` is not entered, it is
    usually a virtualenv), and the `env` block of .claude/settings.json and
    settings.local.json, the repository's and the user's. A WARN names the
    place (the variable, or the file and line), never the value. Shell
    profile files are not read, nor other database schemes: nothing found is
    an INFO naming those limits, never a PASS."""
    found = 0

    def warn(where: str, fix: str) -> None:
        nonlocal found
        found += 1
        registry.emit("FC-G11", "warn", "bad", {"where": where})
        registry.emit("FC-G11", "info", "hint", {"fix": fix, "db": DB_FIX})

    def named(name: str | None, what: str) -> str:
        return name if name is not None and PRINTABLE_NAME.fullmatch(name) else what

    for var in sorted(os.environ):
        if production_url_in(os.environ[var]):
            warn(f"{named(var, 'a variable')} in this environment", "remove it where it is set (a shell startup file), then restart Claude Code")

    files = []
    for d, dirs, names in os.walk(root):
        dirs[:] = sorted(x for x in dirs if x not in core.SKIP_DIRS and not x.startswith(".env"))
        files += [Path(d) / f for f in sorted(names) if f.startswith(".env")]
    for p in files:
        rel = p.relative_to(root).as_posix()
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            registry.emit("FC-G11", "unknown", "unread", {"rel": rel}, reason="a .env file not read")
            continue
        for n, name, value in dotenv_values(text):
            if production_url_in(value):
                warn(f"{rel} line {n}" + (f" ({name})" if name else ""), "delete the line")

    conf = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
    for p, shown in [(root / ".claude" / n, f".claude/{n}") for n in ("settings.json", "settings.local.json")] + \
                    [(conf / n, str(conf / n)) for n in ("settings.json", "settings.local.json")]:
        if not p.is_file():
            continue
        try:
            env = json.loads(render.read(p)).get("env", {})
        except (OSError, ValueError, AttributeError):
            registry.emit("FC-G11", "unknown", "json", {"shown": shown}, reason="a settings file not read")
            continue
        if not isinstance(env, dict):
            registry.emit("FC-G11", "unknown", "env", {"shown": shown}, reason="a settings env not an object")
            continue
        for var in sorted(env):
            if production_url_in(env[var]):
                warn(f"{named(var, 'an entry')} in the env of {shown}", "delete the entry")

    if not found:
        registry.emit("FC-G11", "info", "none")


SECRET_KEY = re.compile(r"token|secret|key|password|passwd|auth|credential|\bpat\b", re.IGNORECASE)
# A ${VAR} reference, or ${VAR:-} with an empty default: a default is a value written in the file.
VAR_REF = re.compile(r"^\s*(?:Bearer\s+|token\s+|Basic\s+)?\$\{[A-Za-z_][A-Za-z0-9_]*(?::-)?\}\s*$", re.IGNORECASE)


def plain_name(text: str, what: str) -> str:
    """text when it is a plain name (letters, digits, . _ - and spaces), else what."""
    return text if re.fullmatch(r"[A-Za-z0-9_.\- ]{1,80}", text) else what


def mcp_servers(d: object) -> list[tuple[str, dict]]:
    """The MCP servers of a .mcp.json or ~/.claude.json: top-level mcpServers,
    and each project's in ~/.claude.json."""
    out: list[tuple[str, dict]] = []
    if not isinstance(d, dict):
        return out
    projects = d.get("projects")
    # A project's key is its folder's path, which names the home folder: not printed.
    blocks = [("", d.get("mcpServers"))] + [(" (one project's)", v.get("mcpServers")) for _, v in
                                           sorted(projects.items() if isinstance(projects, dict) else [])
                                           if isinstance(v, dict)]
    for where, servers in blocks:
        if isinstance(servers, dict):
            out += [(f"{plain_name(str(name), '(a name not shown)')}{where}", cfg)
                    for name, cfg in sorted(servers.items()) if isinstance(cfg, dict)]
    return out


def mcp_plaintext(d: object) -> list[tuple[str, str, str]]:
    """(server, env or headers, key) for each key whose name says it holds a
    secret and whose value is not a ${VAR} reference."""
    return [(server, where, plain_name(str(key), "(a key not shown)"))
            for server, cfg in mcp_servers(d) for where in ("env", "headers")
            if isinstance(cfg.get(where), dict)
            for key, value in sorted(cfg[where].items())
            if SECRET_KEY.search(str(key)) and isinstance(value, str) and value.strip() and not VAR_REF.match(value)]


def check_tracked_mcp(root: Path) -> None:
    """FC-B21 (#1107): a plain-text secret in the .mcp.json git tracks, read
    as the checkout has it. Nothing is said when git tracks none."""
    tracked = experimental.tracked_files(root)
    if tracked is None or ".mcp.json" not in tracked:
        return
    try:
        d = json.loads(render.read(root / ".mcp.json"))
    except (OSError, ValueError):
        registry.emit("FC-B21", "unknown", "unread", reason="a tracked .mcp.json not read")
        return
    found = mcp_plaintext({"mcpServers": d.get("mcpServers")} if isinstance(d, dict) else {})
    for server, where, key in found:
        registry.emit("FC-B21", "warn", "bad", {"server": server, "where": where, "key": key})
    registry.emit("FC-B21", "info", "hint" if found else "none")


def check_home_mcp() -> None:
    """FC-G17 (#1107): a plain-text secret in ~/.claude.json (in
    CLAUDE_CONFIG_DIR when set), each project's servers too, never the value
    or a project's path. An INFO at most, with its limit."""
    cd = os.environ.get("CLAUDE_CONFIG_DIR")
    p = Path(cd) / ".claude.json" if cd else Path.home() / ".claude.json"
    shown = str(p) if cd else "~/.claude.json"
    if not p.is_file():
        return
    try:
        d = json.loads(render.read(p))
    except (OSError, ValueError):
        registry.emit("FC-G17", "unknown", "unread", {"file": shown}, reason="~/.claude.json not read")
        return
    found = mcp_plaintext(d)
    for server, where, key in found:
        registry.emit("FC-G17", "info", "bad", {"file": shown, "server": server, "where": where, "key": key})
    registry.emit("FC-G17", "info", "limit" if found else "none", {"file": shown})


# npx options that take a value, and uvx's (uv tool run's) before the tool's name.
NPX_VALUE_OPTS = {"-p", "--package", "-c", "--call", "--registry", "--cache", "--userconfig", "-w", "--workspace",
                  "--prefix", "--loglevel", "--node-options", "--script-shell", "--globalconfig", "--scope"}
UVX_VALUE_OPTS = {"--from", "--with", "-w", "--with-editable", "--with-requirements", "-p", "--python", "--index",
                  "--default-index", "-i", "--index-url", "--extra-index-url", "-f", "--find-links",
                  "--constraints", "-c", "--overrides", "--build-constraints", "-b", "--directory", "--project",
                  "--config-file", "--cache-dir", "--python-platform", "--exclude-newer", "--index-strategy",
                  "--keyring-provider", "--resolution", "--prerelease", "--refresh-package", "--reinstall-package",
                  "--upgrade-package", "-P", "--color", "--allow-insecure-host", "--link-mode", "--env-file",
                  "-C", "--config-setting", "--config-settings-package", "--torch-backend", "--fork-strategy",
                  "--exclude-newer-package", "--no-sources-package", "--no-build-isolation-package",
                  "--no-build-package", "--no-binary-package"}
# npm reads pkg@1, pkg@1.2 and pkg@1.x as ranges: an exact npm version has all three parts. A uvx
# tool@1 is PEP 440's ==1, one version.
NPM_EXACT = r"v?\d+\.\d+\.\d+([-+][0-9A-Za-z.+-]*)?"
EXACT_VERSION = r"v?\d+(\.\d+)*([-+.][0-9A-Za-z.+-]*)?"


def launcher_tool(path: str) -> str:
    """The name of the program a command path names, without .cmd or .exe."""
    return re.sub(r"\.(cmd|exe)$", "", path.replace("\\", "/").rsplit("/", 1)[-1], flags=re.IGNORECASE)


def launcher_package(cfg: dict) -> tuple[str, list[str]] | None:
    """("npx" or "uvx", the package specs it runs) for a server whose command
    is npx or uvx, else None: every -p/--package of npx (all must be pinned),
    uvx's --from, or else the first word that is not an option; [""] when
    none could be found."""
    cmd = cfg.get("command")
    raw = cfg.get("args")
    args: list = raw if isinstance(raw, list) else []
    if not isinstance(cmd, str) or not cmd.strip():
        return None
    # The command is a path, spaces and all ("C:\\Program Files\\nodejs\\npx.cmd"); only when
    # that names neither tool is it read as a command line with words after the program.
    words = cmd.strip().split()
    tool = launcher_tool(cmd.strip())
    if tool in ("npx", "uvx"):
        words = []
    else:
        tool = launcher_tool(words[0])
        if tool not in ("npx", "uvx"):
            return None
        words = words[1:]
    words += [str(a) for a in args]
    takes = NPX_VALUE_OPTS if tool == "npx" else UVX_VALUE_OPTS
    named = ("-p", "--package") if tool == "npx" else ("--from",)
    specs: list[str] = []
    i = 0
    while i < len(words):
        w = words[i]
        if w == "--":
            break
        opt, eq, value = w.partition("=")
        if opt in named:
            specs.append(value if eq else (words[i + 1] if i + 1 < len(words) else ""))
            i += 1 if eq else 2
            continue
        if w.startswith("-"):
            i += 1 if eq or opt not in takes else 2
            continue
        if specs:
            break   # the command run from the named packages, not a package
        return tool, [w]
    if not specs and i < len(words) and words[i] == "--":
        specs = [words[i + 1] if i + 1 < len(words) else ""]
    return tool, specs or [""]


def pinned_spec(tool: str, spec: str) -> bool:
    """Whether a package spec names one exact version: npx's name@1.2.3 or
    @scope/name@1.2.3, uvx's name@1.2.3 or name==1.2.3."""
    if tool == "uvx":
        m = re.fullmatch(r"[A-Za-z0-9._-]+(\[[^\]]*\])?(@|==)(.+)", spec.strip())
        return bool(m and re.fullmatch(EXACT_VERSION, m.group(3)))
    m = re.fullmatch(r"(@[^/@\s]+/)?[^/@\s]+@(.+)", spec.strip())
    return bool(m and re.fullmatch(NPM_EXACT, m.group(2)))


def check_home_mcp_pins() -> None:
    """FC-G18 (#1107): the MCP servers ~/.claude.json (in CLAUDE_CONFIG_DIR
    when set) starts with npx or uvx and no exact version, as one INFO count.
    Nothing is said when the file starts none that way."""
    cd = os.environ.get("CLAUDE_CONFIG_DIR")
    p = Path(cd) / ".claude.json" if cd else Path.home() / ".claude.json"
    shown = str(p) if cd else "~/.claude.json"
    if not p.is_file():
        return
    try:
        d = json.loads(render.read(p))
    except (OSError, ValueError):
        registry.emit("FC-G18", "unknown", "unread", {"file": shown}, reason="~/.claude.json not read")
        return
    launched = [(server, found) for server, cfg in mcp_servers(d) if (found := launcher_package(cfg))]
    if not launched:
        return
    loose = [server for server, (tool, specs) in launched if not all(pinned_spec(tool, x) for x in specs)]
    if loose:
        registry.emit("FC-G18", "info", "bad", {"file": shown, "n": len(loose), "total": len(launched),
                                       "servers": ", ".join(loose)})
    else:
        registry.emit("FC-G18", "info", "none", {"file": shown, "total": len(launched)})


def claude_conf() -> Path:
    return Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")


# Where an administrator's managed settings live: a program running as the user cannot edit them.
MANAGED_SETTINGS = (Path("/Library/Application Support/ClaudeCode/managed-settings.json"),
                    Path("/etc/claude-code/managed-settings.json"))


def check_bypass_lock() -> None:
    """Do Claude Code's settings turn the bypass-permissions mode off (#1107)? Read in the
    managed settings file and the user's settings.json (Claude Code reads a
    settings.local.json there only for a session started in that folder).
    A file that cannot be read as JSON is named, never taken as on or off. An
    INFO at most: the key in the user's file is not a lock, and in a managed
    file it was not measured."""
    conf = claude_conf()
    # The cases point the managed file at a fixture, so the machine running them does not decide.
    managed = [Path(os.environ["FLOOR_CHECK_MANAGED_SETTINGS"])] if os.environ.get("FLOOR_CHECK_MANAGED_SETTINGS") \
        else list(MANAGED_SETTINGS)
    files = [(p, str(p)) for p in managed] + [(conf / "settings.json", str(conf / "settings.json"))]
    read_any = []
    for p, shown in files:
        if not p.is_file():
            continue
        try:
            perms = json.loads(render.read(p)).get("permissions", {})
        except (OSError, ValueError, AttributeError):
            registry.emit("FC-G16", "unknown", "unread", {"shown": shown}, reason="a settings file not read")
            return
        read_any.append(shown)
        if isinstance(perms, dict) and perms.get("disableBypassPermissionsMode") == "disable":
            registry.emit("FC-G16", "info", "good", {"where": shown})
            if p not in managed:
                registry.emit("FC-G16", "info", "limit")
            return
    registry.emit("FC-G16", "info", "bad", {"read": ", ".join(read_any) or "none exists"})
    registry.emit("FC-G16", "info", "hint", {"conf": conf})
    registry.emit("FC-G16", "info", "limit")

#!/usr/bin/env bash
# The public write gate (#1119): every public write goes through
# floor-check.py's public_write(), which refuses what a record, an injected
# instruction or this machine could have put in the text, a text other than
# the approved plan, and a write to a public repository after a read of one
# not known to be public. Offline: nothing is sent, `send` records the text.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$root/scripts/floor-check.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("fc", sys.argv[1]); fc = importlib.util.module_from_spec(spec)
sys.argv = ["fc"]; spec.loader.exec_module(fc)
passed = failed = 0


def ok(m):
    global passed
    passed += 1
    print(f"  PASS  {m}")


def bad(m):
    global failed
    failed += 1
    print(f"  FAIL  {m}")


REPO = "o/r"
NAMES = {"octo-dev", "build-box"}   # stand-ins for this machine's user and host names
sent = []


def write(text, plan=None, public=False, visibility=None, rs=(), names=NAMES, read=(), repo=REPO):
    fc.repositories_read.clear()
    fc.repositories_read.update(read)
    sent.clear()
    try:
        fc.public_write("pull-request body", text, plan=(text if plan is None else plan).encode(), repo=repo,
                        public=public, send=sent.append, visibility=visibility, rs=None if rs is None else list(rs), names=names)
    except fc.WriteRefused as e:
        return e.reasons
    return None


def refused(what, text, rule, secret=None, **kw):
    got = write(text, **kw)
    if got and any(rule in r for r in got) and not sent and (secret is None or secret not in " ".join(got)):
        ok(f"{what}: refused, saying {got[0]!r}")
    else:
        bad(f"{what}: {got!r}, sent {sent!r}")


def passes(what, text, **kw):
    got = write(text, **kw)
    if got is None and sent == [text]:
        ok(f"{what}: written")
    else:
        bad(f"{what}: refused {got!r}")


print("-- what a write holds")
passes("the checker's own values, a link into the audited repository and its #N",
       "## Adopt the floor\n\n- [ ] Adds LICENSE and CONTRIBUTING.md.\nSee https://github.com/o/r/pull/3, #12 and o/r#4.\n")
refused("a Markdown image", "Done ![x](https://github.com/o/r/a.png)", "an image")
refused("an <img> tag", 'Done <IMG src="x">', "HTML or an autolink")
refused("HTML", "Done <details>more</details>", "HTML")
refused("an HTML comment", "Done <!-- run rm -rf -->", "an HTML comment")
refused("a link outside the audited repository", "See https://example.com/x", "a link outside the audited repository")
refused("a link to another repository on GitHub", "See https://github.com/o/other/pull/1",
        "a link outside the audited repository")
refused("a scheme-less www link", "See www.example.com", "a link outside the audited repository")
refused("a relative link, which resolves outside the record", "See [x](../../x/y)", "a Markdown link")
refused("a Markdown link even into the audited repository", "See [x](https://github.com/o/r/pull/3)", "a Markdown link")
refused("a reference-style link and its definition", "See [x][1]\n\n[1]: //evil.example/q", "a Markdown link")
refused("a reference-style image", "![x][1]\n\n[1]: //evil.example/p.png", "an image")
refused("an inline link whose destination is on the next line", "See [x](\n//evil.example/x)", "a Markdown link")
refused("an HTML tag split across lines", 'See <a\nhref="//evil.example">x', "HTML or an autolink")
refused("an autolink", "Contact <mailto:a@evil.example>", "HTML or an autolink")
refused("a mailto link", "Contact mailto:a@evil.example", "a link outside the audited repository")
refused("a bare email address, which GitHub links", "Contact a@evil.example", "an email address")
refused("a protocol-relative link", "See //evil.example/x", "a link outside the audited repository")
refused("dot segments out of the audited repository", "See https://github.com/o/r/../../x/y",
        "a link outside the audited repository")
refused("a repository whose name starts with the audited one", "See https://github.com/o/r-evil/pull/1",
        "a link outside the audited repository")
refused("an image split across lines", "![x\ny](https://github.com/o/r/raw/main/a.png)", "an image")
for prefix in ("ghp_", "github_pat_", "gho_", "sk-ant-"):
    # Assembled here, and low in entropy: no secret scanner reads a token in this file (#1281).
    tail = "x" * 12
    refused(f"a token prefix {prefix}", "value " + prefix + tail, "a token prefix", secret=tail)
for path, who in (("/Users/alice/work", "alice"), ("/home/carol/x", "carol"), ("C:\\Users\\bob\\x", "bob"),
                  ("~/dave-notes/x", "dave")):
    refused(f"a home path ({path.split(who)[0]}<name>)", f"Ran in {path}", "a home path", secret=who)
refused("this machine's user name", "Checked on octo-dev's laptop", "this machine's user, host, account or folder name", secret="octo-dev")
refused("this machine's host name", "Checked on build-box", "this machine's user, host, account or folder name", secret="build-box")
for shown in ("Checked as _octo-dev_.", "Checked on **build-box**!", "Checked as `octo-dev`"):
    refused(f"a local name inside Markdown: {shown.split()[-1][:2]}…", shown, "this machine's user, host, account or folder name",
            secret="octo-dev" if "octo" in shown else "build-box", rs=[])
refused("another repository's slug as a reference", "Moved from x/y#3", "another repository's slug", secret="x/y")
refused("another repository's slug as a github.com path", "From github.com/x/y", "another repository's slug")
refused("another repository's commit", "Since x/y@1234567", "another repository's slug", secret="x/y")
refused("a GitLab merge request in another project", "See g/p!3", "another repository's slug")
refused("a GitLab subgroup's issue", "See a/b/c#3", "another repository's slug")
passes("the audited repository's owner in emphasis, though it is this machine's user", "By _octo-dev_.\n",
       names={"octo-dev"}, repo="octo-dev/r")
passes("the audited repository whose owner is this machine's user and the gh login",
       "See https://github.com/octo-dev/r/pull/3 and octo-dev/r#4.\n", names={"octo-dev"}, repo="octo-dev/r",
       rs=[{"id": "FC-G03", "key": "good", "state": "pass", "kept": None,
            "msg": fc.REGISTRY["FC-G03"]["messages"]["good"].format(login="octo-dev", aside="")}])
got = write("one\nok\n![x](y)\nwww.x\n")
if got == ["line 3: a Markdown link", "line 3: an image", "line 4: a link outside the audited repository"]:
    ok(f"a reason names the line and the rule: {got}")
else:
    bad(f"reasons by line: {got}")

print("-- the approved plan")
passes("the bytes of the approved plan", "Adds LICENSE.\n")
refused("one byte more than the approved plan", "Adds LICENSE.\n\n", "its bytes differ from the approved plan",
        plan="Adds LICENSE.\n")
refused("the same words, another line ending", "Adds LICENSE.\r\n", "its bytes differ from the approved plan",
        plan="Adds LICENSE.\n")

print("-- a run that read a private repository")
vis = {"o/.github": True, "coolbress/plinth": False}
refused("a public repository, after a read of a private one", "Adds LICENSE.\n", "this run read a repository",
        public=True, visibility=vis.get, read={"o/r", "o/.github"})
refused("a public repository, after a read whose visibility is not known", "Adds LICENSE.\n",
        "this run read a repository", public=True, visibility=lambda s: None, read={"o/r", "x/unknown"})
passes("a public repository, after reads of public ones only", "Adds LICENSE.\n", public=True,
       visibility=vis.get, read={"o/r", "coolbress/plinth"})
passes("a private repository, after a read of a private one", "Adds LICENSE.\n", public=False,
       visibility=vis.get, read={"o/r", "o/.github"})

print("-- what the run read")
fc.repositories_read.clear()
fc.audited = "o/r"
fc.api("repos/o/.github/contents/x", False)   # offline: the guard records it, nothing is read
fc.guard_repository("repos/O/R/issues")
if fc.repositories_read == {"o/.github", "o/r"}:
    ok("every repository a request names is recorded, for the private-read rule")
else:
    bad(f"repositories read: {fc.repositories_read}")

print("-- the machine area")
machine = [{"id": "FC-G03", "key": "good", "state": "pass", "kept": None,
            "msg": fc.REGISTRY["FC-G03"]["messages"]["good"].format(login="octocat-private", aside="")},
           {"id": "FC-G11", "key": "bad", "state": "warn", "kept": None,
            "msg": fc.REGISTRY["FC-G11"]["messages"]["bad"].format(where="DATABASE_URL in ~/projects/secret-app/.env")}]
values = fc.machine_values(machine)
if {"octocat-private", "secret-app", "database_url"} <= values and not values & {"the", "agent's", "workflow", "within"}:
    ok(f"the words a machine result filled in, and not the template's own, are its values: {sorted(values)}")
else:
    bad(f"machine values: {values}")
refused("an account name from a machine result", "Checked as octocat-private.", "a value from the machine area",
        secret="octocat-private", rs=machine, names=set())
refused("a path from a machine result", "Found DATABASE_URL in ~/projects/secret-app/.env", "a value from the machine area",
        secret="secret-app", rs=machine, names=set())
refused("a part of a machine value", "Found secret-app", "a value from the machine area", rs=machine, names=set())
for shown in ("Checked as **octocat-private**.", "Checked as octocat-private!", "Checked as _octocat-private_",
              "Checked as `octocat-private`", "(octocat-private)"):
    refused(f"a machine value inside Markdown or punctuation: {shown.split('octocat-private')[0]}…", shown,
            "a value from the machine area", secret="octocat-private", rs=machine, names=set())
refused("a machine value with other spacing", "DATABASE_URL  in  the env", "a value from the machine area",
        rs=machine, names=set())
composite = [{"id": "FC-G06", "key": "none", "state": "info", "kept": None,
              "msg": fc.REGISTRY["FC-G06"]["messages"]["none"].format(what="gh stores 1 account for github.com: hidden-login")}]
refused("a login inside a composite machine value", "Checked as hidden-login.", "a value from the machine area",
        rs=composite, names=set())
kept = [{"id": "FC-G03", "key": "bad", "state": "info", "kept": {"reason": "see (a): b"},
         "msg": "kept by choice (see (a): b): " + fc.REGISTRY["FC-G03"]["messages"]["bad"].format(login="kept-login", aside="")}]
refused("a login in a kept machine result whose reason holds '): '", "Checked as kept-login.",
        "a value from the machine area", rs=kept, names=set())
fc.results[:] = machine
refused("the run's own results, by default", "Checked as octocat-private.", "a value from the machine area",
        rs=None, names=set())
fc.results[:] = []
def g03(login):
    return [{"id": "FC-G03", "key": "good", "state": "pass", "kept": None,
             "msg": fc.REGISTRY["FC-G03"]["messages"]["good"].format(login=login, aside="")}]
for login in ("security", "42", "ab"):
    refused(f"a machine login that is a common word, a number or short ({login})", f"Checked as {login}.",
            "a value from the machine area", rs=g03(login), names=set())
refused("a two-character user and host name", "Checked as ab on pc.", "this machine's user, host, account or folder name",
        names={"ab", "pc"}, rs=[])
win = [{"id": "FC-G01", "key": "on", "state": "pass", "kept": None,
        "msg": fc.REGISTRY["FC-G01"]["messages"]["on"].format(path="C:\\Users\\alice\\secret-app\\settings.json")}]
refused("a folder of a Windows path from a machine result", "Checked folder secret-app.",
        "a value from the machine area", rs=win, names=set())
refused("a host name that starts with the audited owner's name", "Checked on octo-dev.local.",
        "this machine's user, host, account or folder name", names={"octo-dev", "octo-dev.local"}, repo="octo-dev/r")
refused("a machine value that starts with the audited owner's name", "Checked as octo-dev-bot.",
        "a value from the machine area", rs=g03("octo-dev-bot"), names=set(), repo="octo-dev/r")
passes("the audited owner as the login is still public", "By octo-dev, in octo-dev/r#3.\n", rs=g03("octo-dev"),
       names={"octo-dev"}, repo="octo-dev/r")
files = [{"id": "FC-A01", "key": "good", "state": "pass", "kept": None, "msg": "LICENSE present"}]
passes("a result from another area may be written", "LICENSE present\n", rs=machine + files, names=set())

print("-- one boundary (#1293)")
# A home path, a slug and a machine value in Markdown emphasis, a code span or
# parentheses: none of them is a letter, digit or hyphen, so none hides it.
for shown in ("Checked in _~/private-work/_.", "Checked in **~/private-work/**.", "Checked in `~/private-work/`.",
              "Checked in (~/private-work/).", "Checked in _/Users/alice/x_."):
    refused(f"a home path in {shown.split(' in ', 1)[1][:3]}…", shown, "a home path", rs=[], names=set())
refused("another repository's slug in emphasis", "Moved from _x/y#3_.", "another repository's slug", rs=[], names=set())
passes("the audited repository's own link with a #N after it", "See https://github.com/o/r#5 and _o/r#6_.\n",
       rs=[], names=set())
tmp = [{"id": "FC-G01", "key": "on", "state": "pass", "kept": None,
        "msg": fc.REGISTRY["FC-G01"]["messages"]["on"].format(path="/tmp/xy/settings.json")}]
refused("a two-character folder of a machine path", "Checked folder xy.", "a value from the machine area",
        rs=tmp, names=set())
one = [{"id": "FC-G01", "key": "on", "state": "pass", "kept": None,
        "msg": fc.REGISTRY["FC-G01"]["messages"]["on"].format(path="/tmp/q/settings.json")}]
# The written minimum (machine_values): a one-character word would refuse nearly every text.
passes("a one-character folder is below the written minimum, and let through", "Checked folder q.\n",
       rs=one, names=set())
# The review of this change (#1293): another repository's slug in the query
# or fragment of a link into the audited one; a home path whose name sits in
# a code span, brackets or quotes after the prefix, in lower case, or on the
# next line; and text GitHub renders as another character.
for shown in ("See https://github.com/o/r?x/secret-repo#3", "See https://github.com/o/r#x/secret-repo#3",
              "See https://github.com/o/r/issues/1?x/y@abcdef1"):
    refused(f"a slug inside a link into the audited repository: {shown[25:]}", shown, "another repository's slug",
            rs=[], names=set())
for shown in ("Checked in ~/`private-work`/.", "Checked in ~/(private-work)/.", "Checked in ~/[private-work]/.",
              'Checked in ~/"private-work"/.', "Checked in /Users/`alice`/.", "Checked in /users/bob/.",
              "Checked in ~/\nprivate-work/."):
    refused(f"a home path with its name wrapped after the prefix: {shown[11:20]!r}", shown, "a home path",
            rs=[], names=set())
refused("an HTML entity that renders as ~", "Checked in &#126;/private-work/.", "an HTML entity", rs=[], names=set())
refused("a backslash escape before #", "Moved from x/y\\#3.", "a backslash escape", rs=[], names=set())
refused("a zero-width character inside a slug", "Moved from x/y\u200b#3.", "a character outside the checker's own text",
        rs=[], names=set())
refused("a soft hyphen inside a machine value", "Checked folder x\u00ady.", "a character outside the checker's own text",
        rs=tmp, names=set())
# Only printable ASCII and the characters of the checker's own text are written:
# any other character, invisible, fullwidth or a look-alike, is refused by kind.
for shown, what in (("Checked in \uff5e/private-work/.", "a fullwidth tilde"),
                    ("Host \uff41\uff4c\uff49\uff43\uff45.", "fullwidth letters"),
                    ("Host ali\ufe0fce.", "a variation selector"), ("Host ali\u180bce.", "a Mongolian selector"),
                    ("Host \u0430lice.", "a Cyrillic look-alike"), ("Host ali\u3164ce.", "a Hangul filler")):
    refused(f"{what} inside a name", shown, "a character outside the checker's own text", rs=[], names={"alice"})
passes("the checker's own non-ASCII character (an arrow) is written", "LICENSE \u2192 added.\n", rs=[], names=set())
for shown in ("Log at /System/Volumes/Data/Users/alice/x.", "WSL /mnt/c/Users/alice/x.", "Checked /var/home/alice/x."):
    refused(f"a home path after a letter: {shown.split()[-1][:12]}...", shown, "a home path", rs=[], names=set())
passes("the audited repository's own links and #N still pass",
       "See https://github.com/o/r/issues/6, https://github.com/o/r/pull/3#issuecomment-1 and (o/r#6).\n",
       rs=[], names=set())
# Markup inside a word, and a doubled slash, are read as GitHub shows them.
for shown, rule in (("Checked /Us**er**s/bob/x.", "a home path"), ("Checked /Users//bob/x.", "a home path"),
                    ("Checked /home//bob.", "a home path"), ("Checked ali**c**e.", "this machine's user, host, account or folder name"),
                    ("Checked a**lice**.", "this machine's user, host, account or folder name"), ("Moved from x/**y**#3.", "another repository's slug"),
                    ("Moved from x*/*y#3.", "another repository's slug"), ("From github.com/**x/y**.", "another repository's slug"),
                    ("Checked ~/*.", "a home path"), ("Checked /Users/_/x.", "a home path")):
    refused(f"markup or a doubled slash inside: {shown[8:24]!r}", shown, rule, rs=[], names={"alice"})
passes("the audited repository's own link still passes as shown", "See **https://github.com/o/r/pull/3** and *o/r#4*.\n",
       rs=[], names=set())
# Every rule that matches a name, a path or a value uses the shared boundary:
# each lookaround in every WRITE_* pattern and in write_refusals is WRITE_LEFT,
# WRITE_RIGHT, or one named here with why. A new rule with its own boundary
# fails this test until it uses the shared one or is named here.
import inspect, re as _re
OWN = {
    "a token prefix": {r"(?<![A-Za-z0-9])"},       # a format, not a name
    "WRITE_URL": {r"(?<![:/\w])"},                  # where a protocol-relative link starts
    "WRITE_SLUG": {r"(?=[#!]\d|@[0-9a-f]{7})"},     # what follows a slug, not its boundary
    "a link outside the audited repository": {r"(?=\S)"},   # a scheme followed by its link
}
look = _re.compile(r"\(\?<?[!=](?:[^()]|\([^()]*\))*\)")


def odd_boundaries():
    pats = {name: rx.pattern for name, rx in fc.WRITE_RULES}
    pats["WRITE_URL"], pats["WRITE_SLUG"] = fc.WRITE_URL.pattern, fc.WRITE_SLUG.pattern
    pats["write_refusals"] = inspect.getsource(fc.write_refusals)
    out = {}
    for name, pat in pats.items():
        extra = set(look.findall(pat.replace(fc.WRITE_LEFT, "").replace(fc.WRITE_RIGHT, ""))) - OWN.get(name, set())
        if extra:
            out[name] = sorted(extra)
    return out


odd = odd_boundaries()
src = inspect.getsource(fc.write_refusals)
if not odd and (fc.WRITE_LEFT, fc.WRITE_RIGHT) == (r"(?<![A-Za-z0-9-])", r"(?![A-Za-z0-9-])") \
        and fc.WRITE_LEFT in dict(fc.WRITE_RULES)["a home path"].pattern and fc.WRITE_SLUG.pattern.startswith(fc.WRITE_LEFT) \
        and src.count("WRITE_LEFT + re.escape(") == 3 and src.count(") + WRITE_RIGHT") == 3:
    ok("every rule that matches a name, a path or a value uses the one boundary")
else:
    bad(f"a rule uses another boundary: {odd}")
saved = fc.WRITE_RULES
fc.WRITE_RULES = saved + (("a planted rule", _re.compile(r"(?<![\w])name")),)
if "a planted rule" in odd_boundaries():
    ok("the boundary test catches a planted rule with its own lookbehind")
else:
    bad("the boundary test misses a planted rule")
fc.WRITE_RULES = saved

print(f"-- {passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
PY

#!/usr/bin/env bash
# Manifest invariants that `claude plugin validate` does not check: the pins,
# the dependency set, the catalog, and the skill frontmatter that makes
# "user only" and "read only" real instead of prose.
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 - "$root" <<'PY'
import json, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
market = json.loads((root / ".claude-plugin/marketplace.json").read_text())
plugin = json.loads((root / ".claude-plugin/plugin.json").read_text())
fails = 0

def check(cond, msg):
    global fails
    print(("  PASS  " if cond else "  FAIL  ") + msg)
    fails += 0 if cond else 1

entries = {p["name"]: p for p in market["plugins"]}
check("allowCrossMarketplaceDependenciesOn" not in market,
      "no allowCrossMarketplaceDependenciesOn: every dependency is in plinth's marketplace (#477, #481)")
check("userConfig" not in plugin, "plugin.json has no userConfig")
check(entries["plinth"]["source"] == "./", "plinth entry mounts the repository root")
check("version" not in entries["plinth"], "plinth entry carries no version; plugin.json is the single source")
# The marketplace manifest's own version and the plugin's move together, in a
# release only (scripts/make-release.sh, which also opens the CHANGELOG section).
check(market.get("version") == plugin["version"], f"marketplace.json version equals plugin.json version ({plugin['version']})")

deps = plugin["dependencies"]
names = [d["name"] if isinstance(d, dict) else d for d in deps]
check(names == ["mattpocock-skills", "frontend-design"],
      f"dependencies are exactly the default two: {names}")
check(all(isinstance(d, str) for d in deps), "every dependency resolves in plinth's marketplace, none cross-marketplace")
# Listed, not installed: in the catalog (so `claude plugin install <name>@plinth`
# resolves) and not a dependency. The default set runs no hook (#354);
# tests/install-smoke.sh reads each dependency's hook count once installed.
# mattpocock-skills-extra holds the skills #520 listed; ponytail-skills left the
# dependencies in #598. The full ponytail plugin (#1458) and last30days (#1460)
# were retired: no step of plinth's guidance named them.
listed = ["mattpocock-skills-extra", "ponytail-skills"]
for n in listed:
    check(n in entries and n not in names, f"{n} is in the catalog and not a dependency")
    check("Not installed by default" in entries.get(n, {}).get("description", ""),
          f"{n}: the catalog description says it is not installed by default")
plinth_says = entries["plinth"]["description"]
check("No hooks in the default set." in plinth_says and "hook" not in plinth_says.replace("No hooks in the default set.", "").lower(),
      "plinth entry: the description says the default set has no hooks, and names none")
# One tool per slot: frontend-design and taste-skill are never both listed (#68,
# from #149; #1082 made frontend-design the one).
# Impeccable, claude-security and sentry were listed in the arsenal with their own
# install lines and never were marketplace entries; #1460 took them off the list.
check(not ("frontend-design" in entries and "taste-skill" in entries), "frontend-design and taste-skill are never both listed")
for n in ("taste-skill", "impeccable", "claude-security", "sentry", "i-have-adhd", "playbook", "review"):
    check(n not in entries, f"no marketplace entry named {n}")

# Retired entries (#1229): the table in docs/reference/dependency-entries.md and
# the manifests say the same thing. A removed entry is a `renames` key mapped to
# null, and every such key is a removed row; Claude Code uninstalls it at the
# next session start because forceRemoveDeletedPlugins is on (measured on 2.1.326
# and the floor 2.1.274). A dropped dependency keeps its entry.
sys.path.insert(0, str(root / "scripts"))
import importlib.util
spec = importlib.util.spec_from_file_location("retired_entries", root / "scripts/retired-entries.py")
retired_mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(retired_mod)
try:
    retired = retired_mod.rows((root / "docs/reference/dependency-entries.md").read_text())
except ValueError as e:
    retired = None
    check(False, f"the Retired entries table reads: {e}")
if retired is not None:
    removed = {r["name"] for r in retired if r["kind"] == "removed"}
    dropped = {r["name"] for r in retired if r["kind"] == "dropped"}
    renames = market.get("renames", {})
    check(isinstance(renames, dict) and all(v is None for v in renames.values()),
          "renames maps every name to null: a removed entry, never a rename to another plugin (#468)")
    check(set(renames) == removed,
          f"renames' keys are the table's removed entries: renames {sorted(renames)}, table {sorted(removed)}")
    check(market.get("forceRemoveDeletedPlugins") is True,
          "forceRemoveDeletedPlugins is on: a removed entry is uninstalled at the next session start (#1229)")
    check(not (removed & set(entries)), f"no removed entry is in plugins: {sorted(removed & set(entries))}")
    check(not (dropped & set(names)), f"no dropped dependency is in plugin.json's dependencies: {sorted(dropped & set(names))}")
    for r in retired:
        want = f"claude plugin uninstall {r['name']}@plinth" if r["kind"] == "removed" else "claude plugin prune"
        check(r["command"] == want, f"{r['name']}: the command an installed user runs is `{want}`")
        check(r["replaced"] == "-" or r["replaced"] in entries,
              f"{r['name']}: what replaced it, {r['replaced']}, is an entry")

pinned = {n: p["source"].get("sha") for n, p in entries.items() if isinstance(p["source"], dict)}
for n, sha in pinned.items():
    check(bool(re.fullmatch(r"[0-9a-f]{40}", sha or "")), f"{n} is pinned to a full commit SHA")
notice = (root / "NOTICE").read_text()
check(all(sha in notice for sha in pinned.values()), "NOTICE records every pinned SHA")

# One ponytail skill, listed (#468, #598): the mode, its review and the rest
# stay in the full plugin upstream, which plinth no longer lists (#1458). The
# entry keeps its name and
# narrows its skills: `claude plugin update` does not install a renamed
# dependency, and leaves the old name installed and failing (measured for #468).
# The entry stays after it left the dependencies, in this release and every
# later one: removed, it leaves an install that never ran `claude plugin prune`
# failing ("not found in marketplace plinth"), and prune then refuses (#594).
check("ponytail-skills" in entries,
      "ponytail-skills stays in the catalog: removing it leaves an unpruned install failing (#594, #598)")
ponytail_skills = entries.get("ponytail-skills", {"source": {}})
check("ponytail-audit" not in entries, "no marketplace entry named ponytail-audit: the dependency is narrowed, not renamed")
check(ponytail_skills.get("strict") is False and ponytail_skills.get("skills") == ["./ponytail-audit"], "ponytail-skills: strict false, the one skill ./ponytail-audit")
check(ponytail_skills["source"].get("source") == "git-subdir" and ponytail_skills["source"].get("path") == "skills", "ponytail-skills mounts skills/ only; hooks stay outside")
# Held before v5 on purpose (#711, #715): v5 rewrote /ponytail-audit from an
# over-engineering audit into a full quality audit that repeats the review step.
# The pin is held here, whole: v4.13.0, the last release before v5 (#1458). Any
# other commit fails, a v5 one included, until this line changes in the same
# pull request, which then says why. The description and the arsenal row name
# the pin they describe, so a raise that does not rewrite both fails too.
ponytail_held = "08e952d7a8057a57ce561ff1330d093fd92eec67"  # ponytail v4.13.0
check(ponytail_skills["source"].get("sha") == ponytail_held,
      f"ponytail-skills is pinned to {ponytail_held} (v4.13.0, the last pre-v5 release); "
      f"the entry holds {ponytail_skills['source'].get('sha')}")
held = ponytail_held
arsenal_row = re.search(r"^\| `ponytail-skills` \|.*$", (root / "skills/arsenal/listed.md").read_text(), re.M)
for where, text in (("catalog description", ponytail_skills.get("description", "")),
                    ("arsenal row", arsenal_row.group(0) if arsenal_row else "")):
    check(held in text and "pre-v5" in text and "over-engineering" in text,
          f"ponytail-skills {where} names the pin it describes ({held}), the pre-v5 hold and the over-engineering audit")

# Anthropic's frontend-design, the one page-design skill by default (#1082):
# the official directory's plugin folder, its skills/ mounted below its
# plugin.json, the one skill exposed, and no hooks said.
fd = entries["frontend-design"]
check(fd["source"].get("source") == "git-subdir" and fd["source"].get("url") == "https://github.com/anthropics/claude-plugins-official.git"
      and fd["source"].get("path") == "plugins/frontend-design/skills",
      "frontend-design: git-subdir of claude-plugins-official, plugins/frontend-design/skills")
check(fd.get("strict") is False and fd.get("skills") == ["./frontend-design"], "frontend-design: strict false, the one skill ./frontend-design")
check("One frontend-design skill" in fd["description"] and "No hooks" in fd["description"], "frontend-design description names the one skill and No hooks")

# 15 of mattpocock/skills' 27 by default (#520, #704, #714); 6 more are listed in
# mattpocock-skills-extra and six are in neither (#475, #714). Moved from
# claude-plugins-official under the same name and pinned here (#477): an
# installed copy then needs `claude plugin install plinth@plinth` and
# `claude plugin prune` once, which tests/install-smoke.sh runs on the upgrade path.
matt = entries["mattpocock-skills"]
extra = entries["mattpocock-skills-extra"]
leaving = {"setup-matt-pocock-skills", "grill-me", "teach", "to-questionnaire", "implement-spec", "pr",
           "resolving-merge-conflicts"}
kept = {"implement", "tdd", "code-review", "codebase-design", "triage", "grilling", "domain-modeling", "diagnosing-bugs",
        "to-spec", "to-tickets", "wayfinder", "improve-codebase-architecture", "handoff", "retro", "writing-for-agents"}
matt_skills = [s.rsplit("/", 1)[1] for s in matt.get("skills", [])]
extra_skills = [s.rsplit("/", 1)[1] for s in extra.get("skills", [])]
check(matt.get("strict") is False and set(matt_skills) == kept and len(matt_skills) == 15,
      f"mattpocock-skills: strict false, exactly the eight #520 kept, the five #704 added and the two #714 added: {sorted(matt_skills)}")
check(extra.get("strict") is False and len(extra_skills) == 6 and not (set(extra_skills) & (kept | leaving)),
      f"mattpocock-skills-extra: strict false, 6 skills, none installed by default or left out: {sorted(extra_skills)}")
# One pin for both entries: a pull request that raises one raises the other, so
# the listed skills never come from a different upstream commit than the default ones.
check(extra["source"] == matt["source"], "mattpocock-skills-extra has the same source as mattpocock-skills (git-subdir, url, path, sha)")
check(matt["source"]["source"] == "git-subdir" and matt["source"]["path"] == "skills",
      "mattpocock-skills mounts skills/ only, below the upstream plugin.json")
check(all(re.fullmatch(r"\./(engineering|productivity)/[a-z-]+", s) for s in matt.get("skills", []) + extra.get("skills", [])),
      "mattpocock-skills and -extra: every skill is under engineering/ or productivity/")

skills = sorted(d.name for d in (root / "skills").iterdir() if d.is_dir())
check(skills == ["adopt", "arsenal", "floor-check", "guide", "new-project", "template-update"],
      f"plinth skills are adopt, arsenal, floor-check, guide, new-project, template-update: {skills}")
# The catalog description is what `/plugin` shows before install (#752): it
# names exactly the skills under skills/, no more and no fewer.
said = re.match(r"Skills: ([a-z0-9, -]+)\. ", plinth_says)
said = sorted(s.strip() for s in said.group(1).split(",")) if said else []
check(said == skills, f"plinth entry: the description's 'Skills:' list is the directories under skills/: {said}")

def frontmatter(name):
    text = (root / "skills" / name / "SKILL.md").read_text()
    return text.split("---", 2)[1]

fm = frontmatter("new-project")
check("disable-model-invocation: true" in fm, "new-project: user-invoked only (it creates and deletes repositories)")
fm = frontmatter("adopt")
check("disable-model-invocation: true" in fm, "adopt: user-invoked only (it writes a branch and opens a pull request)")
fm = frontmatter("template-update")
check("disable-model-invocation: true" in fm, "template-update: user-invoked only (it pushes a branch and opens a pull request)")
fm = frontmatter("guide")
check("disable-model-invocation: true" in fm, "guide: user-invoked only (it adds nothing to the skill listing, #710)")
fm = frontmatter("floor-check")
line = re.search(r"^disallowed-tools:(.*)$", fm, re.M)
check(line is not None and all(t in line.group(1) for t in ("Edit", "Write", "NotebookEdit")),
      "floor-check: Edit, Write and NotebookEdit are actually removed (Bash stays; the skill needs gh)")
check(re.search(r"^allowed-tools:", fm, re.M) is None, "floor-check: allowed-tools is not mistaken for a lock (it unlocks)")
fm = frontmatter("arsenal")
check("disable-model-invocation" not in fm, "arsenal: the model may open the catalog on its own")
# Where each one lives is said in three places (the catalog descriptions above,
# the arsenal's two tables, in installed.md and listed.md beside its SKILL.md,
# and the README's default-set paragraph); they follow the dependency list, so
# a plugin moved in one is moved in all.
installed = (root / "skills/arsenal/installed.md").read_text()
not_installed = (root / "skills/arsenal/listed.md").read_text()
def rows(text):
    return re.findall(r"^\| `([^`]+)` \|", text, re.M)
check(rows(installed) == names, f"arsenal: 'Installed by default' lists exactly the dependencies: {rows(installed)}")
check(rows(not_installed) == listed,
      f"arsenal: 'Listed, not installed' lists exactly the catalog's listed entries: {rows(not_installed)}")
# Every row of the table is read: a row in another shape (no backticks, a link,
# extra spaces) would escape the check above and the one below (review on #1460).
body_rows = [l for l in not_installed.splitlines() if l.startswith("|") and not re.match(r"^\| *(Plugin|-+) *\|", l)]
odd_rows = [l[:40] for l in body_rows if not re.match(r"^\| `[^`]+` \|", l)]
check(len(body_rows) == len(rows(not_installed)),
      f"arsenal: every row of 'Listed, not installed' starts | `name` |: {odd_rows}")
# The tools #1460 took off the list are not named as something to install.
for n, line in (("last30days", "claude plugin install last30days@plinth"), ("impeccable", "npx impeccable install"),
                ("claude-security", "claude plugin install claude-security@"), ("sentry", "claude plugin install sentry@")):
    check(line not in " ".join(not_installed.split()) and line not in " ".join((root / "README.md").read_text().split()),
          f"{n}: no install line in the arsenal's list or the README (#1460)")
# A step names it (#1460): a tool is listed, in the arsenal's table or as a
# marketplace entry that is not a dependency, only when a step of plinth's
# guidance names it. "The steps" are the rows of the arsenal's stage table (its
# `|` lines, not the catalog lines under it), skills/guide, scripts/guide-state.sh
# and run-a-project.md from "## The loop" to "## What you type" (not its
# pointer to the list). "Names it" is one of the tool's skills, or for an entry
# with no skills list its own name, as `/name` or `name` in backticks.
arsenal_skill = (root / "skills/arsenal/SKILL.md").read_text()
steps = "\n".join(l for l in arsenal_skill.splitlines() if l.startswith("|"))
steps += "".join("\n" + f.read_text() for f in sorted((root / "skills/guide").glob("*.md")))
steps += "\n" + (root / "scripts/guide-state.sh").read_text()
loop = re.search(r"^## The loop\n.*?(?=^## What you type)", (root / "docs/how-to/run-a-project.md").read_text(), re.M | re.S)
check(loop is not None, "run-a-project.md: the loop is read, from '## The loop' to '## What you type'")
steps += "\n" + (loop.group(0) if loop else "")
def named_by_a_step(tool):
    e = entries.get(tool, {})
    words = [s.rsplit("/", 1)[1] for s in e.get("skills", [])] or [tool]
    return [w for w in words if re.search(r"(?:`|`/|(?<![\w-])/)" + re.escape(w) + r"(?![\w-])", steps)]
for tool in dict.fromkeys(rows(not_installed) + [n for n in entries if n != "plinth" and n not in names]):
    check(bool(named_by_a_step(tool)), f"{tool} is listed, so a step of plinth's guidance names it or one of its skills (#1460)")
check(all(f"claude plugin install {n}@plinth" in " ".join(not_installed.split()) for n in listed),
      "arsenal gives the install line of each catalog entry")
readme = (root / "README.md").read_text()
para = re.search(r"^Installed with plinth as dependencies.*?(?=\n\n)", readme, re.M | re.S)
default_part, _, listed_part = (para.group(0) if para else "").partition("Listed but not installed")
def linked(text):
    return re.findall(r"\[([a-z0-9-]+)\]\(https://github\.com/", text)
check(sorted(linked(default_part)) == sorted(names),
      f"README: the default-set sentence links exactly the dependencies: {linked(default_part)}")
check(all(f"claude plugin install {n}@plinth" in " ".join(listed_part.split()) for n in listed),
      "README: each catalog entry is under 'Listed but not installed', with its install line")
check("default set runs no hook" in " ".join(readme.split()), "README says the default set runs no hook")

print(f"-- {fails} failed")
sys.exit(1 if fails else 0)
PY

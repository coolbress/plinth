"""floor-check: Shared constants and helpers: git, paths, the template's lists.

Moved from scripts/floor-check.py (#1521); that file is the entry every caller names."""
from __future__ import annotations

import os
from pathlib import Path

# Archetypes whose floor includes a container image and a `.env.example`.
# Must agree with the `_exclude` conditions in the template's copier.yml;
# tests/archetype-single-source.sh checks that.
CONDITIONAL_ARCHETYPES = ("backend", "data-ml", "web")
# A service archetype's ci.yml carries one check python-ci.yml does not: `image`,
# a plain job that builds and runs the container (#127). Not a line in
# ruleset.json: applied by hand, that file is the wall every archetype reports
# to. The door asks this file for the archetype's ruleset (--print-ruleset) and
# the expectation below adds the same name, so the two cannot disagree. It comes
# from the same app as the nine (their integration_id), not a second literal.
IMAGE_CHECK = "image"
# The checks python-ci.yml runs for the web archetype alone, with its `web`
# input (#614); the door's ruleset adds them for that archetype.
WEB_CHECKS = ("ci / migrations", "ci / deploy-check")
# The archetypes whose floor includes publishing on a version tag through
# plinth-template's .github/workflows/release.yml, on GitHub: a package to
# PyPI (#703), a backend's image to GHCR (#706), a data-ml project's model,
# metrics and card to a GitHub Release (#716). What each publishes, where,
# the template release that adds the file, and what the run pushes with in
# place of a stored secret.
PACKAGE_ARCHETYPES = ("cli", "library")
RELEASE_WORKFLOW = ".github/workflows/release.yml"
RELEASES = {
    "cli": ("this package to PyPI", "1.29.0", "Trusted Publishing needs none"),
    "library": ("this package to PyPI", "1.29.0", "Trusted Publishing needs none"),
    "backend": ("this image to GHCR", "1.30.0", "the run's own token pushes the image"),
    "data-ml": ("this model to a GitHub Release", "1.31.0", "the run's own token makes the release"),
}
# What a data-ml release must never upload: formats that run code when loaded.
PICKLE_SUFFIXES = (".pkl", ".pickle", ".joblib", ".pt")
# GitLab's name for the same job: `image` is a GitLab CI keyword (plinth-template v1.13.0).
GITLAB_IMAGE_JOB = "docker-image"
# The GitLab pipeline beside this script; its floor-check job holds the include rule (#543).
GITLAB_PIPELINE = Path(__file__).resolve().parent.parent.parent / "gitlab" / "python-ci.yml"

# This repository's own identity, as consumer workflows pin it (#219): the
# `uses:` lines that call plinth's reusable workflows.
PLINTH_REPO = "coolbress/plinth"
# The short list #219's drift item shows a diff for, alongside the bare list
# of what else changed, by the rendered name: each one's source under
# template/ is that name or that name with .jinja (#969).
TEMPLATE_DRIFT_DIFF_FILES = ("AGENTS.md", "CONTRIBUTING.md", ".gitignore")

SKIP_DIRS = {".git", ".venv", "node_modules", ".plinth-ci", ".smoke", ".scratch", "dist"}
# What GitHub accepts under .github/ISSUE_TEMPLATE: forms in either YAML
# spelling, and the legacy Markdown templates it still renders. `config.yml`
# is the folder's configuration, not a form.
FORM_SUFFIXES = {".yml", ".yaml", ".md"}
CONFIG_NAMES = {"config.yml", "config.yaml"}

UNREADABLE = "[cannot be read here]"
LEFT_TO_SKILL = "; left to /plinth:floor-check"
# The one next action a FAIL or WARN carries where CI shows it (#837); python-ci.yml's
# floor-check step has the same words. Empty for a person's run, which is the skill.
# At the plinth commit ci / floor-check fetched this from (job.workflow_sha); main run by hand.
REPORT = f"https://github.com/coolbress/plinth/blob/{(os.environ.get('PLINTH_SHA') or 'main')[:12]}/skills/floor-check/SKILL.md#report"
NEXT_ACTION = f"run /plinth:floor-check, which writes the fix for each item: {REPORT}"
next_action = ""
# "json" (--format json): the run is printed once, as one JSON document, at
# the end; nothing else goes to stdout.
out_format = "text"
# The SKIP's next action; a line the job annotates stays within 300 characters
# (the report beside it has the whole text).
SKIP_NEXT = f"; run /plinth:floor-check where it can read this: {REPORT}"

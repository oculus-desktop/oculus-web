#!/bin/sh
# Oculus Web is Vala, so GNOME Web's changes can no longer be merged (ADR 0040). This lists the upstream commits
# since the last review, to be ported by hand where they matter. After reviewing, put the newest one in
# scripts/upstream-reviewed and commit that.
set -eu
cd "$(dirname "$0")/.."
git remote get-url upstream >/dev/null 2>&1 || git remote add upstream https://gitlab.gnome.org/GNOME/epiphany.git
git fetch --quiet upstream main
since=$(cat scripts/upstream-reviewed)
# Code only; translations, news and CI do not apply here
git log --reverse --date=short --format='%h %ad %s' "$since..upstream/main" -- src lib embed data third-party

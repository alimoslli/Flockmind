#!/usr/bin/env bash
# This repository's own Flockmind reporter, so a chat working on Flockmind shows up as a bird too. The plug-in steps
# aside wherever a project has this file, so nothing is reported twice. Same rules as plugin/hooks/report.sh: one short
# line about the kind of work, never a message, a command or a file's contents; in the background, never blocks a step.
command -v node >/dev/null 2>&1 || exit 0
input=$(cat 2>/dev/null)
root="$(cd "$(dirname "$0")/../.." && pwd)"
[ -f "$root/plugin/hooks/report.mjs" ] || exit 0
limit=""; command -v timeout >/dev/null 2>&1 && limit="timeout 15"
( printf '%s' "$input" | NODE_USE_ENV_PROXY=1 NODE_NO_WARNINGS=1 $limit node "$root/plugin/hooks/report.mjs" >/dev/null 2>&1 & ) >/dev/null 2>&1
exit 0

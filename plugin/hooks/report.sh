#!/usr/bin/env bash
# Perch reporter. On a new message, before each step, when a task or helper finishes, when the agent needs you and at
# the end of a turn, it tells Perch in one short line what this agent is doing (report.mjs).
# It never sends a message, a command or a file's contents.
# It runs in the background, so a step never waits on it, and it can never block or fail a step or a turn.
# A project with its own Perch reporter (LifeFlow has one) already reports, so the plug-in stays quiet there.
[ -n "$CLAUDE_PROJECT_DIR" ] && [ -f "$CLAUDE_PROJECT_DIR/.claude/hooks/perch-report.sh" ] && exit 0
command -v node >/dev/null 2>&1 || exit 0
input=$(cat 2>/dev/null)
here="$(cd "$(dirname "$0")" && pwd)"
# Node's fetch only goes through a cloud session's proxy (which can add the Perch key) with NODE_USE_ENV_PROXY=1.
# macOS has no timeout command; report.mjs gives up on its own after 8 seconds there.
limit=""; command -v timeout >/dev/null 2>&1 && limit="timeout 15"
( printf '%s' "$input" | NODE_USE_ENV_PROXY=1 NODE_NO_WARNINGS=1 $limit node "$here/report.mjs" >/dev/null 2>&1 & ) >/dev/null 2>&1
exit 0

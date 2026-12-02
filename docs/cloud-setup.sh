# Flockmind for cloud chats with more than one repository.
# A chat with several repositories runs from the folder that holds them, so it never loads a repository's own hooks
# and its bird would never hear from it. This gives that folder the reporter from whichever checkout has one.
# Paste it as the setup script of each cloud environment you use (Settings, Environments). It never fails a start.
(
  set +e
  [ -e .claude/settings.json ] && exit 0
  here="$PWD"; run=""; note=""
  if [ -f LIfeFlow/scripts/perch-report.mjs ]; then
    run="CLAUDE_PROJECT_DIR='$here/LIfeFlow' bash '$here/LIfeFlow/.claude/hooks/perch-report.sh'"
    note="$here/LIfeFlow/.claude/hooks/perch-in-short.txt"
  else
    for repo in Flockmind perch Perch; do
      if [ -f "$repo/plugin/hooks/report.mjs" ]; then
        run="bash '$here/$repo/.claude/hooks/perch-report.sh'"
        note="$here/$repo/plugin/hooks/in-short.txt"
        break
      fi
    done
  fi
  [ -n "$run" ] || exit 0
  mkdir -p .claude
  RUN="$run" NOTE="$note" python3 -c '
import json, os
run, note = os.environ["RUN"], os.environ["NOTE"]
def on(cmd, matcher=None):
    entry = {"hooks": [{"type": "command", "command": cmd}]}
    if matcher: entry["matcher"] = matcher
    return [entry]
hooks = {e: on(run) for e in ["UserPromptSubmit", "PreToolUse", "Stop", "SubagentStart", "SubagentStop", "Notification", "StopFailure"]}
hooks["PostToolUse"] = on(run, "TaskUpdate|TodoWrite")
hooks["SessionStart"] = on("cat \"%s\" 2>/dev/null; true" % note)
print(json.dumps({"hooks": hooks}, indent=2))
' > .claude/settings.json.tmp && mv .claude/settings.json.tmp .claude/settings.json
) || true

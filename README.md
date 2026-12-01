# Perch

See your AI agents as birds. Read only: Perch looks, and never sends anything to an agent.

## Perch for Mac

A bird that sits by your cursor (or at the top of your screen) and shows what Claude Code is doing on this Mac.

- A finished task is an egg.
- A helper is a small copy of the bird.
- While Claude thinks, the bird keeps itself busy.
- Opening Perch shows the control center: every agent as a bird, in a few plain words.
- Drag the bird anywhere and it stays there. Click it to open the control center.
- With the Accessibility permission it knows which AI chat is in front and stands for that one.

Get it from the Releases page: download `Perch.zip`, open it, drag Perch to Applications.
The first time, macOS asks you to allow it: System Settings, Privacy & Security, Open Anyway.

It needs no permissions. It reads the session files Claude Code already keeps in `~/.claude/projects`.

Build it yourself on a Mac: `./mac/build.sh`

## The Perch plug-in (Claude Code)

Each chat tells Perch what it is doing: working, a finished task (an egg), a helper out, needs your OK, done.
It never sends a message, a command, a path or a file's contents.

- **Every chat at once:** add `perch-plugin.zip` (from Releases) at claude.ai → Customize → Plugins. New chats load it.
- **On your Mac:** it reads the key you saved in Perch for Mac (gear, Live reports). It needs Node installed.
- **Cloud chats:** the chat's environment needs a network secret for `perch-ali-b745.vercel.app` (the Perch key).
  Without it, that environment can't reach Perch and the plug-in stays quiet.
- A project with its own reporter (`.claude/hooks/perch-report.sh`) already reports, so the plug-in stays quiet there.

Or from the terminal: `claude plugin marketplace add alimoslli/Perch` then `claude plugin install perch@perch`.

# Flockmind

**Your AI agents, as a little flock of birds on your Mac.**

Every chat you have with Claude Code, Codex, Cursor or Gemini CLI gets its own pixel bird. The birds live in a small home on the
edge of your screen, so you can look away while they work:

- **Working birds sit on the perch.** Point at one and it holds up a label saying what its chat is doing ("Writing the
  plan"); the bird of the chat you have open always shows its own.
- **When you hit your usage limit**, that bird plays dead on its back until the limit lifts, and Flockmind warns you at
  80% and 95% before you get there (turn on **Usage limit** under Your AI).
- **A bird flies to you when a chat needs you.** Tap it and Flockmind takes you straight to that chat.
- **Finished tasks are eggs** that fly into the home. Your 100th one hatches the rarest bird.
- **The Flockmind window** (click the home) lists every chat: what needs you, what's working, what got done today.

Flockmind only reads what each app says it is doing. It never sees your messages, your code or your files, and it never
sends anything to an agent.

## Get it (2 minutes)

1. Download **Flockmind.zip** from [the latest release](../../releases/latest) (under
   **Assets**). Open the zip in your Downloads and drag **Flockmind** into **Applications**.
2. Open Flockmind. The first time, your Mac says Apple could not check it, because Flockmind isn't from the App Store
   yet: click **Done**. Then open **System Settings → Privacy & Security**, scroll down to "Flockmind was blocked",
   click **Open Anyway** and enter your Mac's password. Your Mac only asks this once.
3. Flockmind shows a short welcome, three steps:
   - **Meet your flock:** pick a home for your birds.
   - **Connect your AI:** tap **Add the plug-in** for Claude Code (it copies one line: paste it into Terminal and press
     Return), or **Connect** next to Codex, Cursor or Gemini CLI.
   - **Know which chat you're in** (optional): tap **Allow**, then turn on **Flockmind** in **System Settings →
     Privacy & Security → Accessibility**. This lets the bird of the chat you have open sit with you.
4. Click **Start**. Your birds' home appears on the edge of your screen.

Flockmind keeps itself up to date. The version is in the menu under the little bird at the top of your screen.
The Claude Code plug-in updates through Claude Code instead, so turn on its auto-update once: in Claude Code type
`/plugin`, open **Marketplaces**, choose **perch** (Flockmind's old name) and turn auto-update on. Until you do,
Flockmind tells you when the plug-in has an update and copies the one line that gets it.

## Connecting your AI

| App | What to do | What you'll see |
| --- | --- | --- |
| **Claude Code** on your Mac | Nothing. Chats show up by themselves. For tasks, helpers and "needs you", tap **Add the plug-in** in Flockmind (it copies one Terminal line). | Every chat, its steps, eggs for finished to-dos, a bird that flies over when it asks you something |
| **Codex** (app, terminal or editor) | Tap **Connect**, then trust Flockmind once in Codex (it asks you to review every new hook). In Codex in Terminal that's `/hooks`. | Every chat, its steps, an egg per finished turn, a bird when it needs your OK |
| **Cursor** | Tap **Connect**, then start a new chat in Cursor. | Every chat, its steps and an egg per finished turn |
| **Gemini CLI** | Tap **Connect**, then start a new Gemini session in Terminal. | Every session, its steps, eggs for finished to-dos, a bird when it asks you something or needs your OK |
| **Claude Code in the cloud** (claude.ai/code) | Optional, about 5 minutes. See [Cloud chats](#cloud-chats). | The same as on your Mac |

Connecting Codex, Cursor or Gemini CLI only adds Flockmind's own lines to `~/.codex/hooks.json`, `~/.cursor/hooks.json` or `~/.gemini/settings.json`. Anything
else in those files stays, and a copy of the file as it was is saved next to it (`.before-perch`). Flockmind adds only the
kinds of hooks that can't block or approve anything.

**ChatGPT:** not yet. It has no way to tell another app what it's doing.

## Cloud chats

Chats on claude.ai/code run on Anthropic's computers, not your Mac, so they need a small relay to reach Flockmind. You make
your own, free, and only you have its key.

1. In Flockmind: **Settings → Cloud chats → Deploy to Vercel**. Vercel asks for a fingerprint: click **copy it here** in
   Flockmind and paste it. Vercel gives your relay an address like `https://flockmind-relay-you.vercel.app`.
2. Paste that address into Flockmind and click **Save**.
3. In claude.ai: **Customize → Plugins**, add the Flockmind plug-in (`perch-plugin.zip` from the latest release).
4. In each cloud environment you use (claude.ai/code → environment settings):
   - a **variable** `PERCH_URL` = your relay's address,
   - a **network secret** (called "API credentials" in older apps) for your relay's host: a Bearer token sent in the
     `Authorization` header, whose value is your key (Flockmind → Cloud chats → **copy key**).

5. Recommended: in your relay's Vercel project, **Storage → Create → Blob** (private) and connect it. Vercel runs your
   relay as several copies at once; with a Blob store they share one memory, so a report never lands in a copy your Mac
   doesn't read. Without one it still works, but a report can now and then arrive late.
6. If a repository reports through its own hook instead of the plug-in (this one does, in `.claude/`): a chat with more
   than one repository runs from the folder that holds them and doesn't load any repository's hooks. Paste
   [`docs/cloud-setup.sh`](docs/cloud-setup.sh) as that environment's **setup script** and those chats report too.

The relay keeps only the last report from each chat (in that private Blob store, or in memory without one), and only its
fingerprint of your key.

## Privacy

What a report holds: the chat's name, its state (working, needs you, done), one short line about the kind of work
("Writing code", or a command's own one-line description), the task it's on from its own to-do list, counts, and
times. Never what you or the agent wrote, a command, a file's name or a path. On your Mac, reports go into
`~/Library/Application Support/Perch/agents` and never leave it. The only thing Flockmind asks for online is a newer
version of itself (from this page), plus your own relay if you set up cloud chats.

## For developers

- `mac/`: the Mac app (Swift, no Xcode project). `./mac/build.sh` builds it with Apple's command line tools.
- `plugin/`: the Claude Code plug-in (`node --test plugin/hooks/report.test.mjs`).
- `server/`: the relay for cloud chats (one Vercel function).
- `docs/developer-account.md`: switching to Apple-notarized builds.

Install the plug-in from a terminal: `claude plugin marketplace add alimoslli/Perch` then
`claude plugin install perch@perch`.

## Shortcuts

- **Option+X**: Murmuration. The whole flock comes out and follows your pointer; Option+X again sends them home.
- **Taken, never claimed by Flockmind:** Option+Z (the owner's LifeFlow skyling) and Option+M (Wispr Flow, the owner's note taker).

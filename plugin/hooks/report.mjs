#!/usr/bin/env node
// Perch reporter: what this agent is doing, in one short line, sent to your Perch.
//
// What is sent: the agent's id, its state (working, needs you, done), a short step line, how many tasks it has
// finished and the names of the last few (from its own to-do list, or a helper's job), how many helpers are out,
// and times. The step line is a file's NAME, a command's own one-line
// description, or a fixed phrase. Never a message, a command, a file's contents, or a path.
//
// It needs no packages. It never throws and never prints: a failure just means one report is missed.
import { createReadStream, existsSync, mkdirSync, readdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { createInterface } from 'node:readline'
import { homedir, tmpdir } from 'node:os'
import { basename, dirname, join } from 'node:path'

/** This plug-in's version, the same as .claude-plugin/plugin.json (a test checks). Reports on a Mac carry it, so
 *  Flockmind can tell you when your plug-in is older than the app expects and show the line that updates it. */
export const PLUGIN_VERSION = '0.5.0'

const STEP_EVERY_MS = 15_000
/** How often the chat's name is looked up again (a chat can be renamed). */
const TITLE_EVERY_MS = 10 * 60_000
/** Perch for Mac's own folder. A chat on the same Mac reports straight into it: no key, no server, nothing online. */
export const MAC_HOME = join(homedir(), 'Library', 'Application Support', 'Perch')
/** Where Perch for Mac keeps the key for cloud chats. */
const MAC_KEY = join(MAC_HOME, 'key')

/** Where to report a cloud chat (your relay, PERCH_URL), or null. */
export function perchUrl(env) {
  const base = String(env.PERCH_URL || '').replace(/\/+$/, '')
  return /^https:\/\//.test(base) ? base : null
}

/** On a Mac with Perch installed, the folder to report into; else null. */
export function macFolder(platform = process.platform, exists = existsSync) {
  return platform === 'darwin' && exists(MAC_HOME) ? join(MAC_HOME, 'agents') : null
}

/** Writes the report into Perch for Mac's folder in one step, so Perch never reads half a file. */
export function writeLocal(folder, body) {
  mkdirSync(folder, { recursive: true, mode: 0o700 })
  const file = join(folder, body.id.replace(/[^A-Za-z0-9_.-]/g, '_') + '.json')
  writeFileSync(file + '.tmp', JSON.stringify(body), { mode: 0o600 })
  renameSync(file + '.tmp', file)
}

/** The key to send. In a cloud chat the key is added on the way out, so none is kept here. On a Mac it is the one
 *  saved in Perch for Mac (or PERCH_KEY). Anywhere else without a key there is nothing to send. */
export function perchKey(env, readMacKey = () => readFileSync(MAC_KEY, 'utf8')) {
  if (env.PERCH_KEY) return env.PERCH_KEY.trim()
  if (env.CLAUDE_CODE_REMOTE_SDK_URL || env.CLAUDE_CODE_REMOTE) return 'added-on-the-way-out'
  try { return readMacKey().trim() || null } catch { return null }
}

/** One step, said the way a person would: what kind of work, never a file's name or a command. */
export function stepLine(tool, input = {}) {
  const kind = p => {
    const ext = typeof p === 'string' ? (p.split('.').pop() ?? '').toLowerCase() : ''
    if (['png', 'jpg', 'jpeg', 'gif', 'webp', 'heic', 'svg'].includes(ext)) return 'picture'
    if (['pdf', 'docx', 'doc', 'pptx', 'xlsx', 'csv'].includes(ext)) return 'document'
    if (['md', 'txt', 'rst'].includes(ext)) return 'notes'
    if (['mp4', 'mov', 'mp3', 'wav', 'm4a'].includes(ext)) return 'media'
    return 'code'
  }
  switch (tool) {
    case 'Read': return { picture: 'Looking at a picture', document: 'Reading a document', notes: 'Reading notes', media: 'Checking a recording', code: 'Reading the code' }[kind(input.file_path)]
    case 'Edit': case 'MultiEdit': case 'Write': case 'NotebookEdit': return { picture: 'Making a picture', document: 'Writing a document', notes: 'Writing notes', media: 'Editing a recording', code: 'Writing code' }[kind(input.file_path ?? input.notebook_path)]
    case 'Bash': return typeof input.description === 'string' && input.description ? clean(input.description) : 'Running a command'
    case 'Grep': case 'Glob': return 'Searching the code'
    case 'WebSearch': return 'Researching online'
    case 'WebFetch': return 'Reading a web page'
    case 'Agent': case 'Task': return input.description ? `Sent a helper: ${short(input.description)}` : 'Sent a helper'
    case 'Skill': return 'Following a playbook'
    case 'TaskCreate': case 'TaskUpdate': case 'TodoWrite': return 'Planning the next steps'
    default: return typeof tool === 'string' && tool.startsWith('mcp__') ? `Using ${tool.split('__')[1]?.replace(/_/g, ' ') ?? 'a connector'}` : 'Working'
  }
}

/** A task or helper name, cleaned and kept short. */
const short = text => clean(String(text ?? '')).slice(0, 60)

/** Keeps track of the chat's own to-do list and the jobs it gave its helpers: the most telling words it has. */
export function notePlan(n, tool, input = {}) {
  const tasks = { ...(n.tasks ?? {}) }
  if (tool === 'TaskCreate') {
    n.made = (n.made ?? 0) + 1
    tasks[String(n.made)] = short(input.activeForm || input.subject)
  }
  if (tool === 'TaskUpdate') {
    const id = String(input.taskId ?? '')
    if (input.activeForm || input.subject) tasks[id] = short(input.activeForm || input.subject)
    if (input.status === 'in_progress' && tasks[id]) { n.task = tasks[id]; n.taskId = id }
    if ((input.status === 'completed' || input.status === 'deleted') && n.taskId === id) { n.task = ''; n.taskId = '' }
  }
  if (tool === 'TodoWrite' && Array.isArray(input.todos)) {
    const now = input.todos.find(t => t?.status === 'in_progress')
    n.task = now ? short(now.activeForm || now.content) : ''
  }
  // A helper being sent: its job waits here until Claude Code says which helper took it (SubagentStart).
  if (tool === 'Agent' || tool === 'Task') n.queue = [...(n.queue ?? []), short(input.description || input.subagent_type || 'a side job')].slice(-10)
  // Only the last 30 task names are kept, on this computer, to name the one being worked on.
  n.tasks = Object.fromEntries(Object.entries(tasks).slice(-30))
}

/** Keeps a line short and free of links, emails, long numbers and anything shaped like a key. */
export function clean(text) {
  return String(text)
    .replace(/https?:\/\/\S+/g, 'a link')
    .replace(/[\w.+-]+@[\w-]+\.[\w.]+/g, 'an email')
    .replace(/\b(?:sk|pk|ghp|gho|lfq|xox[a-z])[-_][A-Za-z0-9_-]{8,}\b/g, 'a key')
    .replace(/\b[A-Za-z0-9_-]{32,}\b/g, 'an id')
    .replace(/\d{7,}/g, 'a number')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 80)
}

/** The chat's name as Claude Code keeps it in the chat's record: the name you gave it, else the one Claude gave it.
 *  Only lines that carry a name are looked at; nothing else in the record is read into the report. */
export async function chatTitle(path) {
  if (typeof path !== 'string' || !path) return ''
  let custom = '', ai = '', summary = ''
  try {
    const lines = createInterface({ input: createReadStream(path, { encoding: 'utf8' }), crlfDelay: Infinity })
    for await (const line of lines) {
      if (!line.includes('title"') && !line.includes('"summary"')) continue
      let j
      try { j = JSON.parse(line) } catch { continue }
      if (j.type === 'custom-title' && typeof j.customTitle === 'string') custom = j.customTitle
      else if (j.type === 'ai-title' && typeof j.aiTitle === 'string') ai = j.aiTitle
      else if (j.type === 'summary' && typeof j.summary === 'string') summary = j.summary
    }
  } catch { return '' }
  return clean(custom || ai || summary).slice(0, 48)
}

/** The chat's name, from its record, or from an earlier record of the same chat (a chat that restarted in another
 *  folder keeps the same file name, and only its first record holds the name Claude gave it). */
export async function chatName(path) {
  const here = await chatTitle(path)
  if (here || typeof path !== 'string' || !path) return here
  try {
    const projects = dirname(dirname(path)), file = basename(path)
    for (const folder of readdirSync(projects)) {
      const other = join(projects, folder, file)
      if (other === path || !existsSync(other)) continue
      const found = await chatTitle(other)
      if (found) return found
    }
  } catch {}
  return ''
}

/** The project a chat works in: its folder's name, or, for a chat that runs from the folder holding several
 *  checkouts (a cloud chat with more than one repository), their names. */
export function projectName(cwd, exists = existsSync, list = readdirSync) {
  if (typeof cwd !== 'string' || !cwd) return ''
  try {
    if (!exists(join(cwd, '.git'))) {
      const repos = list(cwd).filter(name => !name.startsWith('.') && exists(join(cwd, name, '.git')))
      if (repos.length > 1) return repos.sort().join(' + ').slice(0, 60)
    }
  } catch {}
  return basename(cwd).slice(0, 60)
}

/** A cloud session's own id, from the address the session reports to (…/sessions/cse_XXX → session_XXX). */
export function cloudId(env) {
  const m = /\/sessions\/(?:cse|session)_([A-Za-z0-9]{10,64})(?:[/?#]|$)/.exec(env.CLAUDE_CODE_REMOTE_SDK_URL ?? '')
  return m ? `session_${m[1]}` : null
}

/** The Mac app this chat runs in (its terminal or editor), so Perch can bring it forward. */
export function hostApp(env) {
  const names = { Apple_Terminal: 'Terminal', 'iTerm.app': 'iTerm2', WarpTerminal: 'Warp', ghostty: 'Ghostty', WezTerm: 'WezTerm', vscode: 'Code', zed: 'Zed' }
  if (env.CURSOR_TRACE_ID || /cursor/i.test(env.VSCODE_GIT_ASKPASS_MAIN ?? '')) return 'Cursor'
  return names[env.TERM_PROGRAM] ?? (env.CLAUDE_CODE_ENTRYPOINT === 'claude-desktop' ? 'Claude' : '')
}

/** The one line each chat is asked to end a finished turn with, for you ("In short: ..."). Perch reads only this line.
 *  It is written for you to read, so it is kept as is (cleaned of links, emails, keys and long numbers). */
// The ask itself is hooks/in-short.txt, printed when a chat starts (hooks.json, SessionStart).

export function inShort(text) {
  if (typeof text !== 'string' || !text) return ''
  const lines = text.split('\n').map(l => l.replace(/^[\s>*_#-]+/, '').replace(/[*_]+/g, '').trim()).filter(Boolean)
  for (let i = lines.length - 1; i >= Math.max(0, lines.length - 6); i--) {
    const m = /^in short\s*[:\-–]\s*(.+)$/i.exec(lines[i])
    if (m) return clean(m[1]).slice(0, 160)
  }
  return ''
}

/** The last thing the chat said, from the end of its record, when the hook didn't carry it. Only the end is read. */
export function lastSaid(path) {
  if (typeof path !== 'string' || !path) return ''
  try {
    const all = readFileSync(path, 'utf8')
    const tail = all.slice(-400_000).split('\n').reverse()
    for (const line of tail) {
      if (!line.includes('"assistant"')) continue
      let j
      try { j = JSON.parse(line) } catch { continue }
      const content = j?.message?.content
      const text = Array.isArray(content) ? content.filter(c => c?.type === 'text').map(c => c.text).join('\n') : typeof content === 'string' ? content : ''
      if (text) return text
    }
  } catch {}
  return ''
}

/** The local day, so eggs start over each morning. */
export const dayOf = ms => new Date(ms).toDateString()

/** A short fingerprint of a to-do's words, so the same to-do is counted once without keeping its words. */
export function fingerprint(text) {
  let h = 2166136261
  for (let i = 0; i < text.length; i++) { h ^= text.charCodeAt(i); h = Math.imul(h, 16777619) }
  return (h >>> 0).toString(36)
}

/** Helpers are known by their own id (SubagentStart and SubagentStop name it), so each one counts exactly once,
 *  however many times Claude Code reports it stopping. One not heard from for three hours is let go. */
const HELPER_MAX_MS = 3 * 3600_000
export function helpersNow(n, now) {
  const live = Object.fromEntries(Object.entries(n.live ?? {}).filter(([, h]) => now - (h.at ?? 0) < HELPER_MAX_MS))
  n.live = live
  const queued = n.startSeen ? [] : (n.queue ?? [])
  n.jobs = [...Object.values(live).map(h => h.job), ...queued].slice(0, 5)
  n.helpers = Object.keys(live).length + queued.length
}

/** A finished task, newest first, for the nest. Helper jobs are marked "helper:". */
function finished(n, text, now) {
  if (!text) return
  n.finished = [{ text, at: now }, ...(n.finished ?? [])].slice(0, 8)
}

/** Takes what the agent just did and the notes kept so far, and gives the new notes and whether to report now. */
// Claude Code's own words when a usage limit stops a turn ("You've hit your session limit · resets 5pm",
// "Claude AI usage limit reached|1767225600").
export function hitLimit(text) {
  return /hit your (session|weekly|usage|5-hour|daily)? ?limit|usage limit reached|limit will reset/i.test(String(text ?? ''))
}

// When the limit lifts, as Claude Code said it: a moment ("2026-12-02T17:00:00.000Z") or its own words ("5pm").
export function resetsFrom(text) {
  const t = String(text ?? '')
  const unix = t.match(/\|(\d{10})\b/)
  if (unix) return new Date(Number(unix[1]) * 1000).toISOString()
  const said = t.match(/resets?\s+(?:at\s+)?(\d{1,2}(?::\d{2})?\s*(?:am|pm)?(?:\s*\([^)]{1,40}\))?)/i)
  return said ? said[1].trim().slice(0, 24) : ''
}

export function next(notes, event, now) {
  const n = { state: 'done', line: '', eggs: 0, total: 0, helpers: 0, since: now, sentAt: 0, done: [], day: dayOf(now), ...notes }
  let send = false
  switch (event.hook_event_name) {
    case 'UserPromptSubmit':
      n.task = ''; n.turnOver = false; n.summary = ''
      // Eggs are kept for the day, across messages, so a long day of work shows.
      if (n.day !== dayOf(now)) Object.assign(n, { eggs: 0, total: 0, done: [], finished: [], day: dayOf(now) })
      Object.assign(n, { state: 'working', line: 'On it', since: now, resets: '' })
      send = true
      break
    case 'PreToolUse': {
      const wasWorking = n.state === 'working'
      n.state = 'working'
      n.line = stepLine(event.tool_name, event.tool_input)
      const before = n.task
      notePlan(n, event.tool_name, event.tool_input ?? {})
      if (n.task !== before) send = true
      if (event.tool_name === 'Agent' || event.tool_name === 'Task') send = true
      // A question for you, or a plan waiting for your OK: the chat is waiting on you, so its bird comes to you.
      if (event.tool_name === 'AskUserQuestion') { n.state = 'needs'; n.line = 'Has a question for you'; send = true }
      if (event.tool_name === 'ExitPlanMode') { n.state = 'needs'; n.line = 'Wants your OK on a plan'; send = true }
      if (!wasWorking || now - n.sentAt >= STEP_EVERY_MS) send = true
      break
    }
    case 'PostToolUse': {
      const input = event.tool_input ?? {}
      if (event.tool_name === 'TaskUpdate' && input.status === 'completed' && input.taskId != null && !n.done.includes(String(input.taskId))) {
        n.done.push(String(input.taskId)); n.eggs += 1; n.line = 'Finished a task'; send = true
        finished(n, n.tasks?.[String(input.taskId)] ?? '', now)
      }
      if (event.tool_name === 'TodoWrite' && Array.isArray(input.todos)) {
        // A finished to-do is one egg, once, known by a short fingerprint of its words (the words are never sent).
        for (const t of input.todos) {
          if (t?.status !== 'completed') continue
          const key = 'todo:' + fingerprint(String(t.content ?? t.activeForm ?? ''))
          if (!n.done.includes(key)) {
            n.done.push(key); n.eggs += 1; n.line = 'Finished a task'; send = true
            finished(n, short(t.content ?? t.activeForm ?? ''), now)
          }
        }
        if (input.todos.length !== n.total) { n.total = input.todos.length; send = true }
      }
      break
    }
    case 'SubagentStart': {
      // Claude Code says which helper took the job: from now on it is counted by its own id.
      n.startSeen = true
      const queue = n.queue ?? []
      const job = queue.shift() ?? short(event.agent_type ?? 'a side job')
      n.queue = queue
      if (typeof event.agent_id === 'string') n.live = { ...(n.live ?? {}), [event.agent_id]: { job, at: now } }
      n.line = `Sent a helper: ${job}`
      send = true
      break
    }
    case 'SubagentStop': {
      // A helper coming back with its work done is a finished task: one egg, once, even if this fires again.
      const id = typeof event.agent_id === 'string' ? event.agent_id : ''
      const helper = n.live?.[id]
      if (helper) {
        delete n.live[id]
        n.eggs += 1; n.line = 'A helper finished'; send = true
        finished(n, 'helper:' + helper.job, now)
      } else if (!n.startSeen && (n.queue ?? []).length) {
        // An older Claude Code that doesn't name its helpers: count down the jobs sent.
        const job = n.queue.shift()
        n.eggs += 1; n.line = 'A helper finished'; send = true
        finished(n, 'helper:' + job, now)
      }
      helpersNow(n, now)
      // The chat's own turn ended while helpers worked on: it is done when the last one comes back.
      if (n.turnOver && n.helpers === 0) Object.assign(n, { state: 'done', line: '', task: '', jobs: [], turnOver: false })
      break
    }
    case 'PermissionRequest':
      n.state = 'needs'; n.line = 'Needs your OK'; send = true
      break
    case 'Notification':
      // Claude Code picked the task back up after a usage limit paused it: back to work.
      if (event.notification_type === 'quota_auto_resume_fired') { Object.assign(n, { state: 'working', line: 'Back at it', resets: '', since: now }); send = true; break }
      // Only "it needs your OK" counts. A plain "waiting for you" is what done already says.
      if (/permission|approv/i.test(String(event.message ?? ''))) { n.state = 'needs'; n.line = 'Needs your OK'; send = true }
      break
    case 'StopFailure': {
      // The turn ended on an error instead of a normal stop. A usage limit gets its own state (and when it resets).
      helpersNow(n, now)
      const said = `${event.error_details ?? ''} ${event.last_assistant_message ?? ''}`
      if (event.error === 'rate_limit' || hitLimit(said)) Object.assign(n, { state: 'limit', line: 'Hit the usage limit', resets: resetsFrom(said), task: '', jobs: [], turnOver: false })
      else Object.assign(n, { state: 'done', line: '', task: '', turnOver: false })
      send = true
      break
    }
    case 'Stop':
      helpersNow(n, now)
      if (hitLimit(event.last_assistant_message ?? '')) {
        Object.assign(n, { state: 'limit', line: 'Hit the usage limit', resets: resetsFrom(event.last_assistant_message), task: '', jobs: [], turnOver: false })
        send = true
        break
      }
      // Ready to judge: the chat's own one-line "In short" for you.
      n.summary = inShort(event.last_assistant_message ?? '') || n.summary || ''
      // Helpers sent to work in the background keep going after the chat's own turn ends: it stays working for them.
      if (n.helpers > 0) Object.assign(n, { state: 'working', line: n.helpers === 1 ? 'A helper is still working' : `${n.helpers} helpers still working`, turnOver: true })
      else Object.assign(n, { state: 'done', line: '', task: '', turnOver: false })
      send = true
      break
  }
  helpersNow(n, now)
  if (send) n.sentAt = now
  return { notes: n, send }
}

async function main() {
  const local = cloudId(process.env) ? null : macFolder()
  const base = perchUrl(process.env)
  const key = perchKey(process.env)
  if (!local && (!base || !key)) return
  let event
  try { event = JSON.parse(readFileSync(0, 'utf8')) } catch { return }
  if (event.hook_event_name === 'Stop' && !event.last_assistant_message) event.last_assistant_message = lastSaid(event.transcript_path)
  const cloud = cloudId(process.env)
  const id = cloud ?? (typeof event.session_id === 'string' ? event.session_id : null)
  if (!id || !/^[A-Za-z0-9_-]{8,80}$/.test(id)) return

  const file = join(tmpdir(), `perch-${id}.json`)
  let notes = {}
  try { notes = JSON.parse(readFileSync(file, 'utf8')) } catch {}
  const now = Date.now()
  const result = next(notes, event, now)
  // The chat's name, so Perch can say which chat a bird is. Looked up now and then, not on every step.
  if (result.send && (!result.notes.title || now - (result.notes.titleAt ?? 0) >= TITLE_EVERY_MS)) {
    const title = await chatName(event.transcript_path)
    if (title) result.notes.title = title
    result.notes.titleAt = now
  }
  try { writeFileSync(file, JSON.stringify(result.notes)) } catch {}
  if (!result.send) return

  const n = result.notes
  const body = {
    id, app: 'Claude Code', where: cloud ? 'cloud' : 'computer',
    project: projectName(event.cwd),
    title: n.title ?? '', state: n.state, line: n.line, task: n.task ?? '', jobs: (n.jobs ?? []).slice(0, 3), eggs: n.eggs, total: n.total, helpers: n.helpers, since: n.since, at: now,
    finished: (n.finished ?? []).slice(0, 5).map(f => f.text),
    summary: n.summary ?? '',
    resets: n.state === 'limit' ? n.resets ?? '' : '',
  }
  // On this Mac: straight into Perch's folder. Elsewhere (a cloud chat): to your relay.
  if (local) { try { writeLocal(local, { ...body, host: hostApp(process.env), plugin: PLUGIN_VERSION }) } catch {} return }
  // One more try after a moment when the relay is briefly busy or unreachable, so a "working" or "needs you" isn't lost.
  for (let attempt = 0; attempt < 2; attempt++) {
    const res = await fetch(`${base}/api/report`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${key}` },
      body: JSON.stringify(body),
      redirect: 'error',
      signal: AbortSignal.timeout(8000),
    }).catch(() => null)
    if (res && res.status < 500) return
    if (attempt === 0) await new Promise(r => setTimeout(r, 1500))
  }
}

if (process.argv[1] && import.meta.url.endsWith(basename(process.argv[1]))) main().catch(() => {})

#!/usr/bin/env node
// Perch reporter: what this agent is doing, in one short line, sent to your Perch.
//
// What is sent: the agent's id, its state (working, needs you, done), a short step line, how many tasks it has
// finished, how many helpers are out, and times. The step line is a file's NAME, a command's own one-line
// description, or a fixed phrase. Never a message, a command, a file's contents, or a path.
//
// It needs no packages. It never throws and never prints: a failure just means one report is missed.
import { readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { basename, join } from 'node:path'

const STEP_EVERY_MS = 15_000

/** One step, said plainly. Only names and fixed phrases. */
export function stepLine(tool, input = {}) {
  const file = p => (typeof p === 'string' && p ? basename(p).slice(0, 60) : 'a file')
  switch (tool) {
    case 'Read': return `Reading ${file(input.file_path)}`
    case 'Edit': case 'MultiEdit': case 'Write': case 'NotebookEdit': return `Changing ${file(input.file_path ?? input.notebook_path)}`
    case 'Bash': return typeof input.description === 'string' && input.description ? clean(input.description) : 'Running a command'
    case 'Grep': case 'Glob': return 'Searching the project'
    case 'WebSearch': case 'WebFetch': return 'Looking something up'
    case 'Agent': case 'Task': return 'Sent a helper'
    case 'TaskCreate': case 'TaskUpdate': case 'TodoWrite': return 'Updating its plan'
    default: return typeof tool === 'string' && tool.startsWith('mcp__') ? `Using ${tool.split('__')[1]?.replace(/_/g, ' ') ?? 'a connector'}` : 'Working'
  }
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

/** A cloud session's own id, from the address the session reports to (…/sessions/cse_XXX → session_XXX). */
export function cloudId(env) {
  const m = /\/sessions\/(?:cse|session)_([A-Za-z0-9]{10,64})(?:[/?#]|$)/.exec(env.CLAUDE_CODE_REMOTE_SDK_URL ?? '')
  return m ? `session_${m[1]}` : null
}

/** Takes what the agent just did and the notes kept so far, and gives the new notes and whether to report now. */
export function next(notes, event, now) {
  const n = { state: 'done', line: '', eggs: 0, total: 0, helpers: 0, since: now, sentAt: 0, done: [], ...notes }
  let send = false
  switch (event.hook_event_name) {
    case 'UserPromptSubmit':
      Object.assign(n, { state: 'working', line: 'On it', eggs: 0, total: 0, helpers: 0, since: now, done: [] })
      send = true
      break
    case 'PreToolUse': {
      const wasWorking = n.state === 'working'
      n.state = 'working'
      n.line = stepLine(event.tool_name, event.tool_input)
      if (event.tool_name === 'Agent' || event.tool_name === 'Task') { n.helpers += 1; send = true }
      if (!wasWorking || now - n.sentAt >= STEP_EVERY_MS) send = true
      break
    }
    case 'PostToolUse': {
      const input = event.tool_input ?? {}
      if (event.tool_name === 'TaskUpdate' && input.status === 'completed' && input.taskId != null && !n.done.includes(String(input.taskId))) {
        n.done.push(String(input.taskId)); n.eggs = n.done.length; n.line = 'Finished a task'; send = true
      }
      if (event.tool_name === 'TodoWrite' && Array.isArray(input.todos)) {
        const finished = input.todos.filter(t => t?.status === 'completed').length
        if (finished !== n.eggs || input.todos.length !== n.total) { n.eggs = finished; n.total = input.todos.length; n.line = 'Updating its plan'; send = true }
      }
      break
    }
    case 'SubagentStop':
      if (n.helpers > 0) { n.helpers -= 1; send = true }
      break
    case 'Notification':
      // Only "it needs your OK" counts. A plain "waiting for you" is what done already says.
      if (/permission|approv/i.test(String(event.message ?? ''))) { n.state = 'needs'; n.line = 'Needs your OK'; send = true }
      break
    case 'Stop':
      Object.assign(n, { state: 'done', line: '', helpers: 0 })
      send = true
      break
  }
  if (send) n.sentAt = now
  return { notes: n, send }
}

async function main() {
  const base = (process.env.PERCH_URL ?? '').replace(/\/+$/, '')
  if (!/^https:\/\//.test(base)) return
  let event
  try { event = JSON.parse(readFileSync(0, 'utf8')) } catch { return }
  const cloud = cloudId(process.env)
  const id = cloud ?? (typeof event.session_id === 'string' ? event.session_id : null)
  if (!id || !/^[A-Za-z0-9_-]{8,80}$/.test(id)) return

  const file = join(tmpdir(), `perch-${id}.json`)
  let notes = {}
  try { notes = JSON.parse(readFileSync(file, 'utf8')) } catch {}
  const now = Date.now()
  const result = next(notes, event, now)
  try { writeFileSync(file, JSON.stringify(result.notes)) } catch {}
  if (!result.send) return

  const n = result.notes
  const body = {
    id, app: 'Claude Code', where: cloud ? 'cloud' : 'computer',
    project: typeof event.cwd === 'string' ? basename(event.cwd).slice(0, 60) : '',
    state: n.state, line: n.line, eggs: n.eggs, total: n.total, helpers: n.helpers, since: n.since, at: now,
  }
  // In a cloud session the key is added on the way out, so none is kept here. On your own computer it is PERCH_KEY.
  const key = process.env.PERCH_KEY || 'added-on-the-way-out'
  await fetch(`${base}/api/report`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${key}` },
    body: JSON.stringify(body),
    redirect: 'error',
    signal: AbortSignal.timeout(8000),
  }).catch(() => {})
}

if (process.argv[1] && import.meta.url.endsWith(basename(process.argv[1]))) main().catch(() => {})

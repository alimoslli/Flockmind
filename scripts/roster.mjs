#!/usr/bin/env node
// Perch sync: turns Claude's own list of your chats (the list_sessions record) into Perch's chat list and sends it.
//
//   node scripts/roster.mjs sessions.json        (the list_sessions result, as Claude returned it)
//
// Only each chat's id, name, status, when it was last used and, when it waits on you, its own one-line reason are
// sent. Archived chats are left out. The Perch key is added on the way out by the environment (or PERCH_KEY).
import { readFileSync } from 'node:fs'

const STATUS = {
  SESSION_STATUS_BUCKET_WORKING: 'working',
  // Claude's "blocked" tag can be a day old; older Perch builds treated it as "needs you" and held updates for it.
  SESSION_STATUS_BUCKET_BLOCKED: 'idle',
  SESSION_STATUS_BUCKET_REVIEW_READY: 'done',
  SESSION_STATUS_BUCKET_COMPLETED: 'idle',
  SESSION_STATUS_BUCKET_FAILED: 'idle',
}

/** Finds the list of chats in whatever shape the record came in. */
export function chatsIn(record) {
  if (Array.isArray(record)) return record
  for (const key of ['data', 'sessions', 'chats']) if (Array.isArray(record?.[key])) return record[key]
  if (record?.ccr) return chatsIn(record.ccr)
  return []
}

const clean = (text, n) =>
  String(text ?? '')
    .replace(/https?:\/\/\S+/g, 'a link')
    .replace(/[\w.+-]+@[\w-]+\.[\w.]+/g, 'an email')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, n)

/** Perch's chat list from Claude's record. */
export function roster(record) {
  return chatsIn(record)
    .filter(s => s && typeof s.id === 'string' && /^[A-Za-z0-9_-]{8,80}$/.test(s.id))
    .filter(s => s.session_status !== 'SESSION_STATUS_ARCHIVED')
    // The sync's own chat isn't one of yours to watch.
    .filter(s => s.title !== 'Perch sync')
    .map(s => {
      const status = STATUS[s.status_bucket] ?? 'idle'
      return {
        id: s.id,
        title: clean(s.title, 80),
        status,
        updatedAt: Date.parse(s.updated_at ?? '') || 0,
        waitingFor: status === 'waiting' ? clean(s.post_turn_summary?.needs_action, 120) : '',
        scheduled: /scheduled|trigger|cron/i.test(String(s.origin ?? '')),
      }
    })
}

async function main() {
  const file = process.argv[2]
  if (!file) throw new Error('Give the path of the list_sessions record.')
  const chats = roster(JSON.parse(readFileSync(file, 'utf8')))
  const base = String(process.env.PERCH_URL || '').replace(/\/+$/, '')
  if (!/^https:\/\//.test(base)) throw new Error('PERCH_URL is not set.')
  const res = await fetch(`${base}/api/roster`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${process.env.PERCH_KEY || 'added-on-the-way-out'}` },
    body: JSON.stringify({ chats }),
    signal: AbortSignal.timeout(15000),
  })
  console.log(res.ok ? `Sent ${chats.length} chats to Perch.` : `Perch said ${res.status}.`)
}

if (process.argv[1]?.endsWith('roster.mjs')) main().catch(e => { console.log(`Not sent: ${e.message}`); process.exitCode = 1 })

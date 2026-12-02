// The Perch service: a small relay. Agents tell it what they are doing; your Perch app asks it what they said.
//
// It keeps only the last report from each agent, and only in memory: nothing is written to a disk or a database.
// A report is an id, the chat's name, a state, the task it's on, its helpers' jobs, one short step line, the names of
// the last few tasks it finished, and a few counts.
// It never holds what you wrote, a command, a path or a file's contents.
// Every call needs your Perch key. The service itself only knows the key's fingerprint (PERCH_KEY_SHA256).
const crypto = require('node:crypto')

const flock = new Map() // agent id -> its last report
// Every chat you have, as Claude lists them (name, whether it is working, idle or waiting on you), sent by a Perch sync.
let roster = { chats: [], at: 0 }
const startedAt = Date.now()
const STATES = new Set(['working', 'needs', 'done', 'limit'])
const MAX_AGENTS = 200
const KEEP_MS = 7 * 24 * 3600 * 1000
let windowStart = 0
let windowCount = 0

function hasKey(req) {
  const want = process.env.PERCH_KEY_SHA256 || ''
  const m = /^Bearer\s+(\S{16,200})$/.exec(req.headers.authorization || '')
  if (!m || !/^[0-9a-f]{64}$/.test(want)) return false
  const got = crypto.createHash('sha256').update(m[1]).digest('hex')
  return crypto.timingSafeEqual(Buffer.from(got), Buffer.from(want))
}

const short = (v, n) => (typeof v === 'string' ? v.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, n) : '')
const count = (v, max) => (Number.isFinite(v) ? Math.max(0, Math.min(max, Math.floor(v))) : 0)

function tidy() {
  const now = Date.now()
  for (const [id, a] of flock) if (now - a.at > KEEP_MS) flock.delete(id)
  if (flock.size > MAX_AGENTS) {
    const oldest = [...flock.values()].sort((a, b) => a.at - b.at).slice(0, flock.size - MAX_AGENTS)
    for (const a of oldest) flock.delete(a.id)
  }
}

module.exports = async (req, res) => {
  const path = (req.url || '').split('?')[0].replace(/\/+$/, '')
  res.setHeader('cache-control', 'no-store')
  if (path === '/api/health') return res.status(200).json({ ok: true })
  if (!hasKey(req)) return res.status(401).json({ error: 'Your Perch key is missing or wrong.' })

  if (path === '/api/report' && req.method === 'POST') {
    const now = Date.now()
    if (now - windowStart > 60_000) { windowStart = now; windowCount = 0 }
    if (++windowCount > 1200) return res.status(429).json({ error: 'Too many reports. Try again in a minute.' })
    const b = req.body && typeof req.body === 'object' ? req.body : null
    if (!b || typeof b.id !== 'string' || !/^[A-Za-z0-9_-]{8,80}$/.test(b.id) || !STATES.has(b.state)) {
      return res.status(400).json({ error: 'A report needs an id and a state (working, needs or done).' })
    }
    const before = flock.get(b.id)
    flock.set(b.id, {
      id: b.id,
      app: short(b.app, 40) || 'Claude Code',
      where: b.where === 'cloud' ? 'cloud' : 'computer',
      project: short(b.project, 60),
      title: short(b.title, 60) || (before && before.title) || '',
      state: b.state,
      line: short(b.line, 100),
      task: short(b.task, 80),
      jobs: Array.isArray(b.jobs) ? b.jobs.slice(0, 3).map(j => short(j, 60)).filter(Boolean) : [],
      eggs: count(b.eggs, 999),
      total: count(b.total, 999),
      helpers: count(b.helpers, 99),
      // The names of the last few finished tasks, for the nest (from the chat's own to-do list or a helper's job).
      // Ready to judge: the chat's own one-line outcome for you ("In short: ...").
      summary: short(b.summary, 160),
      resets: b.state === 'limit' ? short(b.resets, 32) : '',
      finished: Array.isArray(b.finished) ? b.finished.slice(0, 5).map(f => short(f, 90)).filter(Boolean) : [],
      since: b.state === 'working' ? (Number.isFinite(b.since) ? b.since : before && before.state === 'working' ? before.since : now) : now,
      at: now,
    })
    tidy()
    return res.status(200).json({ ok: true })
  }

  if (path === '/api/roster' && req.method === 'POST') {
    const b = req.body && typeof req.body === 'object' ? req.body : null
    if (!b || !Array.isArray(b.chats)) return res.status(400).json({ error: 'A roster needs a list of chats.' })
    const STATUSES = new Set(['working', 'waiting', 'idle', 'done'])
    roster = {
      at: Date.now(),
      chats: b.chats.slice(0, 200).filter(c => c && typeof c.id === 'string' && /^[A-Za-z0-9_-]{8,80}$/.test(c.id)).map(c => ({
        id: c.id,
        title: short(c.title, 80),
        status: STATUSES.has(c.status) ? c.status : 'idle',
        updatedAt: Number.isFinite(c.updatedAt) ? c.updatedAt : 0,
        waitingFor: short(c.waitingFor, 120),
        scheduled: c.scheduled === true,
      })),
    }
    return res.status(200).json({ ok: true, chats: roster.chats.length })
  }

  if (path === '/api/flock' && req.method === 'GET') {
    tidy()
    return res.status(200).json({ agents: [...flock.values()], roster, now: Date.now(), awakeSince: startedAt })
  }

  return res.status(404).json({ error: 'Not found.' })
}
